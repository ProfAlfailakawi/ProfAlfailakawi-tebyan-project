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

    /// The question for a given day: the list turns once a day, in order.
    func item(on date: Date, calendar: Calendar = .current) -> TebyanDaily? {
        guard !items.isEmpty else { return nil }
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return items[((day % items.count) + items.count) % items.count]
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

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 128 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
}
