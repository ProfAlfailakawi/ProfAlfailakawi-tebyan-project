import Foundation

/// The only personalized value sent to the wrist: a count of saved items and a fixed, non-personal label.
struct TebyanWristReading {
    static let itemID = "tebyan-library"
    static let route = "mylibrary"

    static func snapshot(savedCount: Int, readAt: Date, sentAt: Date, zone: TimeZone) -> WatchSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.startOfDay(for: sentAt)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 60 * 60)
        let item = WatchItem(id: itemID, source: itemID, title: "تبيان", code: "saved", place: "",
                             start: start, end: end, symbol: "bookmark.fill", state: "ready", count: max(savedCount, 0))
        return WatchSnapshot.make(readAt: readAt, sentAt: sentAt, zone: zone, term: "", weekend: false,
                                  all: [item], badge: nil)
    }
}
