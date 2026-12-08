import SwiftUI
import AppKit
import Combine
import WebKit

// MARK: - The Mac shell's model
//
// The same contract as the iPhone and iPad shell (apple/ios/App/App/NativeShell.swift), so the native screens are the
// very same files: ONE web view holds the page (its Firebase session, App Check, the library and the AI consent all
// live there), the shell reads the destinations the page itself publishes (`window.__nativeNav`), and choosing one
// presses the page's own control. The shell never decides what a person may open.

struct ShellNavItem: Identifiable, Hashable {
    let id: String
    let label: String
    let badge: Int
    var symbol: String = "square.grid.2x2"
    var tab: Bool = false
    var group: String = ""
}

struct ShellRequest: Equatable {
    let id: String
    let at = Date()
}

/// Where the web view sits; the page hides the web controls the native chrome replaces there.
enum ShellPlacement: String {
    case bare = ""
    case tabs
    case stack
    case split
}

enum ShellBrand {
    static let name = "تبيان"
    static let nameEn = "Tebyan"
    static let primary = Color(red: 0.208, green: 0.325, blue: 0.604)
    static let deep = Color(red: 0.059, green: 0.086, blue: 0.188)
}

@MainActor
final class ShellModel: ObservableObject {
    static let shared = ShellModel()

    let bridge = MacWebHost()

    @Published private(set) var destinations: [ShellNavItem] = []
    @Published private(set) var active: String?
    @Published private(set) var canSearch = false
    @Published var pageReady = false
    @Published var request: ShellRequest?
    /// "auto" | "light" | "dark". Kept across launches so the window opens in the person's choice before the page has loaded.
    @Published private(set) var themePref: String
    /// Bumped to put the caret in the toolbar's ask field (⌘L, ⌘F).
    @Published var focusAsk = 0

    private static let themeKey = "tebyan.mac.themePref"
    private static let lastKey = "tebyan.mac.lastDestination"

    /// The page has published its destinations (it does for a visitor too: browsing works signed out).
    var signedIn: Bool { !destinations.isEmpty }

    /// What the sidebar lists before the page has answered: the site's own five, so the window is never empty.
    static func fallback(english: Bool) -> [ShellNavItem] {
        let g = english ? "Tebyan" : "تبيان"
        return [
            ShellNavItem(id: "home", label: english ? "Home" : "الرئيسية", badge: 0, symbol: "house", tab: true, group: g),
            ShellNavItem(id: "qawlfasl", label: english ? "Qawl Fasl" : "قول فصل", badge: 0, symbol: "checkmark.seal", tab: true, group: g),
            ShellNavItem(id: "ask", label: english ? "Ask" : "اسأل", badge: 0, symbol: "questionmark.bubble", tab: true, group: g),
            ShellNavItem(id: "mylibrary", label: english ? "Library" : "مكتبتي", badge: 0, symbol: "books.vertical", tab: true, group: g),
            ShellNavItem(id: "discover", label: english ? "All services" : "كل الخدمات", badge: 0, symbol: "square.grid.3x3", tab: false, group: g),
        ]
    }

    func grouped(_ list: [ShellNavItem]) -> [(title: String, items: [ShellNavItem])] {
        var out: [(title: String, items: [ShellNavItem])] = []
        for item in list {
            if let i = out.firstIndex(where: { $0.title == item.group }) { out[i].items.append(item) }
            else { out.append((item.group, [item])) }
        }
        return out
    }

    func label(for id: String) -> String {
        if id == ShellScript.accountID { return KitConfig.say("الحساب والإعدادات", "Account & settings") }
        if id == ShellScript.searchID { return KitConfig.say("بحث سريع", "Quick search") }
        return destinations.first { $0.id == id }?.label ?? ShellBrand.name
    }

    var placement: ShellPlacement = .split {
        didSet { if placement != oldValue { pushPlacement() } }
    }

    private var pending: [() -> Void] = []
    private var restored = false

    private init() {
        themePref = UserDefaults.standard.string(forKey: Self.themeKey) ?? "auto"
        ShellScript.placement = .split
    }

    /// Called at launch: the web view is made and the page starts loading.
    func start() { bridge.start() }

    // MARK: Web → native

    func receive(_ body: Any) {
        guard let dict = body as? [String: Any] else { return }
        if (dict["kind"] as? String) == "ready" {
            if !pageReady { pageReady = true }
            return
        }
        if (dict["kind"] as? String) == "print" { bridge.printPage(); return }
        TebyanNative.shared.receive(dict["data"])
        let wasSignedIn = signedIn
        let list: [ShellNavItem] = (dict["dock"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty else { return nil }
            return ShellNavItem(id: id, label: (d["label"] as? String) ?? id, badge: (d["badge"] as? Int) ?? 0,
                                symbol: (d["symbol"] as? String) ?? "square.grid.2x2",
                                tab: (d["tab"] as? Bool) ?? false, group: (d["group"] as? String) ?? "")
        }
        if let p = dict["themePref"] as? String { adoptTheme(p) }
        ShellContinuity.shared.pageChanged()
        let search = (dict["search"] as? Bool) ?? false
        if search != canSearch { canSearch = search }
        if list != destinations { destinations = list }
        let a = dict["active"] as? String
        if a != active {
            active = a
            if restored, let a, list.contains(where: { $0.id == a }) { UserDefaults.standard.set(a, forKey: Self.lastKey) }
        }
        if !wasSignedIn && signedIn {
            pageReady = true
            // Window restoration: back to the section the person left (the page always opens on its home).
            if !restored {
                restored = true
                if pending.isEmpty, let last = UserDefaults.standard.string(forKey: Self.lastKey), last != "home",
                   list.contains(where: { $0.id == last }) {
                    pending.append { [weak self] in self?.openDestination(last) }
                }
            }
            let queue = pending
            pending = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { queue.forEach { $0() } }
        }
    }

    /// The page reloaded or went away: what it published is no longer true until it says so again.
    func pageWentAway() {
        if pageReady { pageReady = false }
    }

    // MARK: Appearance — تلقائي / نهاري / ليلي (the page owns the choice; the window follows it)

    private func adoptTheme(_ pref: String) {
        guard ["auto", "light", "dark"].contains(pref), pref != themePref else { return }
        themePref = pref
        UserDefaults.standard.set(pref, forKey: Self.themeKey)
        applyAppearance()
    }

    func applyAppearance() {
        // nil = follow the Mac. The page's prefers-color-scheme follows the window, so «تلقائي» keeps tracking.
        NSApp?.appearance = themePref == "dark" ? NSAppearance(named: .darkAqua) : themePref == "light" ? NSAppearance(named: .aqua) : nil
    }

    func setTheme(_ pref: String) {
        guard ["auto", "light", "dark"].contains(pref) else { return }
        adoptTheme(pref)
        whenSignedIn { self.run("window.__nativeShell && window.__nativeShell.theme(\(Self.quote(pref)))") }
    }

    // MARK: Native → web

    func openDestination(_ id: String) {
        if id == ShellScript.accountID { run("window.__nativeShell && window.__nativeShell.account()") }
        else if id == ShellScript.searchID { openSearch() }
        else {
            TebyanNative.shared.expect(id)
            run("window.__nativeShell && window.__nativeShell.dock(\(Self.quote(id)))")
        }
    }
    func openSearch() { run("window.__nativeShell && window.__nativeShell.search()") }

    /// A destination asked for from outside the page (sidebar, menu bar, a link, Handoff).
    func open(_ id: String) { whenSignedIn { self.request = ShellRequest(id: id) } }

    func whenSignedIn(_ action: @escaping () -> Void) {
        if signedIn { action() } else { pending.append(action) }
    }

    func pushPlacement() {
        ShellScript.placement = placement
        run("window.__nativeShell && window.__nativeShell.place(\(Self.quote(placement.rawValue)))")
    }

    private func run(_ js: String) { bridge.webView?.evaluateJavaScript(js, completionHandler: nil) }
    func runPage(_ js: String) { run(js) }

    static func quote(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }
}

// MARK: - The page script

enum ShellScript {
    static let handlerName = "nativeShell"
    static let moreID = "__more"
    static let accountID = "__account"
    static let searchID = "__search"
    static var placement: ShellPlacement = .split
    private static var handler: Handler?

    static func install(on controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: handlerName)
        let h = Handler()
        handler = h
        controller.add(h, name: handlerName)
        controller.addUserScript(WKUserScript(source: platform, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let js = source.replacingOccurrences(of: "__PLACEMENT__", with: placement.rawValue)
        controller.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    private final class Handler: NSObject, WKScriptMessageHandler {
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            // Only تبيان's own page, in the main frame of the app's one web view (never a pop-up), speaks to the shell.
            guard message.frameInfo.isMainFrame, message.webView === ShellModel.shared.bridge.webView,
                  message.frameInfo.securityOrigin.protocol == "https",
                  message.frameInfo.securityOrigin.host == KitConfig.current.baseURL.host else { return }
            let body = message.body
            Task { @MainActor in ShellModel.shared.receive(body) }
        }
    }

    /// The page asks one question to know it is inside تبيان's Apple app (src/lib/appleNativeShell.ts): the Mac app
    /// answers it the way the iPhone app does, so the Mac gets the very behaviour Apple already reviewed there: the
    /// site's own email-and-password sign-in only (guideline 4.8; Google also refuses an embedded web view), the
    /// native-screens bridge (`window.__nativeRequest`), and no purchase wording (3.1.1). No plugin is offered, so
    /// every plugin lookup in the page finds nothing and takes its browser path. `window.print()` does nothing in a
    /// Mac web view on its own, so it is handed to the app's print panel.
    private static let platform = #"""
    (function () {
      if (location.protocol !== 'https:' || location.hostname !== '__HOST__') return;
      if (!window.Capacitor) {
        window.Capacitor = {
          isNativePlatform: function () { return true; },
          getPlatform: function () { return 'ios'; },
          isPluginAvailable: function () { return false; },
          Plugins: {}
        };
      }
      window.__tebyanMac = true;
      var MH = window.webkit && window.webkit.messageHandlers;
      if (MH && MH.nativeShell) {
        window.print = function () { try { MH.nativeShell.postMessage({ kind: 'print' }); } catch (e) {} };
      }
    })();
    """#.replacingOccurrences(of: "__HOST__", with: KitConfig.current.baseURL.host ?? "")

    /// The same reader as the iPhone shell's (NativeShell.swift): the page's own dock, pressed through the page's own actions.
    private static let source = #"""
    (function () {
      if (window.__nativeShell) return;
      var MH = window.webkit && window.webkit.messageHandlers;
      if (!MH || !MH.nativeShell) return;
      var root = document.documentElement;
      var STYLE = [".tb-tabbar"];
      function ensureStyle() {
        if (document.getElementById('native-shell-style')) return;
        var s = document.createElement('style');
        s.id = 'native-shell-style';
        s.textContent = STYLE.map(function (sel) { return 'html[data-native-shell] ' + sel + '{display:none!important}'; }).join('\n');
        (document.head || root).appendChild(s);
      }
      function place(p) {
        if (p) root.setAttribute('data-native-shell', p); else root.removeAttribute('data-native-shell');
        try { window.dispatchEvent(new CustomEvent('native-shell-place', { detail: p || '' })); } catch (e) {}
        schedule();
      }
      function read() {
        var n = window.__nativeNav || {};
        var items = Array.isArray(n.items) ? n.items : [];
        return { dock: items.map(function (i) { return { id: String(i.id), label: String(i.label || i.id), badge: Number(i.badge) || 0,
                   symbol: String(i.symbol || 'square.grid.2x2'), tab: !!i.tab, group: String(i.group || '') }; }),
                 active: items.length ? (n.active || null) : null,
                 themePref: n.themePref || null, search: !!n.search,
                 data: window.__nativeData || null };
      }
      var last = '', timer = 0;
      function send() {
        timer = 0;
        var json = JSON.stringify(read());
        if (json === last) return;
        last = json;
        post(JSON.parse(json));
      }
      function schedule() { if (!timer) timer = setTimeout(send, 80); }
      function post(msg) { try { MH.nativeShell.postMessage(msg); } catch (e) {} }
      function watchReady() {
        var tries = 0;
        (function look() {
          var r = document.getElementById('root') || document.body;
          if (r && r.firstElementChild && r.textContent.trim().length > 0) {
            requestAnimationFrame(function () { requestAnimationFrame(function () { post({ kind: 'ready' }); }); });
            return;
          }
          if (++tries < 300) setTimeout(look, 100); else post({ kind: 'ready' });
        })();
      }
      function act(name, arg) { var a = window.__nativeNavActions; if (a && typeof a[name] === 'function') { a[name](arg); schedule(); } }
      window.__nativeShell = {
        place: place,
        dock: function (id) { act('open', id); },
        search: function () { act('search'); },
        account: function () { act('account'); },
        theme: function (p) { act('theme', p); },
        refresh: function () { last = ''; schedule(); }
      };
      function start() {
        ensureStyle();
        place('__PLACEMENT__');
        window.addEventListener('native-nav', schedule);
        window.addEventListener('native-data', schedule);
        window.addEventListener('storage', schedule);
        schedule();
        watchReady();
      }
      if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
    })();
    """#
}

// MARK: - The slot that shows the one web view

/// The page's place in the window. The web view is created once and only ever moves between slots.
struct WebSlot: NSViewRepresentable {
    var placement: ShellPlacement
    var stopsAtBottomBar = false

    func makeNSView(context: Context) -> Container { Container() }

    func updateNSView(_ view: Container, context: Context) {
        ShellModel.shared.placement = placement
        view.adopt()
    }

    final class Container: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { adopt() }
        }

        func adopt() {
            guard window != nil, let web = ShellModel.shared.bridge.webView, web.superview !== self else { return }
            web.removeFromSuperview()
            web.translatesAutoresizingMaskIntoConstraints = false
            addSubview(web)
            NSLayoutConstraint.activate([
                web.topAnchor.constraint(equalTo: topAnchor), web.bottomAnchor.constraint(equalTo: bottomAnchor),
                web.leadingAnchor.constraint(equalTo: leadingAnchor), web.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }
    }
}
