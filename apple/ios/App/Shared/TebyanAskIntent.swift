import AppIntents

// MARK: - «اسأل تبيان» from Control Center
//
// A Control Center button can only run an App Intent. `OpenURLIntent` with the app's own `tebyan://` scheme does not
// bring the app forward, so the control uses this intent instead: `openAppWhenRun` makes the system open تبيان, and
// `perform()` then runs inside the app's process, where it opens «اسأل» with the caret in the question field.
// Compiled into both targets: the widget extension needs the type to describe the control; the app runs it.
// Nothing is sent anywhere: the person still writes the question and presses «تشغيل».

@available(iOS 18.0, macOS 15.0, *)
struct OpenAskTebyanIntent: AppIntent {
    static var title: LocalizedStringResource = "اسأل تبيان"
    static var description = IntentDescription("يفتح شاشة السؤال في تبيان وحقل الكتابة جاهز.")
    static var openAppWhenRun = true
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION
        await MainActor.run { TebyanNative.shared.openAskFocused() }
        #endif
        return .result()
    }
}
