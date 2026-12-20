import Foundation

// MARK: - Language

enum TLang {
    static func isEnglish(_ l: String) -> Bool { l.lowercased().hasPrefix("en") }
    /// The native layer speaks Arabic and English only; any other page language keeps the page.
    static func supports(_ l: String) -> Bool { let c = l.lowercased(); return c.hasPrefix("ar") || c.hasPrefix("en") || c.isEmpty }
}

// MARK: - What the page says about itself (`window.__nativeData`)

struct TPageData: Equatable {
    var account: String?
    var authenticated: Bool
    var role: String?
    var locale: String
    var path: String
    var demo: Bool
    var aiConsent: Bool
    var canWrite: Bool
    var libraryRev: Int

    init?(_ raw: Any?) {
        guard let d = raw as? [String: Any], (d["v"] as? Int) == 1 else { return nil }
        account = d["account"] as? String
        authenticated = (d["authenticated"] as? Bool) ?? false
        role = d["role"] as? String
        locale = (d["locale"] as? String) ?? "ar"
        path = TPageData.normalize((d["path"] as? String) ?? "")
        demo = (d["demo"] as? Bool) ?? false
        aiConsent = (d["aiConsent"] as? Bool) ?? false
        canWrite = (d["canWrite"] as? Bool) ?? false
        libraryRev = (d["libraryRev"] as? Int) ?? 0
    }

    static func normalize(_ p: String) -> String {
        var s = p.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? ""
        while s.hasPrefix("/") { s.removeFirst() }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

/// The four destinations that have a native screen. Home, the engines and every other service stay on the web.
enum TScreen: String, Hashable {
    case qawl, library, ask, services

    /// Hybrid parity (design/wow, Dec 2026): «اسأل», «مكتبتي» and «كل الخدمات» are the web pages inside the shell,
    /// because the web has more (Ask's six answer styles, the library gallery, the services arcade) and looks better.
    /// «قول فصل» stays native: its answer screen owns the listen Live Activity, the widget and Spotlight.
    static let nativeDestinations: Set<String> = ["qawlfasl"]

    static func screen(for id: String) -> TScreen? {
        let key = TPageData.normalize(id)
        guard nativeDestinations.contains(key) else { return nil }
        switch key {
        case "qawlfasl": return .qawl
        case "mylibrary": return .library
        case "ask": return .ask
        case "discover": return .services
        default: return nil
        }
    }

    var destination: String {
        switch self { case .qawl: return "qawlfasl"; case .library: return "mylibrary"; case .ask: return "ask"; case .services: return "discover" }
    }

    /// The page is on the root of this destination (its activeTab), not on some other one.
    static func isAtRoot(pagePath: String, destination: String) -> Bool {
        TPageData.normalize(pagePath) == TPageData.normalize(destination)
    }
}

/// A question typed in the Mac app's ask field goes to the native «اسأل» when that screen can show, else to the web
/// «اسأل» as a prefill only (src/lib/askPrefill.ts): the page fills the field and sends nothing on its own.
enum TAskHandoff: Equatable {
    case native
    case web(context: String)

    /// The web's prefill mark; the bridge keeps 400 characters of context, the mark included.
    static let prefillMark = "[PREFILL]"

    /// The native «اسأل» exists (it is web now, design/wow): only then does a seed or a focus latch have a reader.
    static var nativeAsk: Bool { TScreen.screen(for: "ask") != nil }

    /// What a question typed elsewhere becomes. Every caller with text («اسأل تبيان» from قول فصل, the Mac field,
    /// Siri, Handoff) goes through `TebyanNative.prefillAsk`, so the question is never left in a field nobody reads.
    static func route(_ text: String, settled: Bool, supported: Bool, webForced: Set<String>) -> TAskHandoff {
        if settled, supported, !webForced.contains("ask"), nativeAsk { return .native }
        return .web(context: webContext(text))
    }

    static func webContext(_ text: String) -> String { prefillMark + String(text.prefix(400 - prefillMark.count)) }
}

// MARK: - Qawl Fasl categories

struct TCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    /// 0...n index into the tile hues.
    let tone: Int
}

enum TCategories {
    static let standard: [TCategory] = [
        TCategory(id: "faith-religious-questions", title: "الإيمان والأسئلة الدينية", detail: "أسئلة العقيدة، التربية الإيمانية، والغيبيات...", symbol: "sparkles", tone: 0),
        TCategory(id: "behavior", title: "السلوك والتربية والتعامل", detail: "العناد، الانضباط، تعديل السلوك، العادات...", symbol: "safari", tone: 1),
        TCategory(id: "emotions", title: "المشاعر والذكاء العاطفي", detail: "الغضب، القلق، الحب، الذكاء الوجداني...", symbol: "heart.circle", tone: 2),
        TCategory(id: "education", title: "التعلم والمدرسة", detail: "التحصيل الدراسي، المشاكل المدرسية، الشغف...", symbol: "graduationcap", tone: 3),
        TCategory(id: "digital", title: "التقنية والإنترنت", detail: "الهوية الرقمية، الألعاب، الرقابة الأبوية...", symbol: "iphone", tone: 4),
        TCategory(id: "prevention", title: "الوقاية وحماية الطفل", detail: "حماية الجسد، التحرش، الغرباء، السلامة...", symbol: "shield.lefthalf.filled", tone: 5),
        TCategory(id: "future", title: "المستقبل والإستراتيجية", detail: "الذكاء الاصطناعي، المهارات، استشراف الغد...", symbol: "binoculars", tone: 6),
        TCategory(id: "personality", title: "بناء الشخصية والثقة", detail: "الثقة بالنفس، الخوف، الاستقلالية...", symbol: "person.crop.circle", tone: 7),
        TCategory(id: "money", title: "المال والاستهلاك", detail: "الوعي المالي، الادخار، غرس قيمة العمل...", symbol: "banknote", tone: 5),
    ]

    static func standard(id: String) -> TCategory? { standard.first { $0.id == id } }
    static func standard(title: String) -> TCategory? { standard.first { $0.title == title } }

    /// The page's list (HomeView `categoriesWithQuestions`): the standard nine, plus any the data adds, once per title.
    static func all(for questions: [QawlQuestion]) -> [TCategory] {
        var order: [String] = []
        var map: [String: TCategory] = [:]
        for c in standard { order.append(c.id); map[c.id] = c }
        for q in questions {
            let catTitle = q.mainCategory.isEmpty ? q.category : q.mainCategory
            let match = standard(title: catTitle)
            let slug = q.category.isEmpty ? "" : q.category.split(whereSeparator: { $0.isWhitespace }).joined(separator: "-").lowercased()
            let id = match?.id ?? (q.categoryId.isEmpty ? (q.categorySlug.isEmpty ? slug : q.categorySlug) : q.categoryId)
            guard !id.isEmpty, map[id] == nil else { continue }
            map[id] = TCategory(id: id, title: q.category.isEmpty ? id : q.category, detail: "", symbol: "folder", tone: 3)
            order.append(id)
        }
        var seen = Set<String>(); var out: [TCategory] = []
        for id in order { if let c = map[id], seen.insert(c.title).inserted { out.append(c) } }
        return out
    }

    /// CategoryView's filter, word for word.
    static func questions(in categoryId: String, from all: [QawlQuestion]) -> [QawlQuestion] {
        let cat = standard(id: categoryId) ?? standard(title: categoryId)
        return all.filter { q in
            q.categoryId == categoryId || q.categorySlug == categoryId || q.category == categoryId || q.mainCategory == categoryId
                || (cat != nil && (q.category == cat!.title || q.mainCategory == cat!.title))
        }
    }

    static func count(in cat: TCategory, from all: [QawlQuestion]) -> Int { questions(in: cat.id, from: all).count }
}

// MARK: - Trust: sources, reviewer, last review (src/lib/qawlTrust.ts)

struct TTrust: Equatable {
    var sources: [QawlSource]
    var reviewers: [String]
    var reviewedAt: Date?
    var approved: Bool
    var hasReviewData: Bool
    /// 3 review stages: educational, religious, sources.
    var flags: [Bool]

    static let defaultReviewer = "د. أحمد الفيلكاوي"

    enum Badge { case approved, inReview, published }
    var badge: Badge { approved ? .approved : hasReviewData ? .inReview : .published }
}

enum TTrustLogic {
    static func ok(_ v: String) -> Bool { v == "published" || v == "approved" || v == "verified" }

    static func trust(_ q: QawlQuestion) -> TTrust {
        var sources = q.sources
        if sources.isEmpty, let cite = citation(q.religiousReference) { sources = [QawlSource(title: cite, url: nil)] }
        var reviewers = q.reviewedBy
        if reviewers.isEmpty { reviewers = [TTrust.defaultReviewer] }
        let flags = [ok(q.reviewEducational), ok(q.reviewReligious), ok(q.reviewSources)]
        return TTrust(sources: sources, reviewers: reviewers, reviewedAt: q.reviewedAt,
                      approved: flags.allSatisfy { $0 }, hasReviewData: q.hasReviewData, flags: flags)
    }

    /// A short, verifiable citation: an ayah with its surah and number, or a hadith's narrator.
    static func citation(_ ref: String) -> String? {
        let text = TText.collapse(ref)
        guard !text.isEmpty else { return nil }
        if let r = try? NSRegularExpression(pattern: "سورة\\s+([\\u0621-\\u064A]+(?:\\s+[\\u0621-\\u064A]+)?)\\s*(?:،\\s*الآي(?:ة|ات)\\s*|:\\s*)([\\d٠-٩]+(?:\\s*[-–]\\s*[\\d٠-٩]+)?)"),
           let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let s = Range(m.range(at: 1), in: text), let n = Range(m.range(at: 2), in: text) {
            let num = text[n].filter { !$0.isWhitespace }
            return "القرآن الكريم — سورة \(text[s])، الآية \(num)"
        }
        if let r = try? NSRegularExpression(pattern: "((?:رواه|صحيح)\\s+[^()\\-–.،\"']+)"),
           let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let g = Range(m.range(at: 1), in: text) {
            return "الحديث الشريف — " + text[g].trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    enum Audience { case child, adult }
    static func audience(_ ageGroups: [String]) -> Audience {
        let groups = ageGroups.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if groups.isEmpty { return .child }
        let words = ["كبار", "راشد", "بالغ", "شباب", "adult", "senior", "elder", "مسن"]
        func adult(_ g: String) -> Bool {
            if words.contains(where: { g.range(of: $0, options: .caseInsensitive) != nil }) { return true }
            let nums = g.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            return !nums.isEmpty && nums.min()! >= 19
        }
        return groups.allSatisfy(adult) ? .adult : .child
    }
    static func sayLabel(_ a: Audience, english: Bool) -> String {
        english ? (a == .adult ? "You can say:" : "Say to the child:") : (a == .adult ? "يمكنك أن تقول:" : "قل للطفل:")
    }
    static func reassurance(_ a: Audience, english: Bool) -> String {
        if english { return a == .adult ? "This is a very natural question, and many people ask it." : "This is a very natural question, and many children ask it." }
        return a == .adult ? "هذا السؤال طبيعي جدًا… ويمر به كثير من الناس." : "هذا السؤال طبيعي جدًا… ويحدث مع كثير من الأطفال."
    }

    /// «20 سبتمبر»: the year only when it is not this one. Western digits.
    static func reviewDate(_ d: Date, english: Bool, now: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        let same = cal.component(.year, from: d) == cal.component(.year, from: now)
        let f = DateFormatter()
        f.locale = Locale(identifier: english ? "en_US_POSIX" : "ar-u-nu-latn-ca-gregory")
        f.calendar = cal; f.timeZone = cal.timeZone
        f.setLocalizedDateFormatFromTemplate(same ? "d MMMM" : "d MMMM yyyy")
        return f.string(from: d)
    }

    /// Ages as the page writes them: «7-9» becomes «7 إلى 9».
    static func ageLine(_ groups: [String], english: Bool) -> String {
        let isRange: (String) -> Bool = { g in g.trimmingCharacters(in: .whitespaces).range(of: "^\\d+\\s*-\\s*\\d+$", options: .regularExpression) != nil }
        let parts = groups.map { g -> String in
            let t = g.trimmingCharacters(in: .whitespaces)
            guard isRange(t) else { return t }
            let n = t.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
            return n.joined(separator: english ? " to " : " إلى ")
        }
        let suffix = !groups.isEmpty && groups.allSatisfy(isRange) ? (english ? " years" : " سنوات") : ""
        return parts.joined(separator: english ? ", " : "، ") + suffix
    }
}

// MARK: - Search and the home lists

enum TSearch {
    /// HomeView's own list: the exact search the page makes (question text, then keywords, then category), but every hit, in that order.
    static func matches(_ questions: [QawlQuestion], term: String) -> [QawlQuestion] {
        let needle = TText.normalizeForMatch(term)
        guard needle.count >= 3 else { return [] }
        func has(_ v: String) -> Bool { TText.normalizeForMatch(v).contains(needle) }
        var seen = Set<String>(); var out: [QawlQuestion] = []
        func add(_ list: [QawlQuestion]) { for q in list where seen.insert(q.id).inserted { out.append(q) } }
        add(questions.filter { has($0.question) })
        add(questions.filter { $0.keywords.contains(where: has) })
        add(questions.filter { has($0.category) || has($0.mainCategory) })
        return out
    }

    /// The first hit the page itself would open (`findLocalQawlMatch`).
    static func firstMatch(_ questions: [QawlQuestion], term: String) -> QawlQuestion? { matches(questions, term: term).first }

    /// «رائج الآن» shows only terms that lead to an answer already in the library, once per query (case-insensitive).
    static func visibleTrends(_ trends: [QawlTrend], questions: [QawlQuestion]) -> [QawlTrend] {
        var seen = Set<String>()
        return trends.filter { t in
            !t.query.isEmpty && seen.insert(t.query.lowercased()).inserted && firstMatch(questions, term: t.query) != nil
        }
    }

    static func todayKey(_ now: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: now)
    }

    /// Daily picks: marked for today (or marked daily), newest first; else a date-seeded shuffle, so the day always has ten.
    static func dailyPicks(_ questions: [QawlQuestion], now: Date = Date()) -> [QawlQuestion] {
        let today = todayKey(now)
        let marked = questions.filter { $0.dailyPickDate == today || $0.isDailyPick }.sorted { $0.createdAt > $1.createdAt }
        if !marked.isEmpty { return Array(marked.prefix(10)) }
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents(in: TimeZone.current, from: now)
        let seed = Double((c.year ?? 2000) * 1000 + (c.month ?? 1) * 100 + (c.day ?? 1))
        func pr(_ s: Double) -> Double { let x = sin(s) * 10000; return x - floor(x) }
        return Array(questions.sorted { pr(seed + Double($0.id.count)) < pr(seed + Double($1.id.count)) }.prefix(10))
    }

    static let ageFilters = ["0-3", "4-6", "7-9", "10-12", "13-15", "16-18"]

    /// EmergencyView: a substring of the question text and an optional age group.
    static func emergency(_ questions: [QawlQuestion], search: String, age: String?) -> [QawlQuestion] {
        questions.filter { q in
            if !search.isEmpty && !q.question.contains(search) { return false }
            if let age, !q.ageGroups.contains(age) { return false }
            return true
        }
    }
}

// MARK: - All services

struct TServiceCategory: Codable, Hashable, Identifiable { var id: String; var title: String; var description: String }

struct TService: Codable, Hashable, Identifiable {
    var id: String
    var category: String
    var title: String
    var brand: String
    var description: String
    var names: [String]
    var keywords: [String]
    var body: [String]
    var featured: Bool
    var accent: String
    var accentDark: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        category = (try? c.decode(String.self, forKey: .category)) ?? ""
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        brand = (try? c.decode(String.self, forKey: .brand)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        names = (try? c.decode([String].self, forKey: .names)) ?? []
        keywords = (try? c.decode([String].self, forKey: .keywords)) ?? []
        body = (try? c.decode([String].self, forKey: .body)) ?? []
        featured = (try? c.decode(Bool.self, forKey: .featured)) ?? false
        accent = (try? c.decode(String.self, forKey: .accent)) ?? "#35539a"
        accentDark = (try? c.decode(String.self, forKey: .accentDark)) ?? "#8fa8e0"
    }
    enum K: String, CodingKey { case id, category, title, brand, description, names, keywords, body, featured, accent, accentDark }
}

struct TServicesPayload: Codable, Equatable {
    var categories: [TServiceCategory]
    var services: [TService]

    init(categories: [TServiceCategory], services: [TService]) { self.categories = categories; self.services = services }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        categories = (try? c.decode([TServiceCategory].self, forKey: .categories)) ?? []
        services = (try? c.decode([TService].self, forKey: .services)) ?? []
    }
    enum K: String, CodingKey { case categories, services }
}

enum TServices {
    /// The page's own normalisation for this list (a little narrower than the Qawl one).
    static func normalize(_ v: String) -> String {
        var out = ""
        for u in v.lowercased().unicodeScalars {
            switch u.value {
            case 0x0625, 0x0623, 0x0622: out.unicodeScalars.append("\u{0627}")
            case 0x0649: out.unicodeScalars.append("\u{064A}")
            case 0x0629: out.unicodeScalars.append("\u{0647}")
            case 0x064B...0x0652: continue
            default: out.unicodeScalars.append(u)
            }
        }
        return out
    }

    private static func tokens(_ v: String) -> [String] {
        normalize(v).split(whereSeparator: { c in
            !(c.unicodeScalars.allSatisfy { ($0.value >= 0x0621 && $0.value <= 0x064A) || ($0.value >= 0x61 && $0.value <= 0x7A) || ($0.value >= 0x30 && $0.value <= 0x39) })
        }).map(String.init)
    }

    private static func hit(_ field: String, _ word: String) -> Int {
        let list = tokens(field)
        if list.contains(word) { return 2 }
        if list.contains(where: { ($0.count >= 3 && $0.hasPrefix(word)) || ($0.count >= 3 && word.hasPrefix($0)) }) { return 1 }
        return 0
    }

    /// A partial match reorders the list, never empties it (no hit at all: the whole category, as the page does).
    static func filter(_ services: [TService], query: String, category: String?) -> [TService] {
        let inCategory = services.filter { category == nil || $0.category == category }
        let words = normalize(query).split(whereSeparator: { " \t\n\r،,.؟?!".contains($0) }).map(String.init).filter { $0.count >= 3 }
        if words.isEmpty { return inCategory }
        let scored = inCategory.map { s -> (TService, Int) in
            let name = s.names.joined(separator: " "), kw = s.keywords.joined(separator: " "), body = s.body.joined(separator: " ")
            var score = 0
            for w in words { score += hit(kw, w) * 3 + hit(name, w) * 3 + hit(body, w) }
            return (s, score)
        }
        let hits = scored.filter { $0.1 > 0 }
        if hits.isEmpty { return inCategory }
        return hits.enumerated().sorted { a, b in a.element.1 != b.element.1 ? a.element.1 > b.element.1 : a.offset < b.offset }.map { $0.element.0 }
    }

    /// The web's CATEGORY_ICONS (BookOpenText, Scale, Wrench, Lightbulb, Route, LibraryBig; Grid3X3 for «الكل»).
    static func categorySymbol(_ id: String?) -> String {
        switch id {
        case "understand": return "book.pages"
        case "decide": return "scalemass"
        case "solve": return "wrench.and.screwdriver"
        case "create": return "lightbulb"
        case "plan": return "map"
        case "personal": return "books.vertical"
        case nil: return "square.grid.3x3"
        default: return "square.grid.2x2"
        }
    }

    /// SF Symbol per service (the page's icons are React components; the native side picks its own, by id).
    static func symbol(_ id: String, category: String) -> String {
        switch id {
        case "qawlfasl": return "checkmark.seal"
        case "ask", "oracle": return "questionmark.bubble"
        case "mylibrary": return "books.vertical"
        case "home": return "house"
        case "mindmap": return "point.3.connected.trianglepath.dotted"
        case "timemachine": return "clock.arrow.circlepath"
        case "simulation": return "flask"
        case "quiz": return "checklist"
        case "story": return "book"
        case "roadmap": return "map"
        case "council": return "person.3"
        case "concepts": return "lightbulb"
        case "contact": return "envelope"
        default: return "square.grid.2x2"
        }
    }
}

// MARK: - Ask Tebyan (the Oracle)

struct TPersona: Identifiable, Hashable {
    let id: String
    let ar: String
    let en: String
    func label(english: Bool) -> String { english ? en : ar }
}

enum TOracle {
    static let personas = [
        TPersona(id: "parent", ar: "الوالد/الوالدة", en: "Parent/Guardian"),
        TPersona(id: "expert", ar: "مستشار/ة", en: "Counselor"),
        TPersona(id: "child", ar: "طفل/ة", en: "Child"),
        TPersona(id: "student", ar: "طالب/ة", en: "Student"),
        TPersona(id: "senior", ar: "كبير/ة سن", en: "Senior"),
        TPersona(id: "government", ar: "قائد/ة", en: "Leader"),
    ]

    /// The run button works only on a real question (the page never sends an empty one).
    static func canRun(_ input: String) -> Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// The answer's text, as blocks the screen can draw (headings, lists, quotes, paragraphs).
enum TBlock: Equatable {
    case heading(Int, String)
    case bullet(String)
    case numbered(String, String)
    case quote(String)
    case paragraph(String)
    case rule
}

enum TMarkdown {
    static func blocks(_ text: String) -> [TBlock] {
        var out: [TBlock] = []
        var para: [String] = []
        func flush() { if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] } }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            if line.range(of: "^(-{3,}|\\*{3,}|_{3,})$", options: .regularExpression) != nil { flush(); out.append(.rule); continue }
            if let m = line.range(of: "^#{1,6}\\s+", options: .regularExpression) {
                flush()
                let level = line[m].filter { $0 == "#" }.count
                out.append(.heading(min(level, 3), String(line[m.upperBound...]).trimmingCharacters(in: .whitespaces))); continue
            }
            if let m = line.range(of: "^[-*•]\\s+", options: .regularExpression) { flush(); out.append(.bullet(String(line[m.upperBound...]))); continue }
            if let m = line.range(of: "^(\\d{1,3})[.)]\\s+", options: .regularExpression) {
                flush()
                let n = line[m].filter { $0.isNumber }
                out.append(.numbered(String(n), String(line[m.upperBound...]))); continue
            }
            if line.hasPrefix(">") { flush(); out.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))); continue }
            para.append(line)
        }
        flush()
        return out
    }
}

// MARK: - Library: the ring and the filters

enum TLibrary {
    /// Items of one kind (nil: all).
    static func filter(_ items: [LibraryItem], type: String?) -> [LibraryItem] {
        guard let type else { return items }
        return items.filter { $0.type == type }
    }

    /// The share of each kind, for the ring: fractions that sum to 1 (empty library: none).
    static func shares(_ items: [LibraryItem]) -> [(type: String, fraction: Double)] {
        guard !items.isEmpty else { return [] }
        return LibraryKinds.counts(items).map { ($0.type, Double($0.count) / Double(items.count)) }
    }

    /// Which web destination a saved item returns to, when it is not one the native screens can open.
    static func destination(for item: LibraryItem) -> String? {
        let tab = item.tabId
        if !tab.isEmpty { return tab }
        switch item.type {
        case "oracle": return "ask"
        case "qawlfasl": return "qawlfasl"
        case "concept": return "concepts"
        case "roadmap": return "roadmap"
        default: return nil
        }
    }
}

// MARK: - Qawl Fasl home: category counts (HomeView `DnaCount` + its bar)

extension TCategories {
    /// The largest count among the tiles (never 0), the web's `maxCount`.
    static func maxCount(_ cats: [TCategory], from all: [QawlQuestion]) -> Int {
        max(1, cats.map { count(in: $0, from: all) }.max() ?? 0)
    }
    /// The bar's share of the largest tile, 0…1.
    static func share(_ count: Int, max top: Int) -> Double { top <= 0 ? 0 : min(1, max(0, Double(count) / Double(top))) }
    /// «12 حالة مؤكدة» / «قيد الإعداد», as the web tile says it.
    static func countLabel(_ count: Int, english: Bool) -> String {
        count > 0 ? (english ? "\(count) confirmed cases" : "\(count) حالة مؤكدة") : (english ? "In preparation" : "قيد الإعداد")
    }
}

// MARK: - The answer: review stepper and the answer map (QuestionDetailView reviewSteps / answerNodes)

enum TStepState: Equatable { case done, current, pending }

struct THubNode: Equatable, Identifiable {
    enum Target: Equatable { case quick, age, steps, resources }
    let id: String
    let ar: String
    let en: String
    let symbol: String
    let tone: Int
    /// A count shown on the node (ages, steps, sources); nil for the three quick-answer nodes.
    let value: Int?
    let on: Bool
    let target: Target
    func label(english: Bool) -> String { english ? en : ar }
}

extension TTrustLogic {
    /// التربوية → الشرعية → المصادر → معتمد: the first stage not yet approved is the current one.
    static func reviewSteps(_ t: TTrust) -> [TStepState] {
        let firstPending = t.flags.firstIndex(of: false)
        var out = t.flags.enumerated().map { i, f -> TStepState in f ? .done : (i == firstPending ? .current : .pending) }
        out.append(t.approved ? .done : .pending)
        return out
    }
    static func reviewLabels(english: Bool) -> [String] {
        english ? ["Educational", "Religious", "Sources", "Approved"] : ["التربوية", "الشرعية", "المصادر", "معتمد"]
    }

    /// «درجة الحسم»: حذر for a high-risk answer, متزن otherwise.
    static func decisiveness(_ q: QawlQuestion, english: Bool) -> String {
        q.isHighRisk ? (english ? "Careful" : "حذر") : (english ? "Balanced" : "متزن")
    }

    /// The six nodes around the question, in the web's order.
    static func hubNodes(_ q: QawlQuestion, trust: TTrust) -> [THubNode] {
        let sources = q.resources.isEmpty ? trust.sources.count : q.resources.count
        return [
            THubNode(id: "say", ar: "قُل هذا", en: "Say this", symbol: "quote.bubble", tone: 5, value: nil, on: !q.sayThis.isEmpty, target: .quick),
            THubNode(id: "dont", ar: "لا تَقُل", en: "Don't say", symbol: "nosign", tone: 2, value: nil, on: !q.dontSayThis.isEmpty, target: .quick),
            THubNode(id: "do", ar: "افعل الآن", en: "Do now", symbol: "bolt", tone: 0, value: nil, on: !q.doThisNow.isEmpty, target: .quick),
            THubNode(id: "age", ar: "الأعمار", en: "Ages", symbol: "person.2", tone: 1, value: q.byAge.count, on: !q.byAge.isEmpty, target: .age),
            THubNode(id: "steps", ar: "الخطوات", en: "Steps", symbol: "checklist", tone: 6, value: q.practicalSteps.count, on: !q.practicalSteps.isEmpty, target: .steps),
            THubNode(id: "res", ar: "المصادر", en: "Sources", symbol: "books.vertical", tone: 7, value: sources, on: sources > 0, target: .resources),
        ]
    }
}

// MARK: - «اسأل تبيان»: the door's six answer styles (AskTebyanDoor MODES)

struct TAskMode: Identifiable, Hashable {
    let id: String
    let ar: String
    let en: String
    let hintAr: String
    let hintEn: String
    let symbol: String
    /// Only «مستشار» answers on the native screen; the others open the web door on that style, filled and not sent.
    var isNative: Bool { id == "counsel" }
    func label(english: Bool) -> String { english ? en : ar }
    func hint(english: Bool) -> String { english ? hintEn : hintAr }
}

enum TAskModes {
    static let all = [
        TAskMode(id: "counsel", ar: "مستشار", en: "Counsel", hintAr: "جواب متوازن وشامل", hintEn: "A balanced, complete answer", symbol: "questionmark.bubble"),
        TAskMode(id: "simplify", ar: "بسّط لي", en: "Simplify", hintAr: "يفكك الفكرة المعقدة خطوة خطوة", hintEn: "Breaks the complex idea down step by step", symbol: "lightbulb"),
        TAskMode(id: "map", ar: "خريطة", en: "Map", hintAr: "يرتب الجواب خريطة متفرعة تربط الفكرة بجذورها", hintEn: "Arranges the answer as a branching map", symbol: "point.3.connected.trianglepath.dotted"),
        TAskMode(id: "story", ar: "قصة", en: "Story", hintAr: "يحوّل الجواب قصة ممتعة لطفل أو طالب", hintEn: "Turns the answer into an engaging story", symbol: "book"),
        TAskMode(id: "eras", ar: "عبر الزمن", en: "Through time", hintAr: "يعرض الفكرة أمس واليوم وغداً", hintEn: "Shows the idea across past, present and future", symbol: "hourglass"),
        TAskMode(id: "reflect", ar: "تأملي", en: "Reflective", hintAr: "جواب بلغة الحكمة والسكينة", hintEn: "An answer in the language of calm wisdom", symbol: "scroll"),
    ]

    /// The web's mode mark (src/lib/askPrefill.ts ASK_MODE_MARK): `[MODE:story]`.
    static let modeMark = "[MODE:"

    /// What the web door receives: the style, then the prefill mark, then the question (400 characters in all).
    /// The door opens on that style with the field filled; nothing is sent until the person presses and agrees.
    static func webContext(mode: String, text: String) -> String {
        let head = modeMark + mode + "]" + TAskHandoff.prefillMark
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return head + String(body.prefix(max(0, 400 - head.count)))
    }
}


// MARK: - iPhone Duo closed (the side tab rail)

/// The only gate for the rail's top capsule on web tabs: UIKit's own report (iOS 27.1+, `reservedRegions`), never a
/// guess from the window's shape (which misfires on iPad Split View, Stage Manager, the app on a Mac, the keyboard).
/// Duo closed = an active occlusion region (the system's clock/battery column) at the top trailing corner, and no hinge.
/// iPhone Duo open flat and sideways (951 × 669): the fold runs down the middle, so a wide screen is two pages
/// meeting at it. Widths are physical (left / right of the fold) inside the column; nil = one column, as before.
enum DuoPanes {
    struct Widths: Equatable { var left: CGFloat; var right: CGFloat }

    static func widths(window: CGSize, phone: Bool, contentMinX: CGFloat, contentWidth: CGFloat, divisionX: CGFloat?) -> Widths? {
        // Only a phone this wide and this tall is the Duo's inner screen (no other iPhone passes 520 sideways).
        guard phone, window.width >= 860, window.width <= 1000, window.height >= 600, window.height <= 720 else { return nil }
        let fold = (divisionX ?? window.width / 2) - contentMinX
        let left = fold, right = contentWidth - fold
        // Too little room on either side (a sidebar is up, so the column already ends at the fold): one column.
        guard left >= 320, right >= 320 else { return nil }
        return Widths(left: left, right: right)
    }
}

enum TebyanDuoRail {
    /// Only the column-shaped occlusions may stand for Duo's clock column. A window (unlike the page's own view) also
    /// reports the status bar strip on a regular iPhone: {0, 0, 402, 54} in portrait and {820, 0, 54, 402} in one
    /// landscape, both touching the trailing edge at the top. Passed to isClosed as is, every iPhone looked like Duo
    /// closed. A side column is under half the width and under half the height (Duo's is 84 x 174 of 466 x 678).
    static func sideColumns(_ occlusions: [CGRect], in bounds: CGSize) -> [CGRect] {
        occlusions.filter { $0.size.width > 0 && $0.size.width < bounds.width / 2 && $0.size.height < bounds.height / 2 }
    }

    static func isClosed(occlusions: [CGRect], divisions: [CGRect], bounds: CGSize) -> Bool {
        guard bounds.width > 0, bounds.height > 0, divisions.isEmpty else { return false }
        let trailing: CGFloat = bounds.width - 1
        let topBand: CGFloat = bounds.height * 0.25
        return occlusions.contains { (r: CGRect) -> Bool in
            guard r.size.width > 0, r.size.height > 0 else { return false }
            return r.origin.x + r.size.width >= trailing && r.origin.y < topBand
        }
    }

    /// The bar above a web tab is shown only on Duo closed AND when at least one rail button is drawn:
    /// an empty bar would be a blank band above the page.
    static func showsBar(closed: Bool, search: Bool, guide: Bool = false, alerts: Bool) -> Bool {
        closed && (search || guide || alerts)
    }

    /// With the bar shown, the web tab's page starts below it (a visible bar takes the touches across its frame,
    /// so nothing tappable may sit under it); without the bar the page runs under the top edge as always.
    static func ignoresTopSafeArea(bar: Bool) -> Bool { !bar }

    /// Where the single web view is shown. Only a top-level web tab starts its page below the rail bar; «المزيد»
    /// pages and a native screen's web layer still run under a titled bar, so their page keeps its own inset.
    enum Place: Equatable { case webTab, more, nativeScreen, elsewhere }

    /// The page drops its own top inset (data-duo-rail) only in a web tab whose rail bar is shown.
    static func marksPage(bar: Bool, place: Place) -> Bool { bar && place == .webTab }

    /// The page is told so it drops its own top inset (no double gap). Allow-listed: one fixed attribute, value
    /// "1" or removed, mirrored in sessionStorage so a reload re-applies it at document start (documentStartScript)
    /// before the first paint; nothing from outside reaches either script.
    static let railAttribute = "data-duo-rail"
    static func attributeScript(mark: Bool) -> String {
        mark ? "document.documentElement.setAttribute('data-duo-rail','1');try{sessionStorage.setItem('duo-rail','1')}catch(e){}"
             : "document.documentElement.removeAttribute('data-duo-rail');try{sessionStorage.removeItem('duo-rail')}catch(e){}"
    }
    static let documentStartScript =
        "try{if(sessionStorage.getItem('duo-rail')==='1')document.documentElement.setAttribute('data-duo-rail','1')}catch(e){}"
}
