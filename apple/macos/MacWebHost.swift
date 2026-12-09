import AppKit
import AVFoundation
import Combine
import Network
import UniformTypeIdentifiers
import WebKit

// MARK: - The one web view, and everything a real browser window owes its page
//
// JavaScript dialogs, file inputs, pop-ups, downloads, printing, the camera and microphone, and the rule for where
// the main frame may go (MacNavigationPolicy.swift). The page is تبيان's own site; nothing here reads its content.

@MainActor
final class MacWebHost: NSObject, ObservableObject {
    enum Phase: Equatable { case loading, shown, failed(offline: Bool) }

    @Published private(set) var phase = Phase.loading
    @Published private(set) var progress: Double = 0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var online = true
    @Published private(set) var zoom: Double = UserDefaults.standard.object(forKey: "tebyan.mac.pageZoom") as? Double ?? 1
    /// A file the page offered was saved (shown for a moment).
    @Published var notice: String?

    /// Optional so the shared native screens read it exactly as they read the iPhone shell's.
    private(set) var webView: WKWebView?
    /// Handoff (ShellContinuity): the page being read, offered to the person's other devices.
    var userActivity: NSUserActivity?

    private var observations: [NSKeyValueObservation] = []
    private let monitor = NWPathMonitor()
    private var popups: [MacPopup] = []
    private var downloads: [ObjectIdentifier: URL] = [:]
    private var site: URL { KitConfig.current.baseURL }

    func start() {
        guard webView == nil else { return }
        _ = TebyanNative.shared   // installs تبيان's identity (address, palette) before anything reads it
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()   // the sign-in survives a relaunch, as in a browser
        configuration.applicationNameForUserAgent = "TebyanMac/" + ((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0")
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = true
        ShellScript.install(on: configuration.userContentController)

        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsMagnification = false
        web.pageZoom = zoom
        web.underPageBackgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 15 / 255, green: 22 / 255, blue: 48 / 255, alpha: 1)
                : NSColor(srgbRed: 245 / 255, green: 246 / 255, blue: 249 / 255, alpha: 1)
        }
        #if DEBUG
        if #available(macOS 13.3, *) { web.isInspectable = true }
        #endif
        webView = web
        observations = [
            web.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                let value = w.estimatedProgress
                Task { @MainActor in self?.progress = value }
            },
            web.observe(\.canGoBack, options: [.new]) { [weak self] w, _ in
                let value = w.canGoBack
                Task { @MainActor in self?.canGoBack = value }
            },
            web.observe(\.canGoForward, options: [.new]) { [weak self] w, _ in
                let value = w.canGoForward
                Task { @MainActor in self?.canGoForward = value }
            },
        ]
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(online: up) }
        }
        monitor.start(queue: DispatchQueue(label: "tebyan.mac.network"))
        loadHome()
    }

    private func networkChanged(online up: Bool) {
        let was = online
        online = up
        // The connection came back while the «no connection» state was on screen: try again without being asked.
        if up, !was, case .failed = phase { loadHome() }
    }

    // MARK: Page controls

    func loadHome() {
        phase = .loading
        webView?.load(URLRequest(url: site, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 45))
    }

    func reload() {
        guard let web = webView else { return }
        if case .failed = phase { loadHome(); return }
        if web.url == nil { loadHome() } else { web.reload() }
    }

    func back() { if webView?.canGoBack == true { webView?.goBack() } }
    func forward() { if webView?.canGoForward == true { webView?.goForward() } }
    func openInBrowser() { NSWorkspace.shared.open(currentPublicURL ?? site) }

    /// The address of the page on screen, if it is one of the site's own.
    var currentPublicURL: URL? {
        guard let url = webView?.url, MacNavigation.decide(url: url, isMainFrame: true, site: site) == .allow, url.scheme == "https" else { return nil }
        return url
    }

    func setZoom(_ value: Double) {
        zoom = min(2, max(0.6, (value * 100).rounded() / 100))
        webView?.pageZoom = zoom
        UserDefaults.standard.set(zoom, forKey: "tebyan.mac.pageZoom")
    }

    func printPage() {
        guard let web = webView, let window = web.window else { return }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let operation = web.printOperation(with: info)
        operation.view?.frame = web.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: Pop-ups

    fileprivate func closed(_ popup: MacPopup) { popups.removeAll { $0 === popup } }

    private func window(for webView: WKWebView) -> NSWindow? { webView.window ?? self.webView?.window ?? NSApp.keyWindow }

    private func finish(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        phase = .shown
    }

    private func fail(_ webView: WKWebView, _ error: Error) {
        guard webView === self.webView else { return }
        let e = error as NSError
        // A navigation the app itself turned away (a link sent to the browser, a download) is not a failure.
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { if webView.url != nil { phase = .shown }; return }
        let offline = e.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff].contains(e.code)
        phase = .failed(offline: offline || !online)
        ShellModel.shared.pageWentAway()
    }
}

// MARK: - Navigation

extension MacWebHost: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView === self.webView, case .failed = phase { phase = .loading }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(webView) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(webView, error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(webView, error) }

    /// The web content process was ended by the system (memory): bring the page back instead of a blank window.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        ShellModel.shared.pageWentAway()
        phase = .loading
        if webView.url != nil { webView.reload() } else { loadHome() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if action.shouldPerformDownload { decisionHandler(.download, preferences); return }
        // No target frame = a new window is being asked for: createWebViewWith decides that one.
        let isMain = action.targetFrame?.isMainFrame ?? true
        switch MacNavigation.decide(url: action.request.url, isMainFrame: isMain, site: site) {
        case .allow:
            decisionHandler(.allow, preferences)
        case .external:
            // As in the iPhone app: an address outside تبيان opens in the person's browser, never inside the app.
            if let url = action.request.url { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel, preferences)
        case .redirect(let canonical) where isMain:
            // A Firebase alias of this site: the same page on the canonical host, where the shim and bridge are injected.
            decisionHandler(.cancel, preferences)
            webView.load(URLRequest(url: canonical))
        case .redirect, .cancel:
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let attachment = ((response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().hasPrefix("attachment")
        decisionHandler(attachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
}

// MARK: - Downloads (the person chooses where each file goes)

extension MacWebHost: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = MacNavigation.safeFilename(suggestedFilename)
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard result == .OK, let url = panel.url else { completionHandler(nil); return }
            // WebKit will not write over a file: the person just agreed to replace it in the panel.
            try? FileManager.default.removeItem(at: url)
            self?.downloads[ObjectIdentifier(download)] = url
            completionHandler(url)
        }
        if let window = download.webView.flatMap({ self.window(for: $0) }) { panel.beginSheetModal(for: window, completionHandler: done) }
        else { done(panel.runModal()) }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        notice = KitConfig.say("حُفظ الملف: ", "Saved: ") + url.lastPathComponent
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        if (error as NSError).code != NSURLErrorCancelled { notice = KitConfig.say("تعذّر تنزيل الملف. أعد المحاولة.", "The file could not be downloaded. Try again.") }
    }
}

// MARK: - Dialogs, file inputs, pop-ups, camera and microphone

extension MacWebHost: WKUIDelegate {
    private func alert(_ message: String, for webView: WKWebView) -> NSAlert {
        let a = NSAlert()
        a.messageText = KitConfig.say(ShellBrand.name, ShellBrand.nameEn)
        a.informativeText = String(message.prefix(2000))
        a.icon = NSApp.applicationIconImage
        return a
    }

    private func present(_ alert: NSAlert, for webView: WKWebView, then: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = window(for: webView) { alert.beginSheetModal(for: window, completionHandler: then) } else { then(alert.runModal()) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = alert(message, for: webView)
        a.addButton(withTitle: KitConfig.say("حسنًا", "OK"))
        present(a, for: webView) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = alert(message, for: webView)
        a.addButton(withTitle: KitConfig.say("موافق", "OK"))
        a.addButton(withTitle: KitConfig.say("إلغاء", "Cancel"))
        present(a, for: webView) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = alert(prompt, for: webView)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = defaultText ?? ""
        a.accessoryView = field
        a.window.initialFirstResponder = field
        a.addButton(withTitle: KitConfig.say("موافق", "OK"))
        a.addButton(withTitle: KitConfig.say("إلغاء", "Cancel"))
        present(a, for: webView) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    /// `<input type="file">`: the system's own panel; the page receives only what the person picks.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        let done: (NSApplication.ModalResponse) -> Void = { completionHandler($0 == .OK ? panel.urls : nil) }
        if let window = window(for: webView) { panel.beginSheetModal(for: window, completionHandler: done) } else { done(panel.runModal()) }
    }

    /// `window.open` and `target="_blank"`: one of the site's own pages opens in a real child web view (it shares the
    /// session, can talk to its opener and can close itself); anything else goes to the person's browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        switch MacNavigation.decide(url: action.request.url, isMainFrame: true, site: site) {
        case .allow, .redirect:
            // An alias is created like the site's own page; its first navigation is then sent to the canonical host.
            let popup = MacPopup(configuration: configuration, features: windowFeatures, host: self, parent: window(for: webView))
            popups.append(popup)
            return popup.webView
        case .external:
            if let url = action.request.url { NSWorkspace.shared.open(url) }
            return nil
        case .cancel:
            return nil
        }
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.webView === webView }?.close()
    }

    /// Camera and microphone: only for تبيان's own pages, and only after macOS itself has asked the person (the
    /// first time) with the purpose written in Info.plist. A frame from anywhere else is refused.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard frame.isMainFrame, MacNavigation.allowsCapture(scheme: origin.protocol, host: origin.host, site: site) else { decisionHandler(.deny); return }
        let kinds: [AVMediaType] = type == .camera ? [.video] : type == .microphone ? [.audio] : [.video, .audio]
        Task { @MainActor in
            for kind in kinds {
                switch AVCaptureDevice.authorizationStatus(for: kind) {
                case .authorized: continue
                case .notDetermined: if await AVCaptureDevice.requestAccess(for: kind) { continue }; decisionHandler(.deny); return
                default: decisionHandler(.deny); return
                }
            }
            decisionHandler(.grant)
        }
    }
}

// MARK: - A pop-up: a real child web view in its own small window

@MainActor
final class MacPopup: NSObject, NSWindowDelegate {
    let webView: WKWebView
    private let window: NSWindow
    private weak var host: MacWebHost?
    private var title: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration, features: WKWindowFeatures, host: MacWebHost, parent: NSWindow?) {
        let width = min(1200, max(420, CGFloat(truncating: features.width ?? 560)))
        let height = min(1000, max(420, CGFloat(truncating: features.height ?? 720)))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        self.host = host
        super.init()
        webView.navigationDelegate = host
        webView.uiDelegate = host
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.title = ShellBrand.name
        window.delegate = self
        title = webView.observe(\.title, options: [.new]) { [weak window] w, _ in
            let t = w.title ?? ""
            Task { @MainActor in if !t.isEmpty { window?.title = t } }
        }
        if let parent {
            let p = parent.frame
            window.setFrameOrigin(NSPoint(x: p.midX - width / 2, y: p.midY - height / 2))
        } else { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func windowWillClose(_ notification: Notification) {
        title = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        host?.closed(self)
    }
}
