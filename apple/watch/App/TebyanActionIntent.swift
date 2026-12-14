import AppIntents

// MARK: - The Action button (Apple Watch Ultra), phase 10
//
// One shortcut the person can give to the Action button (the watch's Settings, Action Button). It only opens the watch app on
// its first page, where the item that matters now is first. It changes nothing, sends nothing to the iPhone, and says nothing aloud.

struct OpenTebyanNowIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح تبيان · Open Tebyan"
    static let description = IntentDescription("يفتح تطبيق الساعة على صفحته الأولى. · Opens the watch app on its first page.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult { .result() }
}

struct TebyanWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenTebyanNowIntent(), phrases: ["افتح تبيان في \(.applicationName)", "Open Tebyan in \(.applicationName)"],
                    shortTitle: "تبيان", systemImageName: "book")
    }
}
