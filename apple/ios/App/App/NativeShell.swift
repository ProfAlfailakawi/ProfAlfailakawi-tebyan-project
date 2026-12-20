import SwiftUI
import UIKit
import Combine
import WebKit
import TipKit
import CoreSpotlight
import UniformTypeIdentifiers

// MARK: - Native shell (SwiftUI) around تبيان's web screens (generated from shellkit)
//
// The app keeps ONE Capacitor web view (MainViewController): passkeys, print,
// downloads, links and the Duo geometry bridge all live on it and keep working
// unchanged. The SwiftUI shell only adds native chrome for a signed-in teacher:
//   · compact width (iPhone, Duo closed): TabView with the system tab bar;
//   · regular width (iPad, Mac, Duo open):  NavigationSplitView with a sidebar.
// The single web view moves into whichever container is on screen.
//
// The shell never decides what a person may open. It reads the destinations the
// web app itself renders for the signed-in teacher (its dock) and, when one is
// chosen, presses that same web control. Roles, routes and rules stay in the web
// app and the server. A student (and anyone signed out) sees the page bare, as
// before: no native chrome around an exam.

struct ShellNavItem: Identifiable, Hashable {
    let id: String
    let label: String
    let badge: Int
    /// SF Symbol chosen by the web app for this destination.
    var symbol: String = "square.grid.2x2"
    /// The web app asks for this destination in the iPhone tab bar (at most four).
    var tab: Bool = false
    /// Section title in «المزيد» and the sidebar.
    var group: String = ""
}

struct ShellRequest: Equatable {
    let id: String
    let at = Date()
}

/// Where the web view currently sits; the page's stylesheet hides the web
/// controls the native chrome replaces in that position.
enum ShellPlacement: String {
    case bare = ""        // signed out, student, loading: the page as it is today
    case tabs             // root of an iPhone tab
    case stack            // pushed from «المزيد», under a native navigation bar
    case split            // detail column of the split view
}

enum ShellBrand {
    static let name = "تبيان"
    static let mark = "ت"
    static let primary = Color(red: 0.208, green: 0.325, blue: 0.604)
    static let deep = Color(red: 0.059, green: 0.086, blue: 0.188)
    static let menuID = "com.dralfailakawi.tebyan.ios.go"
}

@MainActor
final class ShellModel: ObservableObject {
    static let shared = ShellModel()

    let bridge = MainViewController()
    /// iPhone Duo closed, as UIKit reports it (MainViewController.publishDuoGeometry → TebyanDuoRail.isClosed).
    @Published var duoSideRail = false { didSet { syncDuoRailAttribute() } }
    /// Duo closed with a rail button to draw: web tabs show the bar and their page starts below it.
    var duoRailBar: Bool { (duoSideRail || customRail) && ShellRailButtons.drawsAny() }
    /// iPhone Duo open: the app draws its own rail (`DuoRailShell`, rules v1.1), so no system tab bar is expected.
    @Published var customRail = false { didSet { if customRail != oldValue { syncDuoRailAttribute() } } }
    private var duoRailAttribute: Bool?

    /// Marks the page (data-duo-rail, TebyanDuoRail.attributeScript) only while it is shown in a top-level web tab whose
    /// rail bar is visible; «المزيد» and native screens' web layers never. `force` after a load or a reload.
    func syncDuoRailAttribute(force: Bool = false) {
        if force { applySplitSidebarAttribute() }
        let mark = TebyanDuoRail.marksPage(bar: duoRailBar, place: railPlace)
        guard force || mark != duoRailAttribute else { return }
        duoRailAttribute = mark
        bridge.webView?.evaluateJavaScript(TebyanDuoRail.attributeScript(mark: mark), completionHandler: nil)
    }

    /// iPad, Mac and Duo open: the split shell's sidebar is on screen. Its toolbar already has search and its list
    /// already has «كل الخدمات» and the theme picker, so the page drops its own copies (html[data-split-sidebar],
    /// ShellScript STYLE) and a native screen's toolbar drops its search (ShellRailButtons): no control twice.
    @Published var splitSidebar = false { didSet { if splitSidebar != oldValue { applySplitSidebarAttribute() } } }
    /// Also re-applied after every load (syncDuoRailAttribute(force:)): a new document starts without it.
    func applySplitSidebarAttribute() {
        let js = splitSidebar
            ? "document.documentElement.setAttribute('data-split-sidebar','1')"
            : "document.documentElement.removeAttribute('data-split-sidebar')"
        bridge.webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// The places on screen, last appeared last (a tab can appear before the previous one disappears).
    private var railPlaces: [(id: String, place: TebyanDuoRail.Place)] = []
    var railPlace: TebyanDuoRail.Place { railPlaces.last?.place ?? .elsewhere }
    func enterRailPlace(_ id: String, _ place: TebyanDuoRail.Place) {
        railPlaces.removeAll { $0.id == id }
        railPlaces.append((id, place))
        syncDuoRailAttribute()
    }
    func leaveRailPlace(_ id: String) {
        railPlaces.removeAll { $0.id == id }
        syncDuoRailAttribute()
    }

    /// Every destination of the teacher's dock, in the web's order, «الرئيسية» first.
    @Published private(set) var destinations: [ShellNavItem] = [] { didSet { syncDuoRailAttribute() } }
    @Published private(set) var active: String?
    /// The web dock offers quick search (admin teachers).
    @Published private(set) var canSearch = false { didSet { syncDuoRailAttribute() } }
    @Published var pageReady = false
    @Published var request: ShellRequest?
    /// «شاشة القفل» is the page on screen (pushed in «المزيد», or in the sidebar's detail column), so folding keeps it.
    @Published var lockPageOpen = false
    /// The page's theme choice ("auto" | "light" | "dark"), mirrored so the native picker shows the truth.
    @Published private(set) var themePref = "auto"

    /// Signed in as a teacher = the web app renders its dock. Before that the page is shown bare.
    var signedIn: Bool { !destinations.isEmpty }

    /// The iPhone tab bar: the destinations the web app marks as tabs (at most four); the rest live under «المزيد».
    var tabs: [ShellNavItem] { Array(destinations.filter(\.tab).prefix(4)) }
    var moreItems: [ShellNavItem] { let t = Set(tabs.map(\.id)); return destinations.filter { !t.contains($0.id) } }
    /// Destinations grouped as the web app groups them, in order.
    func grouped(_ list: [ShellNavItem]) -> [(title: String, items: [ShellNavItem])] {
        var out: [(title: String, items: [ShellNavItem])] = []
        for item in list {
            if let i = out.firstIndex(where: { $0.title == item.group }) { out[i].items.append(item) }
            else { out.append((item.group, [item])) }
        }
        return out
    }

    func label(for id: String) -> String {
        if id == ShellScript.accountID { return "الحساب والإعدادات" }
        if id == ShellScript.searchID { return "بحث سريع" }
        return destinations.first { $0.id == id }?.label ?? ShellBrand.name
    }

    var placement: ShellPlacement = .bare {
        didSet { if placement != oldValue { pushPlacement() } }
    }

    private var pending: [() -> Void] = []

    // MARK: Web → native

    func receive(_ body: Any) {
        guard let dict = body as? [String: Any] else { return }
        if (dict["kind"] as? String) == "ready" {
            if !pageReady { pageReady = true }
            #if DEBUG
            ShellDebug.readyHook(signedIn: signedIn)
            #endif
            return
        }
        TebyanNative.shared.receive(dict["data"])
        let wasSignedIn = signedIn
        let list: [ShellNavItem] = (dict["dock"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty else { return nil }
            return ShellNavItem(id: id, label: (d["label"] as? String) ?? id, badge: (d["badge"] as? Int) ?? 0,
                                symbol: (d["symbol"] as? String) ?? "square.grid.2x2",
                                tab: (d["tab"] as? Bool) ?? false, group: (d["group"] as? String) ?? "")
        }
        applyTheme(dict["themePref"] as? String)
        ShellContinuity.shared.pageChanged()
        ShellNotifications.shared.installIfNeeded()
        let search = (dict["search"] as? Bool) ?? false
        if search != canSearch { canSearch = search }
        if list.map(\.id) != destinations.map(\.id) || search != canSearch {
            DispatchQueue.main.async { UIMenuSystem.main.setNeedsRebuild() }
        }
        if list != destinations { destinations = list; publishSystemEntries(list) }
        let a = dict["active"] as? String
        if a != active { active = a }
        if !wasSignedIn && signedIn {
            pageReady = true
            let queue = pending
            pending = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { queue.forEach { $0() } }
        }
    }

    // MARK: System entry points — Home Screen quick actions and Spotlight
    //
    // Only the destinations the page already published for the signed-in account. Signing out
    // publishes none, which clears both, so nothing of one account is left for the next.
    private static let spotlightDomain = "shell.destinations"
    private func publishSystemEntries(_ list: [ShellNavItem]) {
        let available = list.filter(\.tab) + list.filter { !$0.tab }
        let titles = ["اسأل تبيان", "اسأل", "قول فصل", "مكتبتي", "الخدمات"]
        let first = titles.compactMap { title in available.first { $0.label == title } }
        let ordered = first + available.filter { item in !first.contains { $0.id == item.id } }
        UIApplication.shared.shortcutItems = ordered.prefix(4).map {
            UIApplicationShortcutItem(type: "shell.open", localizedTitle: $0.label, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: $0.symbol),
                                      userInfo: ["id": $0.id as NSString])
        }
        let items = ordered.map { d -> CSSearchableItem in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = d.label
            a.contentDescription = ShellBrand.name
            a.keywords = [d.label, ShellBrand.name]
            return CSSearchableItem(uniqueIdentifier: "shell:" + d.id, domainIdentifier: Self.spotlightDomain, attributeSet: a)
        }
        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in
            if !items.isEmpty { index.indexSearchableItems(items, completionHandler: nil) }
        }
    }

    /// A Home Screen quick action: opens its destination once the page is signed in.
    static func handle(shortcut: UIApplicationShortcutItem) -> Bool {
        guard shortcut.type == "shell.open", let id = shortcut.userInfo?["id"] as? String else { return false }
        shared.open(id)
        return true
    }

    /// A Spotlight result (a destination or an answer), or a page continued from another device (Handoff).
    static func handle(activity: NSUserActivity) -> Bool {
        if activity.activityType == "com.dralfailakawi.tebyan.ios.watch.open" {
            guard activity.userInfo?["route"] as? String == "mylibrary" else { return true }
            shared.open("mylibrary")
            return true
        }
        if let id = KitSpotlight.routeID(from: activity) { return TebyanCompanion.shared.route(spotlightID: id) }
        // A universal link (Associated Domains «applinks:», see public/.well-known/apple-app-site-association).
        if activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL,
           TebyanCompanion.shared.handle(webURL: url) { return true }
        return ShellContinuity.shared.continueActivity(activity)
    }

    /// The page's theme choice (account menu): «فاتح» is the default, «تلقائي» follows the
    /// device. The native bars follow it so they never disagree with the page. Under
    /// «تلقائي» the window stays unspecified, so the page's prefers-color-scheme keeps tracking.
    private var appliedThemePref = ""
    private func applyTheme(_ pref: String?) {
        let p = pref ?? "auto"
        let style: UIUserInterfaceStyle = p == "dark" ? .dark : p == "auto" ? .unspecified : .light
        let windows = bridge.viewIfLoaded?.window?.windowScene?.windows ?? []
        guard p != appliedThemePref || windows.contains(where: { $0.overrideUserInterfaceStyle != style }) else { return }
        appliedThemePref = p
        if themePref != p { themePref = p }
        for w in windows { w.overrideUserInterfaceStyle = style }
    }

    /// The native picker's choice: the page owns the preference (it is the one stored and shared with the site),
    /// so the choice goes there and comes back through the next message, which also restyles the native bars.
    func setTheme(_ pref: String) {
        guard ["auto", "light", "dark"].contains(pref) else { return }
        run("window.__nativeShell && window.__nativeShell.theme(\(Self.quote(pref)))")
        applyTheme(pref)
    }

    // MARK: Native → web

    func openDestination(_ id: String) {
        DuoTabLoading.shared.track(bridge.webView)
        if id == ShellScript.accountID { run("window.__nativeShell && window.__nativeShell.account()") }
        else if id == ShellScript.searchID { openSearch() }
        else {
            TebyanNative.shared.expect(id)
            run("window.__nativeShell && window.__nativeShell.dock(\(Self.quote(id)))")
        }
    }
    func openSearch() { run("window.__nativeShell && window.__nativeShell.search()") }

    /// A destination asked for from outside the page (menu bar, ⌘ shortcut). Selected as a tap would be.
    func open(_ id: String) { whenSignedIn { self.request = ShellRequest(id: id) } }

    func whenSignedIn(_ action: @escaping () -> Void) {
        if signedIn { action() } else { pending.append(action) }
    }

    func pushPlacement() {
        ShellScript.placement = placement
        run("window.__nativeShell && window.__nativeShell.place(\(Self.quote(placement.rawValue)))")
    }

    private func run(_ js: String) {
        bridge.webView?.evaluateJavaScript(js, completionHandler: nil)
    }
    func runPage(_ js: String) { run(js) }

    static func quote(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }
}

// MARK: - The page script (read the web's own dock; press its own controls)

enum ShellScript {
    static let handlerName = "nativeShell"
    static let moreID = "__more"
    static let accountID = "__account"
    static let searchID = "__search"
    static let guideID = "__guide"
    static let lockID = "__lock"
    /// Read at document start so a reload keeps the right chrome hidden.
    static var placement: ShellPlacement = .bare
    private static var handler: Handler?

    static func install(on webView: WKWebView) {
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: handlerName)
        let h = Handler()
        handler = h
        controller.add(h, name: handlerName)
        let js = source.replacingOccurrences(of: "__PLACEMENT__", with: placement.rawValue)
        controller.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // The first document may already be loading: run once now as well (idempotent).
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private final class Handler: NSObject, WKScriptMessageHandler {
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            let body = message.body
            Task { @MainActor in ShellModel.shared.receive(body) }
        }
    }

    // CSS: only hides the web dock the native chrome now provides, and only while
    // the page is inside the native shell (html[data-native-shell]).
    private static let source = #"""
    (function () {
      if (window.__nativeShell) return;
      var MH = window.webkit && window.webkit.messageHandlers;
      if (!MH || !MH.nativeShell) return;
      var root = document.documentElement;
      // The web app publishes its own destinations (src/native/nativeNav.ts):
      //   window.__nativeNav = { items:[{id,label,badge,symbol,tab,group}], active, themePref, search }
      //   window.__nativeNavActions = { open(id), account(), search() }
      // and fires 'native-nav' whenever they change. Signed out (or a role that gets no
      // native chrome) = no items: the page is shown bare.
      // A selector that starts with '[' is one more attribute of <html> itself: with the split shell's sidebar on
      // screen (data-split-sidebar) its «كل الخدمات» row and theme picker stand in for the page's top-bar copies.
      var STYLE = [".tb-tabbar",
                   "[data-native-shell=\"split\"][data-split-sidebar] .tebyan-services-button",
                   "[data-native-shell=\"split\"][data-split-sidebar] .tb-header-theme",
                   // One control once (rules q11/q12): home and services are in the tab bar / sidebar, account, search and
                   // the guide are native, and the theme lives in «المزيد» / the sidebar. The demo mark stays.
                   "header.tebyan-app-header .tebyan-floating-nav",
                   "header.tebyan-app-header .tebyan-action-pill",
                   ".duo-dock"];
      // The room the header held goes back to the page (not while the demo mark is shown there).
      var NODEMO = 'html[data-native-shell]:not(#_) body:not(:has(.tebyan-header-actions > :not(.tebyan-action-pill))) ';
      var LAYOUT = [NODEMO + 'main.tebyan-route-shell[class*="tebyan-route-"]{padding-top:8px!important}',
                    NODEMO + '{--book-top:8px!important}',
                    // The emptied header is only a fading band over the first lines of the page.
                    NODEMO + 'header.tebyan-app-header{background:none!important;box-shadow:none!important;backdrop-filter:none!important;-webkit-backdrop-filter:none!important;pointer-events:none}',
                    NODEMO + 'header.tebyan-app-header::after{display:none!important}',
                    'html[data-native-shell]:not(#_) .tebyan-page-back{top:8px!important}',
                    'html[data-native-shell]:not(#_)[data-device="duo"] body main.tebyan-route-shell[class*="tebyan-route-"]{padding-bottom:12px!important}'];
      function ensureStyle() {
        if (document.getElementById('native-shell-style')) return;
        var s = document.createElement('style');
        s.id = 'native-shell-style';
        s.textContent = STYLE.map(function (sel) { return 'html' + (sel.charAt(0) === '[' ? '' : '[data-native-shell] ') + sel + '{display:none!important}'; }).concat(LAYOUT).join('\n');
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

// MARK: - The slot that hosts the single web view

/// A container that takes the shared web view when it appears on screen.
final class WebSlotController: UIViewController {
    var placement: ShellPlacement = .bare
    /// iPhone tabs: the page ends above the glass tab bar, so no web control sits under it.
    var stopsAtBottomBar = false
    private var bottom: NSLayoutConstraint?
    private var bottomIsOverBar = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "ShellBackground") ?? .systemBackground
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        adopt()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        adopt()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Safety net: a slot that is on screen while the web view is nowhere takes it.
        let web = ShellModel.shared.bridge
        if view.window != nil, web.viewIfLoaded?.window == nil { adopt() }
        pinBottom()
        // A fold or a sidebar can change the page's width without a window transition reaching
        // this slot (half-open iPhone Duo kept a squeezed home page). Any real size change of
        // the web view tells the page to lay out again.
        if web.parent === self {
            let size = web.view.bounds.size
            if size.width > 0, size != lastWebSize {
                lastWebSize = size
                relayoutPage()
            }
        }
    }
    private var lastWebSize: CGSize = .zero

    /// The page stops above the tab bar only while that bar runs along the bottom. When the
    /// system sets the tabs down the side (iPhone Duo closed), the page reaches the bottom edge.
    private var bottomOverBar: Bool {
        guard stopsAtBottomBar, let bar = tabBarController?.tabBar, !bar.isHidden, bar.window != nil else { return false }
        let frame = bar.convert(bar.bounds, to: view)
        return frame.width > frame.height && frame.minY > view.bounds.midY
    }

    private func pinBottom() {
        let web = ShellModel.shared.bridge
        guard web.parent === self, let current = bottom else { return }
        let overBar = bottomOverBar
        if overBar == bottomIsOverBar { return }
        current.isActive = false
        let b = web.view.bottomAnchor.constraint(equalTo: overBar ? view.safeAreaLayoutGuide.bottomAnchor : view.bottomAnchor)
        b.isActive = true
        bottom = b
        bottomIsOverBar = overBar
    }

    func adopt() {
        let model = ShellModel.shared
        let web = model.bridge
        model.placement = placement
        #if DEBUG
        NSLog("[NativeShell] adopt placement=%@ already=%d", placement.rawValue, web.parent === self ? 1 : 0)
        #endif
        guard web.parent !== self else { return }
        if web.parent != nil {
            web.willMove(toParent: nil)
            web.view.removeFromSuperview()
            web.removeFromParent()
        }
        addChild(web)
        web.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web.view)
        let bottomAnchor = stopsAtBottomBar ? view.safeAreaLayoutGuide.bottomAnchor : view.bottomAnchor
        let b = web.view.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom = b
        bottomIsOverBar = stopsAtBottomBar
        NSLayoutConstraint.activate([
            // Inside the shell the page starts under the status bar, never behind it: the web
            // header has no safe-area padding of its own. Signed out, the page is shown as before.
            web.view.topAnchor.constraint(equalTo: placement == .bare ? view.topAnchor : view.safeAreaLayoutGuide.topAnchor),
            web.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            b
        ])
        web.didMove(toParent: self)
        relayoutPage()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.relayoutPage() }
    }

    /// A page that measured itself while the web view was elsewhere (another slot, another
    /// screen of a foldable) can keep that layout: tell it, the way a window resize would.
    private func relayoutPage() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, ShellModel.shared.bridge.parent === self else { return }
            guard let webView = ShellModel.shared.bridge.webView else { return }
            webView.setNeedsLayout()
            webView.layoutIfNeeded()
            webView.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        }
    }
}

struct WebSlot: UIViewControllerRepresentable {
    var placement: ShellPlacement
    var stopsAtBottomBar = false

    func makeUIViewController(context: Context) -> WebSlotController {
        let c = WebSlotController()
        c.placement = placement
        c.stopsAtBottomBar = stopsAtBottomBar
        return c
    }

    func updateUIViewController(_ c: WebSlotController, context: Context) {
        if c.placement != placement || c.stopsAtBottomBar != stopsAtBottomBar {
            c.placement = placement
            c.stopsAtBottomBar = stopsAtBottomBar
            if c.view.window != nil {
                // Re-pin with the new placement.
                let web = ShellModel.shared.bridge
                if web.parent === c {
                    web.willMove(toParent: nil); web.view.removeFromSuperview(); web.removeFromParent()
                }
                c.adopt()
            }
        }
    }
}


// MARK: - Icons for the web's destinations (visual only; unknown ones get a neutral glyph)

@MainActor
enum ShellSymbols {
    static func symbol(for id: String) -> String {
        switch id {
        case ShellScript.searchID: return "magnifyingglass"
        case ShellScript.moreID: return "ellipsis.circle"
        case ShellScript.accountID: return "person.crop.circle"
        case ShellScript.guideID: return "questionmark.circle"
        case ShellScript.lockID: return "lock.iphone"
        default: return ShellModel.shared.destinations.first { $0.id == id }?.symbol ?? "square.grid.2x2"
        }
    }
}

// MARK: - SwiftUI root

struct ShellRoot: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var curtain = true

    var body: some View {
        ZStack {
            Group {
                if !model.signedIn {
                    WebSlot(placement: .bare).ignoresSafeArea()
                } else if sizeClass == .regular && UIDevice.current.userInterfaceIdiom != .phone {
                    SplitShell(model: model)
                } else {
                    TabsShell(model: model, railMode: sizeClass == .regular)
                }
            }
            if curtain {
                LaunchCurtain()
                    .transition(.asymmetric(insertion: .identity,
                                            removal: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.08))))
                    .zIndex(1)
            }
        }
        .duoTypeCap()
        .onReceive(model.$pageReady) { ready in if ready { lift(after: 0.35) } }
        .onAppear { lift(after: 15) }   // never hold the page hostage
        .tint(Color("ShellAccent"))
        .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, native.english ? Locale(identifier: "en") : Locale(identifier: "ar"))
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
    }

    private func lift(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard curtain else { return }
            if reduceMotion { withAnimation(.easeOut(duration: 0.2)) { curtain = false } }   // Reduce Motion: a plain fade, no scale or spring
            else { withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { curtain = false } }
        }
    }
}

/// Holds the OS launch frame until the page has drawn, then lifts away (no second splash).
struct LaunchCurtain: View {
    // The same flat frame the OS already shows from LaunchScreen.storyboard, so the only
    // splash the person sees is the web one. No re-drawn letter, no second logo.
    var body: some View {
        // The picture is drawn INSIDE a layout-neutral frame. A bare `scaledToFill` image reports
        // its filled size (the splash is square, so a screen-high width), which made the ZStack of
        // ShellRoot wider than the window while the curtain was up: the page was laid out and
        // clipped at that wider width, then jumped into place when the curtain lifted.
        Color.clear
            .overlay { Image("Splash").resizable().scaledToFill() }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private func selectionHaptic() {
    UISelectionFeedbackGenerator().selectionChanged()
}

/// iPhone (and Duo closed): the system tab bar.
struct TabsShell: View {
    @ObservedObject var model: ShellModel
    /// iPhone Duo open: the same rail as closed, drawn by the app (rules v1.1).
    var railMode = false
    @ObservedObject private var native = TebyanNative.shared
    @State private var selection = ""
    @State private var morePath: [String] = []

    var body: some View {
        Group { if railMode { railBody } else { tabView } }
        .onDisappear { if railMode { model.customRail = false } }
        .onChange(of: railMode) { model.customRail = $0 }
        .onAppear {
            model.customRail = railMode
            // Folded while «شاشة القفل» was on screen: it stays on screen.
            if model.lockPageOpen {
                selection = ShellScript.moreID
                morePath = [ShellScript.lockID]
                return
            }
            if selection.isEmpty { selection = model.tabs.first?.id ?? "" }; follow(model.active)
        }
        .onChange(of: morePath) { if !$0.contains(ShellScript.lockID) { model.lockPageOpen = false } }
        .onReceive(model.$active) { follow($0) }
        .onReceive(model.$request) { r in
            guard let r else { return }
            model.lockPageOpen = false
            if model.tabs.contains(where: { $0.id == r.id }) {
                if selection == r.id { model.openDestination(r.id) } else { choose(r.id) }
            } else {
                selection = ShellScript.moreID
                morePath = [r.id]
            }
        }
    }

    private var railTabs: [DuoRailTab] {
        model.tabs.map { DuoRailTab(id: $0.id, symbol: ShellSymbols.symbol(for: $0.id), label: $0.label, badge: $0.badge) }
            + [DuoRailTab(id: ShellScript.moreID, symbol: ShellSymbols.symbol(for: ShellScript.moreID),
                          label: native.english ? "More" : "المزيد", badge: model.moreItems.reduce(0) { $0 + $1.badge })]
    }

    private var railBody: some View {
        DuoRailShell(tabs: railTabs, selection: selection, select: { choose($0) }) {
            // One page on screen: the app has a single web view that moves into the slot being shown.
            if selection == ShellScript.moreID {
                MoreView(model: model, path: $morePath)
                    .modifier(DuoRailPlace(id: ShellScript.moreID, place: .more))
            } else {
                let web = TScreen.screen(for: selection) == nil
                TebyanContent(model: model, id: selection, placement: .tabs, stopsAtBottomBar: false,
                              ignoredEdges: [.top, .bottom])
                    .modifier(DuoRailPlace(id: selection, place: web ? .webTab : .nativeScreen))
                    .id(selection)
            }
        } commands: {
            ShellRailButtons(inRail: true)
        }
    }

    private var tabView: some View {
        TabView(selection: Binding(get: { selection }, set: choose)) {
            ForEach(model.tabs) { item in
                let web = TScreen.screen(for: item.id) == nil
                TebyanContent(model: model, id: item.id, placement: .tabs, stopsAtBottomBar: true,
                          ignoredEdges: TebyanDuoRail.ignoresTopSafeArea(bar: web && model.duoRailBar) ? [.top, .bottom] : [.bottom])
                    .modifier(WebTabRail(on: web))
                    .modifier(DuoRailPlace(id: item.id, place: web ? .webTab : .nativeScreen))
                    .tabItem { Label(item.label, systemImage: ShellSymbols.symbol(for: item.id)) }
                    .tag(item.id)
                    .badge(item.badge)
            }
            MoreView(model: model, path: $morePath)
                .modifier(DuoRailPlace(id: ShellScript.moreID, place: .more))
                .tabItem { Label(native.english ? "More" : "المزيد", systemImage: ShellSymbols.symbol(for: ShellScript.moreID)) }
                .tag(ShellScript.moreID)
                .badge(model.moreItems.reduce(0) { $0 + $1.badge })
        }
    }

    private func choose(_ new: String) {
        if new == selection {
            if new == ShellScript.moreID { morePath = [] }   // re-tap: back to the list
            return
        }
        selection = new
        model.lockPageOpen = false
        selectionHaptic()
        if new == ShellScript.moreID { morePath = [] } else { model.openDestination(new) }
    }

    /// The page moved on its own (a card, a link): the tab follows, without navigating again.
    private func follow(_ active: String?) {
        guard let active, selection != ShellScript.moreID, active != selection,
              model.tabs.contains(where: { $0.id == active }) else { return }
        selection = active
    }
}

/// «المظهر»: تلقائي / نهاري / ليلي. The same three choices as the site's theme control; the page stores the choice.
struct ShellThemePicker: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = TebyanNative.shared
    var body: some View {
        Picker(native.english ? "Appearance" : "المظهر", selection: Binding(get: { model.themePref }, set: { selectionHaptic(); model.setTheme($0) })) {
            Text(native.english ? "Auto" : "تلقائي").tag("auto")
            Text(native.english ? "Light" : "نهاري").tag("light")
            Text(native.english ? "Dark" : "ليلي").tag("dark")
        }
        .pickerStyle(.segmented)
    }
}

/// «المزيد»: the rest of the teacher's destinations, search, and the account.
struct MoreView: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = TebyanNative.shared
    @Binding var path: [String]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                AppQuickAccessTipRow(english: native.english)
                ForEach(model.grouped(model.moreItems), id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.items) { item in
                            NavigationLink(value: item.id) { ShellRow(item: item) }
                        }
                    }
                }
                if model.canSearch {
                    Section {
                        NavigationLink(value: ShellScript.searchID) {
                            ShellRow(item: ShellNavItem(id: ShellScript.searchID, label: "بحث سريع", badge: 0))
                        }
                    }
                }
                Section { ShellThemePicker(model: model) }
                if #available(iOS 16.2, *) {
                    Section {
                        NavigationLink(value: ShellScript.lockID) {
                            ShellRow(item: ShellNavItem(id: ShellScript.lockID, label: native.english ? "Lock Screen" : "شاشة القفل", badge: 0), neutral: true)
                        }
                    }
                }
                Section {
                    Button {
                        model.open("home")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { ShellRailButtons.openGuide() }
                    } label: {
                        ShellRow(item: ShellNavItem(id: ShellScript.guideID, label: native.english ? "Getting started guide" : "دليل البداية", badge: 0), neutral: true)
                    }
                    .foregroundStyle(.primary)
                    NavigationLink(value: ShellScript.accountID) {
                        ShellRow(item: ShellNavItem(id: ShellScript.accountID, label: native.english ? "Account & settings" : "الحساب والإعدادات", badge: 0), neutral: true)
                    }
                } footer: {
                    Text(native.english ? "Theme and account — as in the site's More menu." : "السمة والحساب — كما في قائمة «المزيد» في الموقع.")
                }
            }
            .navigationTitle(native.english ? "More" : "المزيد")
            .navigationDestination(for: String.self) { id in
                if id == ShellScript.lockID, #available(iOS 16.2, *) {
                    TebyanCardsScreen()
                        .modifier(DuoRailPlace(id: "more/" + id, place: .more))
                        // The same top capsule as every page opened from here (Duo closed).
                        .toolbar { ToolbarItemGroup(placement: .primaryAction) { ShellRailButtons() } }
                        .onAppear { model.lockPageOpen = true }
                } else {
                TebyanContent(model: model, id: id, placement: .stack, stopsAtBottomBar: true, embedded: true)
                    .modifier(DuoRailPlace(id: "more/" + id, place: .more))
                    .navigationTitle(model.label(for: id))
                    .navigationBarTitleDisplayMode(.inline)
                    // A page that stays web gets الجدول's search / «؟» / bell group; a native screen brings its own (TMenu).
                    .toolbar {
                        ToolbarItemGroup(placement: .primaryAction) {
                            if native.showsNative(for: id) == nil { ShellRailButtons() }
                        }
                    }
                    .onAppear {
                        selectionHaptic()
                        // A section of «المزيد» opened: the hint has done its work and never returns.
                        AppQuickAccessHint.used()
                        // The account sheet and search open over the page the teacher was on.
                        model.openDestination(id)
                    }
                    // A new screen asked for while another is pushed is a new view, so it opens too.
                    .id(id)
                }
            }
        }
    }
}

struct ShellRow: View {
    let item: ShellNavItem
    var neutral = false
    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: ShellSymbols.symbol(for: item.id), neutral: neutral)
            Text(item.label)
            Spacer(minLength: 8)
            if item.badge > 0 {
                Text(item.badge > 99 ? "99+" : "\(item.badge)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
                    .accessibilityLabel("\(item.badge) جديدة")
            }
        }
    }
}

/// iPad, Mac and Duo open: a sidebar with every destination.
struct SplitShell: View {
    @ObservedObject var model: ShellModel
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var hingeSidebarWidth: CGFloat?
    @State private var width: CGFloat = 0

    /// Too narrow for the sidebar and the page side by side (an iPad in portrait, a narrow
    /// Stage Manager window): the sidebar slides over the page, so it gives the page back once
    /// a destination is chosen. A hinge always keeps both columns. 900: an 11" iPad in portrait
    /// (834) slides the sidebar over; an iPhone Duo opened flat (951) keeps both columns.
    private var overlaysPage: Bool { Self.overlays(width: width, hinge: hingeSidebarWidth) }
    private static func overlays(width: CGFloat, hinge: CGFloat?) -> Bool { width > 0 && width < 900 && hinge == nil }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: Binding(get: { model.lockPageOpen ? ShellScript.lockID : model.active }, set: choose)) {
                ForEach(model.grouped(model.destinations), id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.items) { item in ShellRow(item: item).tag(Optional(item.id)) }
                    }
                }
                Section { ShellThemePicker(model: model) }
                Section {
                    ShellRow(item: ShellNavItem(id: ShellScript.accountID, label: "الحساب والإعدادات", badge: 0), neutral: true)
                        .tag(Optional(ShellScript.accountID))
                    if #available(iOS 16.2, *) {
                        ShellRow(item: ShellNavItem(id: ShellScript.lockID, label: TebyanNative.shared.english ? "Lock Screen" : "شاشة القفل", badge: 0), neutral: true)
                            .tag(Optional(ShellScript.lockID))
                    }
                }
            }
            .navigationTitle(ShellBrand.name)
            .toolbar {
                if model.canSearch {
                    ToolbarItem(placement: .primaryAction) {
                        Button { model.openSearch() } label: { Image(systemName: "magnifyingglass") }
                            .accessibilityLabel("بحث سريع")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        // A native screen hands its place to the page underneath, where the guide is drawn.
                        if TebyanNative.shared.showsNative(for: model.active) != nil, let id = model.active { TebyanNative.shared.forceWeb(id) }
                        ShellRailButtons.openGuide()
                    } label: { Image(systemName: "questionmark.circle") }
                        .accessibilityLabel("دليل البداية")
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: hingeSidebarWidth ?? 280, max: max(340, hingeSidebarWidth ?? 0))
        } detail: {
            // Top and bottom, plus a thin screen-edge side: the sidebar reports itself as a wide side
            // safe area, so the page still stops at it rather than run underneath (SplitDetailEdges).
            Group {
                if model.lockPageOpen, #available(iOS 16.2, *) {
                    NavigationStack { TebyanCardsScreen() }
                } else {
                    GeometryReader { g in
                        TebyanContent(model: model, id: model.active ?? "", placement: .split, ignoredEdges: SplitDetailEdges.ignored(g.safeAreaInsets))
                    }
                }
            }
            // A web page has no title bar of its own: while the sidebar is away it gets one, with the button inside it.
            // Native screens keep the system's own bar and sidebar button.
            .duoMenuBar(shown: visibility == .detailOnly && !model.lockPageOpen && TebyanNative.shared.showsNative(for: model.active) == nil,
                        title: model.label(for: model.active ?? ""),
                        open: { selectionHaptic(); withAnimation(.easeInOut(duration: 0.25)) { visibility = .all } }) {
                if model.canSearch {
                    Button { model.openSearch() } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("بحث سريع")
                }
                Button { ShellRailButtons.openGuide() } label: { Image(systemName: "questionmark.circle") }
                    .accessibilityLabel("دليل البداية")
                Button { model.openDestination(ShellScript.accountID) } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityLabel("الحساب والإعدادات")
            }
        }
        .navigationSplitViewStyle(.balanced)
        .background(HingeReader(sidebarWidth: $hingeSidebarWidth))
        .background(GeometryReader { g in
            Color.clear
                .onAppear {
                    width = g.size.width
                    if overlaysPage { visibility = .detailOnly }
                    // A split view ignores a visibility set before its first layout: say it again once laid out.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if overlaysPage { visibility = .detailOnly }
                    }
                }
                .onChange(of: g.size.width) { w in
                    width = w
                    visibility = Self.overlays(width: w, hinge: hingeSidebarWidth) ? .detailOnly : .all
                }
                .onChange(of: hingeSidebarWidth) { h in
                    visibility = Self.overlays(width: g.size.width, hinge: h) ? .detailOnly : .all
                }
        })
        .onReceive(model.$request) { r in
            guard let r else { return }
            model.lockPageOpen = false
            choose(r.id)
        }
        .onChange(of: model.active) { _ in model.lockPageOpen = false }
        // The sidebar on screen owns search, «كل الخدمات» and the theme: the page and native toolbars drop theirs.
        .onAppear { model.splitSidebar = visibility != .detailOnly }
        .onChange(of: visibility) { v in model.splitSidebar = v != .detailOnly }
        .onDisappear { model.splitSidebar = false }
    }

    private func choose(_ id: String?) {
        guard let id else { return }
        if id == ShellScript.lockID {
            selectionHaptic()
            model.lockPageOpen = true
            if overlaysPage { withAnimation(.easeInOut(duration: 0.25)) { visibility = .detailOnly } }
            return
        }
        let wasLockPage = model.lockPageOpen
        model.lockPageOpen = false
        if !wasLockPage && id != ShellScript.accountID && id == model.active { return }
        selectionHaptic()
        model.openDestination(id)
        if overlaysPage { withAnimation(.easeInOut(duration: 0.25)) { visibility = .detailOnly } }
    }
}

/// The split view's detail column carries a side safe area on both sides: the sidebar's side is a wide inset (240 pt
/// or more), the other side is the screen's own edge. A half-open iPhone Duo reports about 20 pt there, and a page
/// that stopped at it left a pure-black strip down that edge. The page runs to a thin screen-edge inset instead (the
/// web view keeps its text inside the safe area itself); the sidebar's side still stops the page, and so does the
/// open Duo's clock column (about 84 pt), which stays the page's own reserve.
enum SplitDetailEdges {
    static let screenEdgeMax: CGFloat = 32
    static func ignored(_ insets: EdgeInsets) -> Edge.Set {
        var edges: Edge.Set = .vertical
        if insets.leading > 0 && insets.leading <= screenEdgeMax { edges.insert(.leading) }
        if insets.trailing > 0 && insets.trailing <= screenEdgeMax { edges.insert(.trailing) }
        return edges
    }
}

/// iPhone Duo open: when the screen reports a vertical division (the hinge), the
/// sidebar ends exactly at it, so the hinge falls between the two columns and
/// never across a control. Verified against the iOS 27.2 SDK: UIView.reservedRegions(kind: .division).
struct HingeReader: UIViewRepresentable {
    @Binding var sidebarWidth: CGFloat?

    func makeUIView(context: Context) -> Probe { Probe { sidebarWidth = $0 } }
    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        let report: (CGFloat?) -> Void
        private var lastValue: CGFloat?? = .none
        init(report: @escaping (CGFloat?) -> Void) {
            self.report = report
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            var width: CGFloat?
            if #available(iOS 27.1, *) {
                let bounds: CGRect = self.bounds
                var best: CGRect?
                for region in reservedRegions(kind: .division) where region.isActive {
                    let r: CGRect = region.frame.intersection(bounds)
                    guard r.height > r.width, r.width > 0 else { continue }
                    if best == nil || r.height > best!.height { best = r }
                }
                if let d = best {
                    // RTL: the sidebar sits on the right of the hinge.
                    let rtl: Bool = effectiveUserInterfaceLayoutDirection == .rightToLeft
                    let w: CGFloat = rtl ? bounds.maxX - d.maxX : d.minX
                    if w >= 200 { width = w }
                }
            }
            if case .some(let previous) = lastValue, previous == width { return }
            lastValue = .some(width)
            DispatchQueue.main.async { [report] in report(width) }
        }
    }
}


/// One quiet tile per destination: the brand colour for every screen, neutral grey for the account row.
struct IconTile: View {
    let symbol: String
    var neutral = false
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 29
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(
                RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
                    .fill((neutral ? Color.gray : ShellBrand.primary).gradient)
            )
            .accessibilityHidden(true)
    }
}

/// Root view controller for the scene.
final class ShellHostingController: UIHostingController<ShellRoot> {
    private var english: Any?
    init() {
        super.init(rootView: ShellRoot(model: ShellModel.shared))
        // The page handles the keyboard itself, as it did before the shell.
        if #available(iOS 16.4, *) { safeAreaRegions = .container }
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.semanticContentAttribute = .forceRightToLeft
        // English pages (and only those) lay the native chrome out left to right.
        english = TebyanNative.shared.$locale.sink { [weak self] _ in
            self?.view.semanticContentAttribute = TebyanNative.shared.english ? .forceLeftToRight : .forceRightToLeft
        }
        view.backgroundColor = UIColor(named: "ShellBackground") ?? .systemBackground
    }
}

// MARK: - Menu bar (Mac) and keyboard shortcuts (iPad, Mac)

/// «انتقال» in the Mac menu bar, also listed when ⌘ is held on an iPad keyboard: ⌘1…⌘7 for the
/// teacher's destinations, ⌘K for quick search. Rebuilt whenever the destinations change.
@MainActor
enum ShellMenu {
    static let identifier = UIMenu.Identifier(ShellBrand.menuID)

    static func build(_ builder: UIMenuBuilder) {
        let model = ShellModel.shared
        guard builder.system == .main, model.signedIn else { return }
        let items: [UIMenuElement] = model.destinations.prefix(9).enumerated().map { i, item in
            UIKeyCommand(title: item.label, image: UIImage(systemName: ShellSymbols.symbol(for: item.id)),
                         action: #selector(AppDelegate.shellOpen(_:)), input: "\(i + 1)",
                         modifierFlags: .command, propertyList: item.id)
        }
        var tools: [UIMenuElement] = []
        if model.canSearch {
            tools.append(UIKeyCommand(title: "بحث سريع", image: UIImage(systemName: "magnifyingglass"),
                                      action: #selector(AppDelegate.shellOpen(_:)), input: "k",
                                      modifierFlags: .command, propertyList: ShellScript.searchID))
        }
        tools.append(UICommand(title: "الحساب والإعدادات", image: UIImage(systemName: "person.crop.circle"),
                               action: #selector(AppDelegate.shellOpen(_:)), propertyList: ShellScript.accountID))
        let menu = UIMenu(title: "انتقال", identifier: identifier, children: [
            UIMenu(options: .displayInline, children: items),
            UIMenu(options: .displayInline, children: tools)
        ])
        builder.remove(menu: identifier)
        builder.insertSibling(menu, afterMenu: .view)
    }
}

#if DEBUG
/// Debug-only hooks for simulator review; not compiled into release builds.
@MainActor
enum ShellDebug {
    static func readyHook(signedIn: Bool) {
        _ = signedIn
    }
}
#endif

// MARK: - First-use hint for «المزيد» (TipKit)
//
// An inline row at the top of the «المزيد» list, never over a tab's own page: the home tab stays a clean search page.
// Nothing is presented, so it can never hold up a `.sheet`. Shown once (MaxDisplayCount), and gone for good once
// closed or once a section of «المزيد» is opened.

@available(iOS 17.0, *)
private struct AppQuickAccessTip: Tip {
    let english: Bool
    var id: String { "AppQuickAccessTip" }
    var title: Text { Text(english ? "More sections" : "أقسام إضافية") }
    var message: Text? { Text(english ? "All services, appearance and your account are here in More." : "كل الخدمات والمظهر والحساب تجدها هنا في «المزيد».") }
    var image: Image? { Image(systemName: "ellipsis.circle") }
    var options: [TipOption] { Tips.MaxDisplayCount(1) }
}

@MainActor
enum AppQuickAccessHint {
    /// The person did what the hint points at.
    static func used() {
        if #available(iOS 17.0, *) { AppQuickAccessTip(english: false).invalidate(reason: .actionPerformed) }
    }
}

/// The hint as the first row of the «المزيد» list (nothing at all on iOS 16, or once the tip is spent).
private struct AppQuickAccessTipRow: View {
    let english: Bool
    var body: some View {
        if #available(iOS 17.0, *) {
            TipView(AppQuickAccessTip(english: english))
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
        }
    }
}

// MARK: - The rail's top capsule on web tabs (iPhone Duo closed)

/// A native screen brings its own toolbar, and on iPhone Duo closed the system lifts that toolbar into the
/// glass capsule at the top of the side tab bar. A tab that shows the web page has no toolbar, so its rail
/// lost the capsule. This gives a web tab a bare navigation stack whose only items are the rail buttons,
/// and only on Duo closed (UIKit's occlusion report): everywhere else the page keeps its own header, no second bar.
/// Tells the shell where the single web view is shown, so the page is marked (data-duo-rail) only in a web tab.
struct DuoRailPlace: ViewModifier {
    let id: String
    let place: TebyanDuoRail.Place
    func body(content: Content) -> some View {
        content
            .onAppear { ShellModel.shared.enterRailPlace(id, place) }
            .onDisappear { ShellModel.shared.leaveRailPlace(id) }
    }
}

struct WebTabRail: ViewModifier {
    let on: Bool
    /// UIKit's Duo signal, never the window's shape (see TebyanDuoRail).
    @ObservedObject private var shell = ShellModel.shared

    /// Duo closed (positive evidence: UIKit's occlusion report) and at least one button to draw.
    private var bar: Bool { shell.duoRailBar }

    func body(content: Content) -> some View {
        if on {
            // With the bar shown the page starts below it (TabsShell: TebyanDuoRail.ignoresTopSafeArea) and drops its own
            // top inset (data-duo-rail), so nothing sits under the bar and there is no double gap. Without the bar
            // the page runs under the top edge exactly as before. On Duo closed the system lifts the items into the
            // rail capsule.
            NavigationStack {
                content
                    .toolbar {
                        if bar { ToolbarItemGroup(placement: .primaryAction) { ShellRailButtons() } }
                    }
                    .toolbar(bar ? .visible : .hidden, for: .navigationBar)
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
        } else {
            content
        }
    }
}

// MARK: - The side bar's top capsule (iPhone Duo closed), as in الجدول

/// Search, «؟» (the getting-started guide) and notifications, after a screen's «المزيد» menu, in one group:
/// the order and the single glass capsule of الجدول's toolbar. On iPhone Duo closed the system sets the tab bar
/// down the trailing side and stacks this group in its own capsule at the top, above the tabs. A button shows
/// only when the page offers it, and the bell never repeats a tab that is already in the tab bar.
struct ShellRailButtons: View {
    /// Off where the screen already has its own bell (مجال).
    var bell = true
    /// Drawn by the Duo-open rail itself. Everywhere else a custom rail owns these commands, so they show once.
    var inRail = false
    /// «؟»: «دليل البداية», the site's own guide (OnboardingTour). A native screen first hands its place to the web
    /// page underneath, where the guide is drawn; a web page opens it in place.
    var guide: () -> Void = { ShellRailButtons.openGuide() }
    @ObservedObject private var shell = ShellModel.shared
    @ObservedObject private var native = TebyanNative.shared

    static func openGuide() {
        ShellModel.shared.runPage("window.dispatchEvent(new Event('tebyan_open_onboarding'))")
    }

    private var alerts: ShellNavItem? {
        let keys = ["notification", "alert", "inbox", "bell", "إشعار", "تنبيه"]
        return shell.destinations.first { item in
            !shell.tabs.contains(where: { $0.id == item.id })
                && keys.contains { item.id.lowercased().contains($0) || item.label.contains($0) }
        }
    }

    /// Whether this rail draws any button at all (TebyanDuoRail.showsBar keeps an empty bar off the page).
    static func drawsAny(bell: Bool = true) -> Bool {
        let shell = ShellModel.shared
        return TebyanDuoRail.showsBar(closed: true, search: shell.canSearch, guide: ShellModel.shared.signedIn,
                                alerts: bell && ShellRailButtons(bell: bell).alerts != nil)
    }

    var body: some View {
        if inRail || !shell.customRail { buttons }
    }

    @ViewBuilder private var buttons: some View {
        // The split shell's sidebar already shows search in its own toolbar: never a second magnifier beside it.
        if shell.canSearch && !shell.splitSidebar {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                shell.openSearch()
            } label: { Image(systemName: "magnifyingglass") }
            .accessibilityLabel(native.english ? "Search" : "بحث")
        }
        if shell.signedIn && !shell.splitSidebar {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                guide()
            } label: { Image(systemName: "questionmark.circle") }
            .accessibilityLabel(native.english ? "Getting started guide" : "دليل البداية")
        }
        if bell, let alerts {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                shell.open(alerts.id)
            } label: { Image(systemName: alerts.badge > 0 ? "bell.badge" : "bell") }
            .accessibilityLabel(alerts.badge > 0 ? "\(alerts.label)، \(alerts.badge) جديدة" : alerts.label)
        }
    }
}
