import Foundation

/// What crosses to the wrist: a count of saved items with a fixed, non-personal label, and, while an answer is read aloud on
/// the iPhone, the player's state (phase, position, length, sleep timer). Never a question, an answer, a category or an account.
/// Compiled by the iPhone app, the watch app, the watch widgets and the unit tests, so both ends read the same rules.
struct TebyanWristReading {
    static let itemID = "tebyan-library"
    static let route = "mylibrary"
    static let playerID = "tebyan-player"
    static let sleepID = "tebyan-sleep"

    /// The read-aloud player on the iPhone, as the watch may know it.
    struct Player: Equatable {
        enum Phase: String { case preparing, playing, paused, finished }
        var phase: Phase
        /// Preparing: when the wait began. Otherwise: when this state was read.
        var since: Date
        var position: TimeInterval = 0
        var duration: TimeInterval = 0
        /// The sleep timer: the clip stops at this moment.
        var sleepAt: Date?

        var remaining: TimeInterval { max(duration - position, 0) }
    }

    static func snapshot(savedCount: Int, player: Player? = nil, readAt: Date, sentAt: Date, zone: TimeZone) -> WatchSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.startOfDay(for: sentAt)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 60 * 60)
        var items = [WatchItem(id: itemID, source: itemID, title: "تبيان", code: "saved", place: "",
                               start: start, end: end, symbol: "bookmark.fill", state: "ready", count: max(savedCount, 0))]
        if let p = player {
            // `count` carries the position in whole seconds, `code` the length: «d95».
            let from = min(p.since, sentAt)
            items.append(WatchItem(id: playerID, source: playerID, title: "", code: "d\(Int(max(p.duration, 0).rounded()))", place: "",
                                   start: from, end: max(end, from.addingTimeInterval(1)), symbol: "speaker.wave.2.fill",
                                   state: p.phase.rawValue, count: Int(max(p.position, 0).rounded())))
            if let at = p.sleepAt, at > sentAt {
                items.append(WatchItem(id: sleepID, source: sleepID, title: "", code: "", place: "",
                                       start: sentAt, end: at, symbol: "moon.zzz", state: "set", count: 0))
            }
        }
        return WatchSnapshot.make(readAt: readAt, sentAt: sentAt, zone: zone, term: "", weekend: false,
                                  all: items, badge: nil)
    }

    /// The watch's side: the player, if the iPhone has one going.
    static func player(in snapshot: WatchSnapshot?) -> Player? {
        guard let s = snapshot, let item = s.items.first(where: { $0.id == playerID }),
              let phase = Player.Phase(rawValue: item.state) else { return nil }
        let duration = TimeInterval(Int(item.code.dropFirst()) ?? 0)
        let sleep = s.items.first(where: { $0.id == sleepID })?.end
        return Player(phase: phase, since: item.start, position: TimeInterval(item.count), duration: duration, sleepAt: sleep)
    }

    /// The «تم» moment: the answer's audio became ready after a wait this long or longer.
    static let longWait: TimeInterval = 10

    /// An id for the one «تم» tap, or nil. Only the step from preparing to playing counts, and only after a long wait.
    static func readyAfterWait(before: Player?, after: Player?, now: Date) -> String? {
        guard let b = before, b.phase == .preparing, let a = after, a.phase == .playing,
              now.timeIntervalSince(b.since) >= longWait else { return nil }
        return "ready.\(Int(b.since.timeIntervalSince1970))"
    }
}

/// The buttons the watch sends. The iPhone does only these, and only to a clip that is already loaded.
enum TebyanWristCommand: Equatable {
    case toggle
    case skip(seconds: Int)
    /// Stop after this many minutes; 0 turns the timer off.
    case sleep(minutes: Int)

    static let key = "tebyan.command"
    static let valueKey = "tebyan.value"
    /// The sleep timer's choices on the watch.
    static let sleepChoices = [0, 5, 10, 15, 30]

    var message: [String: Any] {
        switch self {
        case .toggle: return [Self.key: "toggle"]
        case .skip(let s): return [Self.key: "skip", Self.valueKey: s]
        case .sleep(let m): return [Self.key: "sleep", Self.valueKey: m]
        }
    }

    static func from(_ message: [String: Any]) -> TebyanWristCommand? {
        guard let name = message[key] as? String else { return nil }
        let value = message[valueKey] as? Int ?? 0
        switch name {
        case "toggle": return .toggle
        case "skip": return (-60...60).contains(value) && value != 0 ? .skip(seconds: value) : nil
        case "sleep": return sleepChoices.contains(value) ? .sleep(minutes: value) : nil
        default: return nil
        }
    }
}
