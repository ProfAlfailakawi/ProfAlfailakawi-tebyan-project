import Foundation

// MARK: - What the widget shows (the library's own public answers, a different one each day)
//
// Written by the app, read by the widget extension. It holds no account, no token and nothing of the person: only up to a
// fortnight of public question titles with their short summary, so the widget can change its question at midnight by itself.
// Foundation only, so tests run it.

struct TebyanDaily: Codable, Equatable {
    var id: String
    var question: String
    var summary: String
    var category: String
}

struct TebyanBriefing: Codable, Equatable {
    var updatedAt: Date
    var items: [TebyanDaily]
    var english: Bool

    /// The question for a given day: the list turns once a day, in order. `offset` steps further along the same list
    /// (the widget's «التالي» button).
    func item(on date: Date, offset: Int = 0, calendar: Calendar = .current) -> TebyanDaily? {
        guard !items.isEmpty else { return nil }
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        let i = day + offset
        return items[((i % items.count) + items.count) % items.count]
    }
}

// MARK: - What each widget shows, so no two show the same question
extension TebyanBriefing {
    /// The distinct public categories, in the list's own order.
    var categories: [String] {
        var seen = Set<String>()
        return items.map(\.category).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func turn<T>(_ a: [T], _ by: Int) -> [T] {
        guard !a.isEmpty else { return a }
        let k = ((by % a.count) + a.count) % a.count
        return Array(a[k...] + a[..<k])
    }

    /// Questions beside today's: never the day's own (nor the one «التالي» stepped to), one per other category first, turning each
    /// day. «نظرة موجزة» takes the first two; the chosen-category widget on «تلقائي» takes the third.
    func others(on date: Date, step: Int = 0, calendar: Calendar = .current) -> [TebyanDaily] {
        guard let today = item(on: date, calendar: calendar) else { return [] }
        let day = TebyanDailyCursor.day(of: date, calendar: calendar)
        var used: Set<String> = [today.id]
        if let stepped = item(on: date, offset: step, calendar: calendar) { used.insert(stepped.id) }
        var out: [TebyanDaily] = []
        for c in Self.turn(categories.filter { $0 != today.category }, day) {
            if let q = Self.turn(items.filter { $0.category == c }, day).first(where: { !used.contains($0.id) }) {
                used.insert(q.id); out.append(q)
            }
        }
        for q in Self.turn(items, day) where out.count < 3 && !used.contains(q.id) { used.insert(q.id); out.append(q) }
        // Nothing but today's question is eligible: show it rather than a blank page.
        return out.isEmpty ? [today] : out
    }

    /// The chosen-category widget's question. nil or a category that is gone means «تلقائي»; `missing` says which it was.
    func topic(_ category: String?, on date: Date, step: Int = 0, calendar: Calendar = .current) -> (item: TebyanDaily?, missing: Bool) {
        let automatic = { () -> TebyanDaily? in
            let o = others(on: date, step: step, calendar: calendar)
            return o.count > 2 ? o[2] : (o.last ?? item(on: date, calendar: calendar))
        }
        guard let category else { return (automatic(), false) }
        let pool = items.filter { $0.category == category }
        guard !pool.isEmpty else { return (automatic(), true) }
        let turned = Self.turn(pool, TebyanDailyCursor.day(of: date, calendar: calendar))
        let todayID = item(on: date, calendar: calendar)?.id
        return (turned.first { $0.id != todayID } ?? turned.first, false)
    }
}

/// The widget's «التالي» steps: how far past the day's own question the person has moved, today only. A new day starts
/// again on that day's question. Kept by the widget extension in its own defaults (no App Group, nothing of the person).
struct TebyanDailyCursor: Codable, Equatable {
    var day: Int
    var offset: Int

    static func day(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    /// The offset that applies on that date: zero on any other day than the one it was set.
    func offset(on date: Date, calendar: Calendar = .current) -> Int {
        day == Self.day(of: date, calendar: calendar) ? offset : 0
    }

    /// One step further today, wrapping around a list of `count` questions.
    func advanced(now: Date, count: Int, calendar: Calendar = .current) -> TebyanDailyCursor {
        let n = max(count, 1)
        return TebyanDailyCursor(day: Self.day(of: now, calendar: calendar), offset: (offset(on: now, calendar: calendar) + 1) % n)
    }
}

enum TebyanLink {
    static let scheme = "tebyan"
    /// `tebyan://open/<destination>` or `tebyan://open/question/<id>`.
    static func url(destination: String) -> URL { URL(string: "\(scheme)://open/\(destination)")! }
    static func url(question id: String) -> URL { URL(string: "\(scheme)://open/question/\(id)")! }

    enum Target: Equatable { case destination(String), question(String) }

    /// Only the two shapes above; anything else (another host, a stray path, a malformed id) names nothing.
    static func target(from url: URL) -> Target? {
        guard url.scheme == scheme, url.host == "open" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if parts.count == 2, parts[0] == "question", validID(parts[1]) { return .question(parts[1]) }
        if parts.count == 1, validID(parts[0]) { return .destination(parts[0]) }
        return nil
    }

    /// A universal link on the site's own host (public/.well-known/apple-app-site-association lists «/», «/qawl» and
    /// «/qawl/<id>/»): `/qawl/<id>` and `/?tab=qawlfasl&q=<id>` name an answer, `/qawl` and `/?tab=<id>` a destination.
    /// nil for the home page, another host, or anything malformed: the app then simply opens.
    static func target(webURL url: URL, host: String) -> Target? {
        guard url.scheme?.lowercased() == "https", let h = url.host?.lowercased(), !host.isEmpty, h == host.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if parts.first == "qawl" {
            if parts.count == 2, validID(parts[1]) { return .question(parts[1]) }
            return parts.count == 1 ? .destination("qawlfasl") : nil
        }
        guard parts.isEmpty, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let tab = items.first { $0.name == "tab" }?.value ?? ""
        let q = items.first { $0.name == "q" }?.value ?? ""
        if tab == "qawlfasl", validID(q) { return .question(q) }
        return validID(tab) ? .destination(tab) : nil
    }

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 128 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
}

// MARK: - Live Activity: the answer being prepared, read aloud and ready (started only by the person's own action)

/// What the Lock Screen and the Dynamic Island show: while an answer is read aloud, while the audio or the answer is being
/// prepared (the person pressed a button and is waiting), and once the answer is ready. It carries the kind of question (its
/// public category) only while the audio plays or waits, never the question's words, and nothing of the person. A child's
/// question can be a private matter, so the Lock Screen does not carry it; a high-risk question carries not even its category.
/// Foundation only, so tests run it.
///
/// The card lives only on this device: the player and the requests are in the app, so nothing here is ever sent to a server
/// and no push updates it (see apple/LIVE_ACTIVITY.md).
struct TebyanListenState: Codable, Hashable {
    enum Phase: String, Codable {
        case playing, paused, finished
        /// The audio of an answer is being made (up to 90 s). `start` is when the person pressed the button, `duration` the longest wait.
        case preparingAudio
        /// The answer to a question is being made. Same fields; no category (nothing about the question is carried).
        case preparingAnswer
        /// The answer arrived while the person was away. A final state: it stays a few minutes, then goes.
        case answerReady
    }

    /// The question's public category («السلوك»); empty when none is shown.
    var category: String
    var english: Bool
    /// When the audio started, and how long it is (seconds). The system counts down on its own in between.
    /// For a card that is being prepared: when the wait began and the longest it can last.
    var start: Date
    var duration: Double
    /// The person's own button put the clip on pause, or it has run to its end.
    var phase: Phase
    /// Seconds into the clip when it is paused or finished (a playing card counts from `start`).
    var position: Double
    /// How many other moments wait behind this card («و1 غيرها»). Absent (nil) in a card written by an older build.
    var more: Int?

    init(category: String, english: Bool, start: Date, duration: Double, phase: Phase = .playing, position: Double = 0, more: Int? = nil) {
        self.category = category; self.english = english; self.start = start; self.duration = duration
        self.phase = phase; self.position = position; self.more = more
    }

    /// A card written by an older build has no phase: it was playing; one with no chip has none.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        category = try c.decode(String.self, forKey: .category)
        english = try c.decode(Bool.self, forKey: .english)
        start = try c.decode(Date.self, forKey: .start)
        duration = try c.decode(Double.self, forKey: .duration)
        phase = (try? c.decode(Phase.self, forKey: .phase)) ?? .playing
        position = (try? c.decode(Double.self, forKey: .position)) ?? 0
        more = try? c.decode(Int.self, forKey: .more)
    }
    private enum CodingKeys: String, CodingKey { case category, english, start, duration, phase, position, more }

    /// The category is shown only for an ordinary question, and only up to a short line.
    static func make(category: String, highRisk: Bool, english: Bool, start: Date, duration: Double,
                     phase: Phase = .playing, position: Double = 0) -> TebyanListenState {
        let c = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return TebyanListenState(category: highRisk ? "" : String(c.prefix(40)), english: english, start: start, duration: duration,
                                 phase: phase, position: position)
    }

    /// The longest the audio of an answer is awaited (the request's own limit), and the longest an answer is awaited (the request's own limit is 25 s).
    static let audioWait: TimeInterval = 90
    static let answerWait: TimeInterval = 30

    /// A card for a wait. Never a category for an answer being made (nothing of the question), and none for a high-risk question.
    static func preparing(_ phase: Phase, category: String = "", highRisk: Bool = false, english: Bool, since: Date) -> TebyanListenState {
        precondition(phase == .preparingAudio || phase == .preparingAnswer)
        let wait = phase == .preparingAudio ? audioWait : answerWait
        let c = phase == .preparingAudio ? category.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return TebyanListenState(category: highRisk ? "" : String(c.prefix(40)), english: english, start: since, duration: wait, phase: phase)
    }

    /// The answer came while the person was elsewhere.
    static func ready(english: Bool, at: Date) -> TebyanListenState {
        TebyanListenState(category: "", english: english, start: at, duration: answerWait, phase: .answerReady, position: answerWait)
    }

    var end: Date { start.addingTimeInterval(max(0, duration)) }

    var isPreparing: Bool { phase == .preparingAudio || phase == .preparingAnswer }

    /// A playing card needs audio of a known length that has not run out; a paused one needs a known length; a wait lasts until its
    /// longest time. A finished or ready card is not live: it only stays a while to say so.
    func isLive(at now: Date = Date()) -> Bool {
        guard duration > 0, duration.isFinite else { return false }
        switch phase {
        case .playing, .preparingAudio, .preparingAnswer: return now < end
        case .paused: return position < duration
        case .finished, .answerReady: return false
        }
    }

    /// Past this moment the system dims the card (the app moves it before: it ends it at once when playback stops). A playing
    /// card goes stale just after its clip ends; a wait just after its longest time; a paused one after a quarter of an hour (it then reads «افتح التطبيق للمتابعة» and the next launch ends it); a final one never.
    func staleDate(now: Date = Date()) -> Date? {
        switch phase {
        case .playing: return end.addingTimeInterval(15)
        case .preparingAudio, .preparingAnswer: return end.addingTimeInterval(10)
        case .paused: return now.addingTimeInterval(Self.pauseLimit)
        case .finished, .answerReady: return nil
        }
    }

    /// A paused card the app has not touched for this long is ended.
    static let pauseLimit: TimeInterval = 15 * 60
    /// The finished card stays this long so the person can ask a new question from it.
    static let finishedLinger: TimeInterval = 5 * 60
    /// «تقديم 15 ثانية».
    static let skip: TimeInterval = 15

    func fraction(at now: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        switch phase {
        case .playing: return min(1, max(0, now.timeIntervalSince(start) / duration))
        case .paused: return min(1, max(0, position / duration))
        case .finished: return 1
        case .preparingAudio, .preparingAnswer, .answerReady: return 0
        }
    }

    /// Seconds left, frozen for a paused card.
    func remaining(at now: Date = Date()) -> Double {
        switch phase {
        case .playing: return max(0, end.timeIntervalSince(now))
        case .paused: return max(0, duration - position)
        case .finished, .preparingAudio, .preparingAnswer, .answerReady: return 0
        }
    }

    /// What the card says. `isStale` is the system's own flag (the card was not refreshed in time).
    enum Mode: Equatable { case playing, paused, finished, stale, preparingAudio, preparingAnswer, answerReady }

    func mode(isStale: Bool, now: Date = Date()) -> Mode {
        switch phase {
        case .finished: return .finished
        case .answerReady: return isStale ? .stale : .answerReady
        // A clock reaching the expected end cannot confirm playback after interruption or process termination.
        // Only an explicit finished phase offers the completion action.
        case .playing: return (isStale || now >= end) ? .stale : .playing
        case .paused: return isStale ? .stale : .paused
        // A wait past its longest time is never «still preparing»: nobody told the card, so it asks the person to open the app.
        case .preparingAudio: return (isStale || now >= end) ? .stale : .preparingAudio
        case .preparingAnswer: return (isStale || now >= end) ? .stale : .preparingAnswer
        }
    }

    /// «3:07», Latin digits in both languages.
    static func clock(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.isFinite ? seconds : 0).rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Words (the widget draws them; tests read them)

    /// The card's title. The answer's own wait is «اسأل تبيان» (the screen it belongs to); everything of the read-aloud is «قول فصل».
    func title() -> String { english ? "Qawl Fasl" : "قول فصل" }

    func title(_ mode: Mode) -> String {
        switch mode {
        case .preparingAnswer, .answerReady: return english ? "Ask Tebyan" : "اسأل تبيان"
        default: return title()
        }
    }

    func line(_ mode: Mode) -> String {
        switch mode {
        case .playing: return english ? "The answer is being read" : "يُقرأ الجواب"
        case .paused: return english ? "Reading paused" : "القراءة متوقفة"
        case .finished: return english ? "Finished. Ask a new question" : "انتهى، اسأل سؤالاً جديداً"
        case .stale: return english ? "Open the app to continue" : "افتح التطبيق للمتابعة"
        case .preparingAudio: return english ? "Preparing the audio" : "جارٍ تجهيز الصوت"
        case .preparingAnswer: return english ? "Preparing your answer" : "جارٍ تجهيز الجواب"
        case .answerReady: return english ? "Your answer is ready" : "الجواب جاهز"
        }
    }

    func detail(_ mode: Mode) -> String {
        guard mode != .finished, mode != .stale, mode != .answerReady, mode != .preparingAnswer else { return english ? "Tebyan" : "تبيان" }
        return [category, english ? "Tebyan" : "تبيان"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// «و1 غيرها», or nil when nothing waits behind this card.
    func chip() -> String? {
        guard let n = more, n > 0 else { return nil }
        return english ? "+\(n) more" : "و\(n) غيرها"
    }

    /// One sentence for VoiceOver, for the whole card.
    func spoken(_ mode: Mode, now: Date = Date()) -> String {
        var parts = [title(mode), line(mode)]
        if mode == .playing || mode == .paused {
            let left = Self.clock(remaining(at: now))
            parts.append(english ? "\(left) left" : "المتبقي \(left)")
        }
        if let chip = chip() { parts.append(chip) }
        // The category is never spoken: nothing about the question reaches VoiceOver on a locked screen.
        return parts.filter { !$0.isEmpty }.joined(separator: english ? ". " : "، ")
    }
}
