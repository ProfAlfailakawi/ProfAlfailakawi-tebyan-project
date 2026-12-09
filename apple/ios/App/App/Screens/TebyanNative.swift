import SwiftUI
import WebKit
import Combine

// MARK: - تبيان's identity for the shared kit

enum TebyanConfig {
    /// The address the web view loads (capacitor.config.json `server.url`): the app's own server.
    static let baseURL: URL = {
        if let url = Bundle.main.url(forResource: "capacitor.config", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = (o["server"] as? [String: Any])?["url"] as? String, let u = URL(string: s) { return u }
        return URL(string: "https://tebyan.dr-alfailakawi.com")!
    }()

    /// Call once at launch, before anything reads `KitConfig.current` or `KitTheme`.
    /// The colours are the site's own identity (beauty.css: lapis #35539a, ink #1b2a52, gold; serviceIdentity.ts for the dark pair),
    /// not new ones. The logo, icons and splash are not touched by any of this.
    static func install() {
        KitConfig.current = KitConfig(
            appName: "تبيان", baseURL: baseURL,
            accentLight: "#35539A", accentDark: "#8FA8E0",
            backgroundLight: "#F5F6F9", backgroundDark: "#0F1630", cacheNamespace: "tebyan")
        KitTheme.palette = KitPalette(
            surface: ("#FFFFFF", "#172142"), surfaceRaised: ("#E9EEF8", "#1C284E"),
            separator: ("#D3DAEA", "#2B3864"),
            textPrimary: ("#1B2A52", "#E8ECF7"), textSecondary: ("#465568", "#A9B4D0"),
            success: ("#2A7450", "#7CCBA0"), warning: ("#7A5710", "#E6C27A"),
            danger: ("#B3261E", "#F0867F"), info: ("#35539A", "#8FA8E0"))
    }
}

// MARK: - Requests travel through the page

/// Every native request is made by the page itself (`window.__nativeRequest`, src/native/NativeBridge.tsx), not by a second
/// network stack. Firebase's session, App Check, IndexedDB (the library) and the AI consent all live in the page; the app
/// never sees any of them. The page also refuses anything outside the closed list the native screens use.
final class TebyanWebTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host, host == KitConfig.current.baseURL.host else { return false }
        return request.value(forHTTPHeaderField: "X-Kit-Direct") == nil
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { work?.cancel() }

    private var work: Task<Void, Never>?

    override func startLoading() {
        let request = self.request
        work = Task { [weak self] in
            let outcome = await Self.run(request)
            guard let self, !Task.isCancelled else { return }
            switch outcome {
            case .failure(let code):
                self.client?.urlProtocol(self, didFailWithError: URLError(code))
            case .success(let status, let type, let data):
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                               headerFields: ["Content-Type": type])!
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    enum Outcome { case success(Int, String, Data); case failure(URLError.Code) }

    static func body(of request: URLRequest) -> String? {
        if let d = request.httpBody { return String(decoding: d, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return String(decoding: data, as: UTF8.self)
    }

    @MainActor
    static func run(_ request: URLRequest) async -> Outcome {
        guard let url = request.url, let webView = ShellModel.shared.bridge.webView else { return .failure(.notConnectedToInternet) }
        let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?" + $0 } ?? "")
        let args: [String: Any] = [
            "method": request.httpMethod ?? "GET", "path": path,
            "body": body(of: request).map { $0 as Any } ?? NSNull(),
            "host": url.host ?? "", "timeout": max(5, request.timeoutInterval)
        ]
        do {
            let any = try await webView.callAsyncJavaScript(script, arguments: args, in: nil, contentWorld: .page)
            guard let d = any as? [String: Any], let status = (d["status"] as? NSNumber)?.intValue else { return .failure(.networkConnectionLost) }
            switch status {
            case -1: return .failure(.notConnectedToInternet)
            case -2: return .failure(.timedOut)
            default:
                if status < 0 { return .failure(.networkConnectionLost) }
                return .success(status, (d["type"] as? String) ?? "application/json", Data(((d["text"] as? String) ?? "").utf8))
            }
        } catch {
            // The page was navigating or reloading while we asked.
            return .failure(.networkConnectionLost)
        }
    }

    /// Runs inside the page and hands the request to the page's own performer; only the answer comes back.
    static let script = #"""
    if (location.hostname !== host) return { status: -1 };
    const run = window.__nativeRequest;
    if (typeof run !== 'function') return { status: -4 };
    try {
      const r = await run({ method: method, path: path, body: body, headers: {}, timeoutMs: timeout * 1000 });
      return { status: r.status, type: r.type, text: r.text };
    } catch (e) {
      return { status: (e && e.name === 'AbortError') ? -2 : -3 };
    }
    """#
}

// MARK: - The page, as the native screens see it

/// Which language, which place, which rights, as the page itself says it (`window.__nativeData`).
@MainActor
final class TebyanNative: ObservableObject {
    static let shared = TebyanNative()

    let session: KitSession
    /// The cache folder's owner: the signed-in account, or «guest» for a visitor (the library is on this device either way).
    @Published private(set) var identity: String?
    @Published private(set) var authenticated = false
    @Published private(set) var locale = "ar"
    @Published private(set) var pagePath = ""
    @Published private(set) var demo = false
    @Published private(set) var aiConsent = false
    /// Only the admin may write to the Qawl Fasl library (firestore.rules): nothing that would be refused is offered to anyone else.
    @Published private(set) var canWrite = false
    @Published private(set) var libraryRev = 0
    /// The page has published its data at least once.
    @Published private(set) var settled = false
    /// Destinations whose person chose «افتح في الويب»: the page is on screen there, not the native layer.
    @Published var webForced: Set<String> = []
    /// A question handed from Qawl Fasl to «اسأل»: the ask screen takes it once.
    @Published var askSeed: String?
    /// «اسأل» was asked for from outside the screens (Control Center): the ask screen puts the caret in its field once.
    @Published var askFocusPending = false
    /// An answer asked for from outside the screens (the widget, Spotlight): Qawl Fasl pushes it once.
    @Published var openQuestionID: String?
    /// A persona handed to «اسأل» with a seed (Shortcuts, Handoff): the ask screen takes it once.
    @Published var askPersonaSeed: String?
    /// A search handed to Qawl Fasl from outside (Shortcuts): the home's search field takes it once. Only filled.
    @Published var qawlSearchSeed: String?

    /// A destination the native side has just asked the page to open (so the right layer is up before the page answers).
    @Published private(set) var requested: String?
    private var requestTask: Task<Void, Never>?
    private static let lastKey = "tebyan.native.lastIdentity"

    var api: KitAPI { session.api }
    var store: KitStore { session.store }
    var english: Bool { TLang.isEnglish(locale) }
    var supported: Bool { TLang.supports(locale) }

    init() {
        TebyanConfig.install()
        let cfg = URLSessionConfiguration.default
        cfg.protocolClasses = [TebyanWebTransport.self] + (cfg.protocolClasses ?? [])
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = KitSession(config: KitConfig.current, configuration: cfg)
        if let last = UserDefaults.standard.string(forKey: Self.lastKey) { store.identity = last; identity = last }
    }

    /// Called by the shell every time the page publishes.
    func receive(_ raw: Any?) {
        guard let data = TPageData(raw) else {
            // The page published nothing (a layout without the app shell): no native layer.
            if pagePath != "" { pagePath = "" }
            return
        }
        if demo != data.demo { demo = data.demo }
        if aiConsent != data.aiConsent { aiConsent = data.aiConsent }
        if canWrite != data.canWrite { canWrite = data.canWrite }
        if authenticated != data.authenticated { authenticated = data.authenticated }
        if locale != data.locale {
            locale = data.locale
            KitConfig.english = TLang.isEnglish(data.locale)
        }
        if pagePath != data.path { pagePath = data.path }
        if let r = requested, r == data.path { requested = nil }
        adopt(identity: data.account ?? "guest")
        if libraryRev != data.libraryRev { libraryRev = data.libraryRev }
        // The saved answers feed Spotlight and Siri. «مكتبتي» is the web page now (design/wow), so the model, not the
        // screen, reads them: once on the first signed-in reading, then on every change the page announces.
        if data.authenticated || data.demo { let r = data.libraryRev; Task { await LibraryData.shared.follow(rev: r) } }
        if !settled { settled = true }
        #if os(iOS)
        syncSharePass(account: TebyanShareKeychain.wanted(authenticated: data.authenticated, demo: data.demo) ? data.account : nil,
                      english: TLang.isEnglish(data.locale))
        #endif
    }

    #if os(iOS)
    /// «اشرح لي في تبيان» (the Share extension) reads a pass from the shared keychain group: the signed-in person's
    /// Firebase ID token, its expiry and the page's language. The app asks the page for it while in front (on sign-in,
    /// on becoming active, and every few minutes while open) and renews it before it runs out. Gone on sign-out.
    /// The token is never logged.
    private var shareAccount: String?
    private var shareEnglish = false
    private var shareExp: Date?
    private var shareFetching = false
    private var shareCleared = false
    private var shareTicker: Task<Void, Never>?
    private var shareObserver: NSObjectProtocol?

    private func syncSharePass(account: String?, english: Bool) {
        guard let account else {
            shareAccount = nil; shareExp = nil
            shareTicker?.cancel(); shareTicker = nil
            if !shareCleared { TebyanShareKeychain.clear(); shareCleared = true }
            return
        }
        if let old = shareAccount, old != account { TebyanShareKeychain.clear() }   // never the last person's token
        if account != shareAccount || english != shareEnglish { shareExp = nil }
        shareAccount = account; shareEnglish = english
        if shareObserver == nil {
            shareObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in TebyanNative.shared.refreshSharePass() }
            }
        }
        if shareTicker == nil {
            shareTicker = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5 * 60 * 1_000_000_000)
                    self?.refreshSharePass()
                }
            }
        }
        refreshSharePass()
    }

    /// Asks the page for a token when there is none yet or the one left is near its end.
    func refreshSharePass() {
        guard let account = shareAccount, !shareFetching,
              UIApplication.shared.applicationState == .active,
              let webView = ShellModel.shared.bridge.webView else { return }
        let now = Date()
        if let exp = shareExp, exp.timeIntervalSince(now) > TebyanShareKeychain.refreshMargin { return }
        let english = shareEnglish
        let force = shareExp != nil   // the one we left is nearly done: make Firebase mint a new one
        shareFetching = true
        Task { @MainActor in
            let any = try? await webView.callAsyncJavaScript(TebyanShareKeychain.pageScript,
                                                             arguments: ["host": TebyanExplain.site.host ?? "", "force": force],
                                                             in: nil, contentWorld: .page)
            self.shareFetching = false
            guard self.shareAccount == account, self.shareEnglish == english,
                  let pass = TebyanShareKeychain.pass(fromPage: any, english: english) else { return }
            TebyanShareKeychain.write(pass)
            self.shareExp = pass.exp
            self.shareCleared = false
        }
    }
    #endif

    /// A different person than the last one never sees the last one's readings: that folder is erased at once.
    private func adopt(identity next: String) {
        if let old = UserDefaults.standard.string(forKey: Self.lastKey), old != next {
            store.eraseAll()
            QawlData.shared.reset(); LibraryData.shared.reset(); ServicesData.shared.reset()
            TebyanCompanion.shared.clearPersonal()
            ShellContinuity.shared.askClosed()
        }
        store.identity = next
        UserDefaults.standard.set(next, forKey: Self.lastKey)
        if identity != next { identity = next }
    }

    func pageIsAt(_ id: String) -> Bool { TScreen.isAtRoot(pagePath: requested ?? pagePath, destination: id) }

    /// The native layer is shown for this destination: a supported language, a destination that owns a native screen,
    /// the page sitting on that root, and no «افتح في الويب» in force.
    func showsNative(for id: String?) -> TScreen? {
        guard settled, supported, let id, let screen = TScreen.screen(for: id), pageIsAt(id),
              !webForced.contains(TPageData.normalize(id)) else { return nil }
        return screen
    }

    /// The page is on a web screen of this destination (or the person chose the web one): a capsule offers the way back.
    func offersReturn(to id: String?) -> Bool {
        guard settled, supported, let id, TScreen.screen(for: id) != nil, !pagePath.isEmpty else { return false }
        return webForced.contains(TPageData.normalize(id)) || !pageIsAt(id)
    }

    // MARK: Native -> page

    /// Say which route the page is about to show: the native layer for it appears at once, or steps aside at once.
    func expect(_ path: String) {
        requested = TPageData.normalize(path)
        webForced.remove(TPageData.normalize(path))
        requestTask?.cancel()
        requestTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.requested = nil }
        }
    }

    /// Open a tab of the page itself (a service that stays on the web), with an optional starting text.
    func openInPage(_ tab: String, context: String = "") {
        KitHaptics.select()
        expect(tab)
        Task { try? await api.sendIgnoringBody("POST", "/native/open", json: ["tab": tab, "context": String(context.prefix(400))]) }
    }

    /// «افتح هذه الشاشة في الويب»: the page stays on this destination and the native layer lifts.
    func forceWeb(_ id: String) {
        KitHaptics.select()
        webForced.insert(TPageData.normalize(id))
    }

    /// Back from the web screen to the native one: the page goes to the destination's root.
    func returnToNative(_ id: String) {
        KitHaptics.select()
        webForced.remove(TPageData.normalize(id))
        ShellModel.shared.openDestination(TPageData.normalize(id))
    }

    /// Hand a question to «اسأل» («اسأل تبيان» on قول فصل's miss card): the field is filled, native or web, never sent.
    func ask(_ text: String) { prefillAsk(text) }

    /// Open «اسأل» ready to type (the Control Center control). Nothing is sent: the person still writes and presses «تشغيل».
    /// With «اسأل» on the web, no native field would ever take the focus latch, so none is left set to surprise it later.
    func openAskFocused() {
        askFocusPending = TAskHandoff.nativeAsk
        ShellModel.shared.open("ask")
    }

    /// A question written somewhere else (the Mac's ask field, Shortcuts / Siri, Handoff from another device) goes into
    /// the field of «اسأل», never further: the person presses «تشغيل», and the AI consent is asked for first as always.
    /// When the native «اسأل» cannot show (a sign-in, another language, «افتح في الويب»), the web «اسأل» is filled instead,
    /// again only filled (src/lib/askPrefill.ts).
    /// «اشرح لي»: «اسأل» opens with «اشرح لي ببساطة:» written in the field, ready for the person's own words.
    func openExplain() { prefillAsk(TText.explainSeed(english: english)) }

    func prefillAsk(_ text: String, persona: String? = nil) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !t.isEmpty else { openAskFocused(); return }
        switch TAskHandoff.route(t, settled: settled, supported: supported, webForced: webForced) {
        case .native:
            askSeed = t
            if let persona, TOracle.personas.contains(where: { $0.id == persona }) { askPersonaSeed = persona }
            openAskFocused()
            // The page may still land elsewhere: then the text goes to the web «اسأل».
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, self.askSeed == t, self.showsNative(for: "ask") == nil else { return }
                self.prefillWebAsk(t)
            }
        case .web:
            ShellModel.shared.whenSignedIn { [weak self] in self?.prefillWebAsk(t) }
        }
    }

    /// The native «اسأل» is not on screen: clear its latches (nothing waits to surprise it later) and fill the web «اسأل».
    private func prefillWebAsk(_ text: String) {
        askSeed = nil; askPersonaSeed = nil
        askFocusPending = false
        let api = self.api, context = TAskHandoff.webContext(text)
        Task { try? await api.sendIgnoringBody("POST", "/native/open", json: ["tab": "ask", "context": context]) }
    }

    /// «اسأل»'s style picker: the web door opens on that style (simplify, map, story, eras, reflect) with the question
    /// written in its field, never sent (src/lib/askPrefill.ts). The page is already on «اسأل», so the native layer lifts.
    func openAskStyle(_ mode: String, text: String) {
        guard TAskModes.all.contains(where: { $0.id == mode && !$0.isNative }) else { return }
        KitHaptics.select()
        let api = self.api, context = TAskModes.webContext(mode: mode, text: text)
        Task { [weak self] in
            // Only once the page has taken it: offline, the native «اسأل» stays where it is.
            guard (try? await api.sendIgnoringBody("POST", "/native/open", json: ["tab": "ask", "context": context])) != nil else { return }
            self?.webForced.insert(TPageData.normalize("ask"))
        }
    }

    /// Qawl Fasl with a search already written in its field (Shortcuts). Nothing is sent or logged until the person searches.
    func prefillSearch(_ term: String) {
        let t = String(term.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        if !t.isEmpty { qawlSearchSeed = t }
        ShellModel.shared.open("qawlfasl")
    }
}
