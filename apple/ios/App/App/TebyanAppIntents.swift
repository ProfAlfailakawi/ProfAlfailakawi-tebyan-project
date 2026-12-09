import AppIntents
import Foundation

// MARK: - Shortcuts, Siri and Spotlight actions for تبيان
//
// Every action here only opens the app on the right screen. None of them speaks (no dialog), none sends anything:
// a question for the AI is only written into the field of «اسأل», and the person presses «تشغيل» there, after the AI
// consent as always. `perform()` is not on the main actor: each one hops to it explicitly. The iPhone and iPad app only
// (the Mac app has its own ask field and menu bar).

// MARK: Sections

enum TebyanSectionChoice: String, AppEnum {
    case qawlfasl, mylibrary, ask, discover

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "قسم في تبيان"
    static var caseDisplayRepresentations: [TebyanSectionChoice: DisplayRepresentation] = [
        .qawlfasl: DisplayRepresentation(title: "قول فصل", subtitle: "Qawl Fasl", image: .init(systemName: TShortcutSection.qawlfasl.symbol)),
        .mylibrary: DisplayRepresentation(title: "مكتبتي", subtitle: "My Library", image: .init(systemName: TShortcutSection.mylibrary.symbol)),
        .ask: DisplayRepresentation(title: "اسأل تبيان", subtitle: "Ask Tebyan", image: .init(systemName: TShortcutSection.ask.symbol)),
        .discover: DisplayRepresentation(title: "الخدمات", subtitle: "Services", image: .init(systemName: TShortcutSection.discover.symbol)),
    ]

    var destination: String { (TShortcutSection(rawValue: rawValue) ?? .qawlfasl).destination }
}

struct OpenTebyanSectionIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح قسماً في تبيان"
    static var description = IntentDescription("يفتح تبيان على القسم الذي تختاره: قول فصل، مكتبتي، اسأل تبيان، أو الخدمات.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves earlier versions).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "القسم", default: .qawlfasl)
    var section: TebyanSectionChoice

    init() {}
    init(section: TebyanSectionChoice) { self.section = section }

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$section)") }

    func perform() async throws -> some IntentResult {
        let choice = section
        await MainActor.run {
            if choice == .ask { TebyanNative.shared.openAskFocused() }
            else { ShellModel.shared.open(choice.destination) }
        }
        return .result()
    }
}

// MARK: Answers of Qawl Fasl (the public library, and the ones saved in «مكتبتي»)

struct TebyanAnswerEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "جواب من قول فصل"
    static var defaultQuery = TebyanAnswerQuery()

    /// The library's own record id: the same on every launch and every device.
    let id: String
    let question: String
    let summary: String
    let category: String
    let saved: Bool

    init(_ c: TAnswerCard) {
        id = c.id; question = c.question; summary = c.summary; category = c.category; saved = c.saved
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(question)",
                              subtitle: "\(saved ? "مكتبتي · " + category : category)",
                              image: .init(systemName: saved ? "bookmark.fill" : "checkmark.seal"))
    }
}

/// Read from what the screens already keep on this device (the encrypted cache of the last reading), never fetched here.
struct TebyanAnswerQuery: EntityStringQuery {
    @MainActor
    private static func cards() -> [TAnswerCard] {
        let native = TebyanNative.shared
        let library = QawlData.shared.questions.isEmpty
            ? (native.store.load(QawlLibraryPayload.self, key: "qawl-library")?.value.questions ?? [])
            : QawlData.shared.questions
        let items = LibraryData.shared.items.isEmpty
            ? (native.store.load(LibraryPayload.self, key: "library")?.value.list ?? [])
            : LibraryData.shared.items
        return TSystemIndex.catalog(library: library, items: items)
    }

    func entities(for identifiers: [TebyanAnswerEntity.ID]) async throws -> [TebyanAnswerEntity] {
        let all = await MainActor.run { Self.cards() }
        let wanted = Set(identifiers)
        return all.filter { wanted.contains($0.id) }.map(TebyanAnswerEntity.init)
    }

    func entities(matching string: String) async throws -> [TebyanAnswerEntity] {
        let all = await MainActor.run { Self.cards() }
        return TSystemIndex.matching(all, term: string).prefix(50).map(TebyanAnswerEntity.init)
    }

    /// The saved answers first, then the library: what Siri learns by name and what the Shortcuts picker lists.
    func suggestedEntities() async throws -> [TebyanAnswerEntity] {
        let all = await MainActor.run { Self.cards() }
        return all.prefix(100).map(TebyanAnswerEntity.init)
    }
}

struct OpenTebyanAnswerIntent: AppIntent {
    static var title: LocalizedStringResource = "افتح جواباً من قول فصل"
    static var description = IntentDescription("يفتح جواباً من مكتبة قول فصل أو من مكتبتي على شاشته في تبيان.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves earlier versions).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "الجواب")
    var answer: TebyanAnswerEntity

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$answer)") }

    func perform() async throws -> some IntentResult {
        let id = answer.id
        await MainActor.run { _ = TebyanCompanion.shared.openAnswer(id) }
        return .result()
    }
}

// MARK: Search Qawl Fasl

struct SearchQawlFaslIntent: AppIntent {
    static var title: LocalizedStringResource = "ابحث في قول فصل"
    static var description = IntentDescription("يفتح قول فصل وعبارة البحث مكتوبة في حقله، فتظهر الأجوبة المطابقة من المكتبة.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves earlier versions).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    /// Optional on purpose: nothing is asked aloud; without a term the search page simply opens.
    @Parameter(title: "عبارة البحث")
    var term: String?

    static var parameterSummary: some ParameterSummary { Summary("ابحث في قول فصل عن \(\.$term)") }

    func perform() async throws -> some IntentResult {
        let t = term ?? ""
        await MainActor.run { TebyanNative.shared.prefillSearch(t) }
        return .result()
    }
}

// MARK: Prepare a question for «اسأل» (never sent from here)

enum TebyanPersonaChoice: String, AppEnum {
    case parent, expert, child, student, senior, government

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "يجيبك بصفة"
    static var caseDisplayRepresentations: [TebyanPersonaChoice: DisplayRepresentation] = [
        .parent: DisplayRepresentation(title: "الوالد/الوالدة", subtitle: "Parent/Guardian"),
        .expert: DisplayRepresentation(title: "مستشار/ة", subtitle: "Counselor"),
        .child: DisplayRepresentation(title: "طفل/ة", subtitle: "Child"),
        .student: DisplayRepresentation(title: "طالب/ة", subtitle: "Student"),
        .senior: DisplayRepresentation(title: "كبير/ة سن", subtitle: "Senior"),
        .government: DisplayRepresentation(title: "قائد/ة", subtitle: "Leader"),
    ]
}

struct PrepareTebyanQuestionIntent: AppIntent {
    static var title: LocalizedStringResource = "جهّز سؤالاً لتبيان"
    static var description = IntentDescription("يفتح «اسأل تبيان» والسؤال مكتوب في الحقل. لا يُرسَل شيء حتى تضغط «تشغيل» بنفسك وتوافق على استخدام الذكاء الاصطناعي.")
    static var openAppWhenRun = true
    /// iOS 26+: the declaration the system reads (`openAppWhenRun` above serves earlier versions).
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "السؤال", inputOptions: String.IntentInputOptions(multiline: true))
    var question: String?

    @Parameter(title: "يجيبك بصفة")
    var persona: TebyanPersonaChoice?

    static var parameterSummary: some ParameterSummary { Summary("جهّز \(\.$question) لتبيان") { \.$persona } }

    func perform() async throws -> some IntentResult {
        let text = question ?? "", p = persona?.rawValue
        await MainActor.run { TebyanNative.shared.prefillAsk(text, persona: p) }
        return .result()
    }
}

// MARK: App Shortcuts (Arabic phrases: ar.lproj/AppShortcuts.strings)

struct TebyanShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .navy }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PrepareTebyanQuestionIntent(),
                    phrases: ["Ask \(.applicationName)", "Prepare a question in \(.applicationName)"],
                    shortTitle: "اسأل تبيان", systemImageName: "questionmark.bubble")
        AppShortcut(intent: SearchQawlFaslIntent(),
                    phrases: ["Search \(.applicationName)", "Search Qawl Fasl in \(.applicationName)"],
                    shortTitle: "ابحث في قول فصل", systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenTebyanAnswerIntent(),
                    phrases: ["Open \(\.$answer) in \(.applicationName)", "Show \(\.$answer) in \(.applicationName)"],
                    shortTitle: "افتح جواباً", systemImageName: "checkmark.seal")
        AppShortcut(intent: OpenTebyanSectionIntent(section: .mylibrary),
                    phrases: ["Open my library in \(.applicationName)", "Show my saved answers in \(.applicationName)"],
                    shortTitle: "مكتبتي", systemImageName: "books.vertical")
        AppShortcut(intent: OpenTebyanSectionIntent(),
                    phrases: ["Open \(\.$section) in \(.applicationName)"],
                    shortTitle: "افتح قسماً", systemImageName: "square.grid.2x2")
    }
}
