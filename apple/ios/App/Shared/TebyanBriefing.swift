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

// MARK: - Live Activity: the answer being read aloud (started only by the person's own button)

/// What the Lock Screen and the Dynamic Island show while an answer is read aloud: the kind of question (its public category),
/// never the question's words, and nothing of the person. A child's question can be a private matter, so the Lock Screen
/// does not carry it; a high-risk question carries not even its category. Foundation only, so tests run it.
struct TebyanListenState: Codable, Hashable {
    /// The question's public category («السلوك»); empty when none is shown.
    var category: String
    var english: Bool
    /// When the audio started, and how long it is (seconds). The system counts down on its own in between.
    var start: Date
    var duration: Double

    /// The category is shown only for an ordinary question, and only up to a short line.
    static func make(category: String, highRisk: Bool, english: Bool, start: Date, duration: Double) -> TebyanListenState {
        let c = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return TebyanListenState(category: highRisk ? "" : String(c.prefix(40)), english: english, start: start, duration: duration)
    }

    var end: Date { start.addingTimeInterval(max(0, duration)) }

    /// Only audio of a known length that has not run out starts a card.
    func isLive(at now: Date = Date()) -> Bool { duration > 0 && duration.isFinite && now < end }

    /// The system dims the card shortly after the clip ends (the app ends it at once when playback stops).
    var staleDate: Date { end.addingTimeInterval(15) }

    func fraction(at now: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / duration))
    }
}
