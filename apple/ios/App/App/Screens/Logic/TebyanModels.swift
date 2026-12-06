import Foundation

// MARK: - A Qawl Fasl question, as the page sends it (src/components/tabs/QawlFasl/types.ts)

struct QawlResource: Equatable, Hashable {
    var type: String
    var title: String
    var detail: String
    var url: URL?
}

struct QawlSource: Equatable, Hashable { var title: String; var url: URL? }

struct QawlByAge: Equatable, Hashable { var age: String; var text: String }

/// Every field is optional in the data (built-in questions, published ones and the demo library differ),
/// so reading is lenient. The raw record is kept: the page gets back exactly what it sent.
struct QawlQuestion: Codable, Identifiable, Hashable {
    let raw: TJSON
    let id: String
    let question: String
    let category: String
    let categoryId: String
    let categorySlug: String
    let mainCategory: String
    let keywords: [String]
    let ageGroups: [String]
    let riskLevel: String
    let quickSummary: String
    let sayThis: String
    let dontSayThis: String
    let doThisNow: String
    let commonMistake: String
    let educationalView: String
    let suggestedAnswer: String
    let byAge: [QawlByAge]
    let practicalSteps: [String]
    let exercises: [String]
    let whenToWorry: String
    let religiousReference: String
    let resources: [QawlResource]
    let closingThought: String
    let createdAt: Double
    let updatedAt: Double
    let isDailyPick: Bool
    let dailyPickDate: String
    let reviewEducational: String
    let reviewReligious: String
    let reviewSources: String
    /// The record carries a review status at all (otherwise the badge stays neutral: no approval claimed, no gap implied).
    let hasReviewData: Bool
    let sources: [QawlSource]
    let reviewedBy: [String]
    let reviewedAt: Date?

    init(raw: TJSON) {
        self.raw = raw
        id = raw["id"].text
        question = raw["question"].text.isEmpty ? raw["title"].text : raw["question"].text
        category = raw["category"].text
        categoryId = raw["categoryId"].text
        categorySlug = raw["categorySlug"].text
        mainCategory = raw["mainCategory"].text
        keywords = raw["keywords"].strings
        ageGroups = raw["ageGroups"].strings
        riskLevel = raw["riskLevel"].text
        quickSummary = raw["quickSummary"].text
        let qa = raw["quickAnswer"]
        sayThis = qa["sayThis"].text
        dontSayThis = qa["dontSayThis"].text
        doThisNow = qa["doThisNow"].text
        commonMistake = raw["commonMistake"].text
        educationalView = raw["educationalView"].text
        suggestedAnswer = raw["suggestedAnswer"].text
        byAge = raw["byAgeVersions"].list.map { QawlByAge(age: $0["age"].text, text: $0["text"].text) }
        practicalSteps = raw["practicalSteps"].strings
        exercises = raw["exercises"].strings
        whenToWorry = raw["whenToWorry"].text
        religiousReference = raw["religiousReference"].text
        resources = raw["resources"].list.map {
            QawlResource(type: $0["type"].text, title: $0["title"].text, detail: $0["description"].text, url: Self.webURL($0["url"].text))
        }
        closingThought = raw["closingThought"].text
        createdAt = raw["createdAt"].number ?? 0
        updatedAt = raw["updatedAt"].number ?? 0
        isDailyPick = raw["isDailyPick"].boolValue
        dailyPickDate = raw["dailyPickDate"].text
        let rs = raw["reviewStatus"]
        reviewEducational = rs["educational"].text
        reviewReligious = rs["religious"].text
        reviewSources = rs["sources"].text
        hasReviewData = rs.object != nil
        sources = raw["sources"].list.compactMap { s -> QawlSource? in
            if case .string(let t) = s { let c = TText.collapse(t); return c.isEmpty ? nil : QawlSource(title: c, url: nil) }
            let title = TText.collapse(s["title"].text)
            return title.isEmpty ? nil : QawlSource(title: title, url: Self.webURL(s["url"].text))
        }
        let rb = raw["reviewedBy"]
        if case .array = rb { reviewedBy = rb.strings.map(TText.collapse).filter { !$0.isEmpty } }
        else { let t = TText.collapse(rb.text); reviewedBy = t.isEmpty ? [] : [t] }
        let at = raw["reviewedAt"]
        let when: Double? = {
            if case .string(let s) = at, !s.isEmpty {
                if let n = Double(s) { return n / 1000 }
                let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let d = f.date(from: s) { return d.timeIntervalSince1970 }
                let g = ISO8601DateFormatter()
                if let d = g.date(from: s) { return d.timeIntervalSince1970 }
                let h = DateFormatter(); h.locale = Locale(identifier: "en_US_POSIX"); h.dateFormat = "yyyy-MM-dd"; h.timeZone = TimeZone(identifier: "UTC")
                return h.date(from: s)?.timeIntervalSince1970
            }
            if let n = at.number { return n / 1000 }
            return nil
        }()
        let fallback = raw["updatedAt"].number
        if let w = when { reviewedAt = Date(timeIntervalSince1970: w) }
        else if let f = fallback, f > 0 { reviewedAt = Date(timeIntervalSince1970: f / 1000) }
        else { reviewedAt = nil }
    }

    init(from decoder: Decoder) throws { self.init(raw: try TJSON(from: decoder)) }
    func encode(to encoder: Encoder) throws { try raw.encode(to: encoder) }
    static func == (a: QawlQuestion, b: QawlQuestion) -> Bool { a.raw == b.raw }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func webURL(_ s: String) -> URL? {
        guard s.hasPrefix("http://") || s.hasPrefix("https://"), let u = URL(string: s) ?? URL(string: s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(.urlPathAllowed).union(CharacterSet(charactersIn: ":/?&=#%"))) ?? "") else { return nil }
        return u
    }

    var title: String { question }
    var isHighRisk: Bool { riskLevel == "high" }
}

struct QawlLibraryPayload: Codable, Equatable {
    var questions: [QawlQuestion]
    var demo: Bool

    init(questions: [QawlQuestion], demo: Bool) { self.questions = questions; self.demo = demo }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        questions = (try? c.decode([QawlQuestion].self, forKey: .questions)) ?? []
        demo = (try? c.decode(Bool.self, forKey: .demo)) ?? false
    }
    enum Keys: String, CodingKey { case questions, demo }
}

struct QawlQuestionList: Codable, Equatable {
    var questions: [QawlQuestion]
    init(questions: [QawlQuestion]) { self.questions = questions }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        questions = (try? c.decode([QawlQuestion].self, forKey: .questions)) ?? []
    }
    enum Keys: String, CodingKey { case questions }
}

struct QawlTrend: Codable, Equatable, Hashable { var query: String; var count: Int }
struct QawlTrends: Codable, Equatable {
    var trends: [QawlTrend]
    init(trends: [QawlTrend]) { self.trends = trends }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        trends = (try? c.decode([QawlTrend].self, forKey: .trends)) ?? []
    }
    enum Keys: String, CodingKey { case trends }
}

// MARK: - «مكتبتي»: the page's own saved items

struct LibraryItem: Identifiable, Equatable, Hashable {
    let index: Int
    let raw: TJSON

    /// Stable within one reading: the page's id when it has one, else the position.
    var id: String { (storedId.isEmpty ? "idx" : storedId) + "#\(index)" }
    var storedId: String { raw["id"].text }

    /// «item» for anything that is not a record (a plain string the person saved), as the page counts it.
    var type: String {
        if case .object = raw { let t = raw["type"].text; return t.isEmpty ? "item" : t }
        return "item"
    }
    /// The card's own kind: a plain string is «نص».
    var cardType: String {
        if case .string = raw { return "text" }
        return type
    }

    var tabId: String { raw["tabId"].text }

    var title: String {
        switch cardType {
        case "qawlfasl": return first("question", "title")
        case "oracle", "concept": return raw["question"].text
        case "roadmap": return raw["title"].text
        case "text": return ""
        default: return raw["title"].text
        }
    }

    var content: String {
        switch cardType {
        case "qawlfasl": return raw["quickSummary"].text
        case "oracle", "concept": return raw["content"].text
        case "roadmap": return raw["estimated_duration"].text
        case "text": return raw.text
        default:
            let t = first("text", "content", "question")
            return t.isEmpty ? raw.compact : t
        }
    }

    /// A full Qawl Fasl record is saved with its whole text: the native answer screen can open it straight from the library.
    var question: QawlQuestion? {
        guard cardType == "qawlfasl", !raw["quickSummary"].text.isEmpty || !raw["quickAnswer"].isNull else { return nil }
        let q = QawlQuestion(raw: raw)
        return q.id.isEmpty || q.question.isEmpty ? nil : q
    }

    private func first(_ keys: String...) -> String {
        for k in keys { let v = raw[k].text; if !v.isEmpty { return v } }
        return ""
    }
}

struct LibraryPayload: Codable, Equatable {
    var items: [TJSON]
    init(items: [TJSON]) { self.items = items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        items = (try? c.decode([TJSON].self, forKey: .items)) ?? []
    }
    enum Keys: String, CodingKey { case items }
    var list: [LibraryItem] { items.enumerated().map { LibraryItem(index: $0.offset, raw: $0.element) } }
}

enum LibraryKinds {
    /// Order of the legend: as the page lists the kinds it knows, then the rest.
    static let known = ["qawlfasl", "oracle", "concept", "roadmap", "item"]

    static func label(_ type: String, english: Bool) -> String {
        switch type {
        case "qawlfasl": return english ? "Qawl Fasl" : "قول فصل"
        case "oracle": return english ? "Oracle" : "المستشار"
        case "concept": return english ? "Concepts" : "الأفكار"
        case "roadmap": return english ? "Roadmap" : "المسار"
        case "text": return english ? "Text" : "نص"
        case "item": return english ? "Items" : "مادة"
        default: return type
        }
    }

    /// The label on one card (its own kind, as the museum label says it).
    static func cardLabel(_ type: String, english: Bool) -> String {
        switch type {
        case "oracle": return english ? "Oracle" : "المستشار الكلي"
        case "concept": return english ? "Concepts" : "المفاهيم"
        case "roadmap": return english ? "Roadmap" : "خارطة الطريق"
        case "item": return english ? "Item" : "مادة"
        default: return label(type, english: english)
        }
    }

    /// Counts per kind, in the legend's order.
    static func counts(_ items: [LibraryItem]) -> [(type: String, count: Int)] {
        var map: [String: Int] = [:]
        for i in items { map[i.type, default: 0] += 1 }
        let ordered = known.filter { map[$0] != nil } + map.keys.filter { !known.contains($0) }.sorted()
        return ordered.map { ($0, map[$0] ?? 0) }
    }
}
