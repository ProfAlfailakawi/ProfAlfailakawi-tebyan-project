import Foundation

// MARK: - What the system surfaces may carry (Spotlight, Shortcuts / Siri, Handoff of «اسأل»)
//
// Foundation only, so the tests run the very rules that ship. Nothing here talks to the network or to the AI.

/// One Qawl Fasl answer as Spotlight and Shortcuts see it: the public question, its short summary and category.
struct TAnswerCard: Equatable {
    var id: String
    var question: String
    var summary: String
    var category: String
    var keywords: [String]
    /// In the person's own «مكتبتي» on this device.
    var saved: Bool
}

enum TSystemIndex {
    static let maxPublic = 60
    static let maxSaved = 200

    /// A sensitive (high-risk) answer stays inside the app: never on a system surface. An answer without a summary or a
    /// safe id cannot be shown or opened from outside.
    static func eligible(_ q: QawlQuestion) -> Bool {
        !q.isHighRisk && !q.question.isEmpty && !q.quickSummary.isEmpty && TebyanLink.validID(q.id)
    }

    static func card(_ q: QawlQuestion, saved: Bool) -> TAnswerCard {
        let words = q.keywords + [q.category, q.mainCategory, "قول فصل", "تبيان"] + (saved ? ["مكتبتي", "محفوظ"] : [])
        var seen = Set<String>()
        return TAnswerCard(id: q.id, question: String(q.question.prefix(200)), summary: String(q.quickSummary.prefix(160)),
                           category: String(q.category.prefix(60)),
                           keywords: words.filter { !$0.isEmpty && seen.insert($0).inserted }, saved: saved)
    }

    /// The Qawl Fasl answers the person saved in «مكتبتي», in the library's order, each once. A saved card without its
    /// whole text is completed from the public library. The person's own AI answers («اسأل») are never indexed: a private
    /// question is not a Spotlight entry.
    static func saved(_ items: [LibraryItem], library: [QawlQuestion]) -> [TAnswerCard] {
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var out: [TAnswerCard] = []
        for item in items where item.cardType == "qawlfasl" {
            guard let q = item.question ?? byID[item.storedId], eligible(q), seen.insert(q.id).inserted else { continue }
            out.append(card(q, saved: true))
            if out.count == maxSaved { break }
        }
        return out
    }

    /// The public answers, minus those already listed as saved (one entry per answer in Spotlight).
    static func publicAnswers(_ questions: [QawlQuestion], excluding saved: Set<String>) -> [TAnswerCard] {
        questions.filter { eligible($0) && !saved.contains($0.id) }
            .sorted { $0.id < $1.id }
            .prefix(maxPublic)
            .map { card($0, saved: false) }
    }

    /// Everything Shortcuts may offer: the saved answers first, then the whole public library, each once.
    static func catalog(library: [QawlQuestion], items: [LibraryItem]) -> [TAnswerCard] {
        let mine = saved(items, library: library)
        let ids = Set(mine.map(\.id))
        let rest = library.filter { eligible($0) && !ids.contains($0.id) }.map { card($0, saved: false) }
        return mine + rest
    }

    /// The page's own matching (question, then keywords, then category); an empty term lists everything.
    static func matching(_ cards: [TAnswerCard], term: String) -> [TAnswerCard] {
        let needle = TText.normalizeForMatch(term)
        guard !needle.isEmpty else { return cards }
        func has(_ v: String) -> Bool { TText.normalizeForMatch(v).contains(needle) }
        var seen = Set<String>(); var out: [TAnswerCard] = []
        func add(_ list: [TAnswerCard]) { for c in list where seen.insert(c.id).inserted { out.append(c) } }
        add(cards.filter { has($0.question) })
        add(cards.filter { $0.keywords.contains(where: has) })
        add(cards.filter { has($0.category) })
        return out
    }
}

// MARK: - Sections a shortcut can open

enum TShortcutSection: String, CaseIterable {
    case qawlfasl, mylibrary, ask, discover

    var destination: String { rawValue }
    var symbol: String {
        switch self {
        case .qawlfasl: return "checkmark.seal"
        case .mylibrary: return "books.vertical"
        case .ask: return "questionmark.bubble"
        case .discover: return "square.grid.2x2"
        }
    }
}

// MARK: - Handoff of «اسأل»: the question being written, continued on the person's other device

/// While the person writes a question in «اسأل», the draft (and the chosen persona) can be continued on their other
/// iPhone, iPad or Mac signed in to the same Apple Account. It travels only through Handoff (device to device), never
/// to a server and never in a web address. On the other device it is only written into the field: nothing is sent to
/// the AI until the person presses «تشغيل» there and has agreed to the AI consent.
enum TAskContinuity {
    /// Handoff's payload is meant to stay small: a draft longer than this is cut.
    static let limit = 1000
    static let defaultPersona = "student"

    struct Draft: Equatable {
        var text: String
        var persona: String
    }

    static func activityType(bundleID: String) -> String { bundleID + ".ask" }

    /// Nil for an empty draft (nothing worth continuing). An unknown persona falls back to the default one.
    static func draft(text: String, persona: String) -> Draft? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let p = TOracle.personas.contains { $0.id == persona } ? persona : defaultPersona
        return Draft(text: String(t.prefix(limit)), persona: p)
    }

    static func userInfo(_ d: Draft) -> [String: Any] { ["v": 1, "draft": d.text, "persona": d.persona] }

    /// Only a well-formed payload of this version; anything else names nothing.
    static func draft(from info: [AnyHashable: Any]?) -> Draft? {
        guard let info, (info["v"] as? Int) == 1, let text = info["draft"] as? String else { return nil }
        return draft(text: text, persona: (info["persona"] as? String) ?? defaultPersona)
    }
}
