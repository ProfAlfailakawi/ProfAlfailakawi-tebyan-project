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
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves iOS 18–25).
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION
        await MainActor.run { TebyanNative.shared.openAskFocused() }
        #endif
        return .result()
    }
}

/// «اشرح لي» from Control Center: «اسأل» opens with «اشرح لي ببساطة:» written in the field. The person finishes the
/// question and presses «تشغيل» (the AI consent is asked first, as always). Nothing is sent from the control.
@available(iOS 18.0, macOS 15.0, *)
struct OpenExplainTebyanIntent: AppIntent {
    static var title: LocalizedStringResource = "اشرح لي في تبيان"
    static var description = IntentDescription("يفتح «اسأل تبيان» وفي الحقل «اشرح لي ببساطة:» لتكمل سؤالك بنفسك.")
    static var openAppWhenRun = true
    static var isDiscoverable = false
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION
        await MainActor.run { TebyanNative.shared.openExplain() }
        #endif
        return .result()
    }
}

// MARK: - Live Activity buttons: «إيقاف مؤقت / تشغيل», «تقديم 15 ثانية», «إخفاء»

#if os(iOS)
/// The buttons of the read-aloud card. Each is the person's own tap on a clip they started; none starts a clip. The app runs
/// them (a Live Activity intent runs in the app's process); the extension compiles an empty body. When the clip's player is
/// gone (the app was killed) a button can obey nothing, so it ends the card. Play/pause also adopts `AudioPlaybackIntent`
/// (iOS 17), which tells the system the intent plays audio; skip and hide never start sound, so they do not.
@available(iOS 17.0, *)
struct ToggleTebyanLiveActivityIntent: AudioPlaybackIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "إيقاف الاستماع مؤقتاً أو متابعته"
    static var description = IntentDescription("يوقف قراءة الجواب مؤقتاً أو يتابعها، من شاشة القفل والجزيرة التفاعلية.")
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION && canImport(ActivityKit)
        await MainActor.run { TebyanLive.shared.togglePause() }
        #endif
        return .result()
    }
}

@available(iOS 17.0, *)
struct SkipTebyanLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "تقديم القراءة 15 ثانية"
    static var description = IntentDescription("يقدّم قراءة الجواب خمس عشرة ثانية.")
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION && canImport(ActivityKit)
        await MainActor.run { TebyanLive.shared.skip() }
        #endif
        return .result()
    }
}

/// Ends the read-aloud Live Activity on this device. The clip itself is not touched (the person stops it in the app);
/// the next clip they play shows a new card.
@available(iOS 17.0, *)
struct HideTebyanLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "إخفاء بطاقة الاستماع"
    static var description = IntentDescription("يخفي بطاقة «يُقرأ الجواب» من شاشة القفل والجزيرة التفاعلية.")
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !TEBYAN_WIDGETS_EXTENSION && canImport(ActivityKit)
        await MainActor.run { TebyanLive.shared.hide() }
        #endif
        return .result()
    }
}
#endif
