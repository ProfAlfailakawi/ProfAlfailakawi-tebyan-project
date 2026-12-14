import AppKit
import CoreSpotlight
import SwiftUI

// MARK: - تبيان for the Mac
//
// A native window around تبيان: a sidebar with the site's own sections, an ask field in the toolbar, menu-bar commands
// with shortcuts, and the same native SwiftUI screens the iPhone and iPad app shows (Qawl Fasl, Ask, the library, all
// services) compiled from the very same files under apple/ios/App/App. Everything else is the site's own page, in the
// same window. See MacShell.swift (model and page script), MacWebHost.swift (the web view) and MacWorkspace.swift (UI).

@main
struct TebyanMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var delegate
    private let model = ShellModel.shared
    @State private var showsMenuBar = UserDefaults.standard.object(forKey: TebyanMacApp.menuBarKey) as? Bool ?? true
    static let menuBarKey = "tebyan.mac.menuBarToday"

    init() {
        // The page starts loading at once; the window opens on the curtain meanwhile.
        ShellModel.shared.start()
    }

    var body: some Scene {
        // One window: one page, one session. macOS restores its size and place; the shell restores the section.
        Window(ShellBrand.name, id: "main") {
            MacWorkspace(model: model, host: model.bridge)
                .frame(minWidth: 940, minHeight: 600)
                .onOpenURL { _ = TebyanCompanion.shared.handle(url: $0) }
                .onContinueUserActivity(KitContinuity.activityType(bundleID: Bundle.main.bundleIdentifier ?? "app")) { activity in
                    _ = ShellContinuity.shared.continueActivity(activity)
                }
                // A question being written in «اسأل» on the iPhone or iPad: written into the same field here, never sent.
                .onContinueUserActivity(TAskContinuity.activityType(bundleID: Bundle.main.bundleIdentifier ?? "app")) { activity in
                    _ = ShellContinuity.shared.continueActivity(activity)
                }
                // A Qawl Fasl answer found in Spotlight opens that answer.
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    if let id = KitSpotlight.routeID(from: activity) { _ = TebyanCompanion.shared.route(spotlightID: id) }
                }
        }
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands { MacCommands(model: model, host: model.bridge) }

        // «تبيان اليوم»: the day's public question, «اسأل» and «اشرح لي», while the app is open.
        MenuBarExtra(isInserted: $showsMenuBar) {
            MacMenuBarStatus()
        } label: {
            Image(systemName: "text.book.closed").accessibilityLabel("تبيان اليوم")
        }
        .menuBarExtraStyle(.window)
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        ShellModel.shared.applyAppearance()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

// MARK: - Menu bar

struct MacCommands: Commands {
    @ObservedObject var model: ShellModel
    @ObservedObject var host: MacWebHost
    @ObservedObject private var native = TebyanNative.shared

    private func say(_ ar: String, _ en: String) -> String { native.english ? en : ar }
    private var items: [ShellNavItem] { model.signedIn ? model.destinations : ShellModel.fallback(english: native.english) }
    private var onNative: Bool { native.showsNative(for: model.active) != nil }

    var body: some Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .appSettings) {
            Button(say("الحساب والإعدادات…", "Account & Settings…")) { model.whenSignedIn { model.openDestination(ShellScript.accountID) } }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .printItem) {
            Button(say("طباعة…", "Print…")) { host.printPage() }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(onNative || host.phase != .shown)
        }
        CommandGroup(after: .toolbar) {
            Picker(say("المظهر", "Appearance"), selection: Binding(get: { model.themePref }, set: { model.setTheme($0) })) {
                Text(say("تلقائي", "Auto")).tag("auto")
                Text(say("نهاري", "Light")).tag("light")
                Text(say("ليلي", "Dark")).tag("dark")
            }
            Divider()
            Button(say("تكبير", "Zoom In")) { host.setZoom(host.zoom + 0.1) }.keyboardShortcut("+", modifiers: .command)
            Button(say("تصغير", "Zoom Out")) { host.setZoom(host.zoom - 0.1) }.keyboardShortcut("-", modifiers: .command)
            Button(say("الحجم الفعلي", "Actual Size")) { host.setZoom(1) }.keyboardShortcut("0", modifiers: .command)
            Divider()
        }
        CommandMenu(say("انتقال", "Go")) {
            ForEach(Array(items.prefix(9).enumerated()), id: \.element.id) { i, item in
                Button(item.label) { model.open(item.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            Divider()
            Button(say("اسأل تبيان…", "Ask Tebyan…")) { model.focusAsk += 1 }.keyboardShortcut("l", modifiers: .command)
            Button(say("بحث في قول فصل…", "Search Qawl Fasl…")) { model.focusAsk += 1 }.keyboardShortcut("f", modifiers: .command)
            if model.canSearch {
                Button(say("بحث سريع في الصفحة", "Quick Search on the Page")) { model.openSearch() }.keyboardShortcut("k", modifiers: .command)
            }
            Divider()
            Button(say("السابق", "Back")) { host.back() }.keyboardShortcut("[", modifiers: .command).disabled(!host.canGoBack || onNative)
            Button(say("التالي", "Forward")) { host.forward() }.keyboardShortcut("]", modifiers: .command).disabled(!host.canGoForward || onNative)
            Button(say("إعادة تحميل الصفحة", "Reload Page")) { host.reload() }.keyboardShortcut("r", modifiers: .command)
            Divider()
            Button(say("نسخ رابط الصفحة", "Copy Page Link")) {
                guard let url = host.currentPublicURL else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(host.currentPublicURL == nil)
            Button(say("فتح الصفحة في المتصفح", "Open Page in Browser")) { host.openInBrowser() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Button(say("موقع تبيان", "Tebyan Website")) { NSWorkspace.shared.open(KitConfig.current.baseURL) }
            Button(say("سياسة الخصوصية", "Privacy Policy")) {
                NSWorkspace.shared.open(KitConfig.current.baseURL.appendingPathComponent("privacy-policy.html"))
            }
            Button(say("شروط الاستخدام", "Terms of Use")) {
                NSWorkspace.shared.open(KitConfig.current.baseURL.appendingPathComponent("terms.html"))
            }
        }
    }
}
