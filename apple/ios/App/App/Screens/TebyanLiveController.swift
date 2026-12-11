#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

// MARK: - The read-aloud Live Activity's life: start, update, finish, end (the iPhone app only)
//
// The player is in the app, so the card is driven from the app and nowhere else: no server, no push, no App Group.
// The shared rules (one live card, stale is live, a finished card is not ended again, orphans, a swipe, the system switch)
// are LiveActivityKit's (apple/LiveActivityKit); this file only says what Tebyan puts on the card and when.

@available(iOS 16.2, *)
@MainActor
final class TebyanLiveController: LiveHost {
    typealias Attributes = TebyanLiveAttributes
    static let shared = TebyanLiveController()

    /// One card at a time, whatever the clip.
    private let key = "listen"
    /// The clip being read now, and the clip whose card the person hid (a swipe counts too). A new clip is a new id.
    private var clip = UUID().uuidString
    private var hiddenClip: String?
    private var pauseTimer: Task<Void, Never>?
    private var launched = false

    /// Nothing leaves the device: no token is registered anywhere, so the paths are never used. (The system still hands the
    /// kit an update token for the card; nobody sends it on.)
    private lazy var coordinator = LiveCoordinator(
        host: self,
        paths: LivePaths(register: "", unregister: "", prefix: "tebyan.listen"),
        transport: LiveTransport(baseURL: KitConfig.current.baseURL))

    // MARK: LiveHost

    func liveKey(_ attributes: TebyanLiveAttributes) -> String { key }
    func registration(_ activity: Activity<TebyanLiveAttributes>, token: String) -> [String: String]? { nil }
    func startRegistration(token: String) -> [String: String]? { nil }
    func dismissedByPerson(key: String) { hiddenClip = clip }

    // MARK: Launch

    func launch() {
        guard !launched else { return }
        launched = true
        coordinator.start()
        // Nothing can be playing in a process that has just started, so a card still alive is a killed run's. A card that
        // already ended (a finished one still waiting out its minutes) is left to the system.
        for activity in coordinator.activities where activity.activityState == .active || activity.activityState == .stale {
            coordinator.end(activity)
        }
    }

    // MARK: A clip's card

    func begin() {
        clip = UUID().uuidString
        hiddenClip = nil
        pauseTimer?.cancel(); pauseTimer = nil
    }

    private var hidden: Bool { LiveHide.isHidden(key: clip, stored: hiddenClip) }

    private func live() -> [Activity<TebyanLiveAttributes>] {
        coordinator.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    /// Starts the card or updates it in place (playing, paused, a skip).
    func show(_ state: TebyanListenState) {
        launch()
        pauseTimer?.cancel(); pauseTimer = nil
        guard !hidden, state.isLive(), coordinator.enabled else { if !hidden { end() }; return }
        let content = ActivityContent(state: state, staleDate: state.staleDate())
        let running = live()
        if let current = running.first(where: { $0.activityState == .active }) ?? running.first {
            for extra in running where extra.id != current.id { coordinator.end(extra) }
            coordinator.update(current, content: content)
        } else {
            // The finished card of the clip before goes before this clip's card appears.
            for old in coordinator.activities where old.activityState == .ended { Task { await old.end(nil, dismissalPolicy: .immediate) } }
            coordinator.request(TebyanLiveAttributes(), content: content)
        }
        if state.phase == .paused { armPauseTimer() }
    }

    /// The clip ran out: «انتهى، اسأل سؤالاً جديداً» for a few minutes, then the system removes it.
    func finish(_ state: TebyanListenState) {
        pauseTimer?.cancel(); pauseTimer = nil
        guard !hidden, coordinator.enabled else { end(); return }
        let running = live()
        guard let current = running.first(where: { $0.activityState == .active }) ?? running.first else { return }
        for extra in running where extra.id != current.id { coordinator.end(extra) }
        coordinator.end(current, final: state, linger: TebyanListenState.finishedLinger)
    }

    /// Playback stopped for good (the person's stop, leaving the answer, a call, a failure): the card goes at once.
    func end() {
        pauseTimer?.cancel(); pauseTimer = nil
        for activity in live() { coordinator.end(activity) }
    }

    /// «إخفاء»: this clip shows no card any more; the clip itself is not touched.
    func hide() {
        hiddenClip = clip
        end()
        // A finished card waiting out its minutes goes too: hiding it is the person's own choice.
        for old in coordinator.activities where old.activityState == .ended { Task { await old.end(nil, dismissalPolicy: .immediate) } }
    }

    /// A clip left on pause is not a reason to keep a card on the Lock Screen for ever.
    private func armPauseTimer() {
        let mine = clip
        pauseTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(TebyanListenState.pauseLimit * 1_000_000_000))
            guard !Task.isCancelled, let self, self.clip == mine else { return }
            self.end()
        }
    }
}
#endif
