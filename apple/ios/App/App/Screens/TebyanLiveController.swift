#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import UIKit
import Foundation

// MARK: - The Live Activity's life: wait, read, finish, end (the iPhone app only)
//
// The player and the requests are in the app, so the card is driven from the app and nowhere else: no server, no push, no App Group.
// The shared rules (one live card, stale is live, a final card is not ended again, orphans, a swipe, the system switch) are
// LiveActivityKit's; the calm charter's rules (one card and a chip, hide remembered, lifetime, switches) are the kit's too, applied by
// `TebyanLiveHub` (pure, tested). This file only says what Tebyan puts on the card and when.
//
// Two kinds of moment can be the card (`TebyanCardKind`): a clip being made, read, paused or finished (`listen`), and an answer
// being made or ready (`answer`). Each is one entry in `moments`; `apply()` asks the hub which one is the card and brings the one
// Live Activity in line with it. Nothing starts by itself: every moment begins with the person's own button.

@available(iOS 16.2, *)
@MainActor
final class TebyanLiveController: LiveHost {
    typealias Attributes = TebyanLiveAttributes
    static let shared = TebyanLiveController()

    /// One card at a time, whatever the moment.
    private let key = "listen"
    private var moments: [TebyanCardKind: TebyanMoment] = [:]
    /// The moment whose card is on screen now (what a swipe hides).
    private var displayed: (key: String, kind: TebyanCardKind)?
    /// Jobs already counted as «shown» (one count per press or question).
    private var counted: Set<String> = []
    /// Set by willResignActive, cleared by didBecomeActive: the app is leaving or gone, whatever `applicationState` still says.
    private var resigned = false
    private var wake: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var launched = false
    private var calm: TebyanCalmStore { TebyanCalmStore.shared }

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
    /// A swipe: the moment on screen is hidden (this press or question only, remembered).
    func dismissedByPerson(key: String) { hideDisplayed() }

    // MARK: Launch

    func launch() {
        guard !launched else { return }
        launched = true
        coordinator.start()
        if calm.settings.allOff { coordinator.endAll() }
        // Nothing can be playing, waiting or answering in a process that has just started, so a card still alive is a killed run's.
        // A card that already ended (a finished one waiting out its minutes) is left to the system, except «الجواب جاهز»: its answer
        // lived in the process that died.
        for activity in coordinator.activities where activity.activityState != .dismissed {
            let found: TebyanLaunchRule.Found = (activity.activityState == .active || activity.activityState == .stale) ? .live : .ended
            switch TebyanLaunchRule.action(for: activity.content.state, found: found) {
            case .end: coordinator.end(activity)
            case .dismissNow: Task { await activity.end(nil, dismissalPolicy: .immediate) }
            case .keep: break
            }
        }
        let nc = NotificationCenter.default
        // The person leaving the app while something is being made is the moment a card helps: show it at once, then keep it right.
        // `applicationState` still reads `.active` inside willResignActive (it changes only by didEnterBackground), so the observer says
        // "inactive" itself instead of reading it, and never asks for a card once in the background (the system refuses that).
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resigned = true; self?.apply(forceInactive: true) }
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.becameActive() }
        })
    }

    /// The person is back in front of the app: «الجواب جاهز» has done its job and goes, the one-time questions that fell due while the app
    /// was away are shown now, and the card is brought in line with what is still going on.
    private func becameActive() {
        resigned = false
        if moments[.answer]?.state.phase == .answerReady { moments[.answer] = nil }
        for activity in coordinator.activities where activity.content.state.phase == .answerReady {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        apply()
        TebyanCalmStore.shared.presentNext()
    }

    // MARK: A clip's card (the read-aloud button)

    /// The person pressed «استمع للجواب» and the audio is being made: a wait of up to 90 s. A card shows only if it lasts or they leave.
    func prepareAudio(category: String, highRisk: Bool) {
        launch()
        let now = Date()
        let state = TebyanListenState.preparing(.preparingAudio, category: category, highRisk: highRisk, english: KitConfig.english, since: now)
        moments[.listen] = TebyanMoment(kind: .listen, job: UUID().uuidString, state: state, startedAt: now, finalAt: nil, touchedAt: now)
        apply()
    }

    /// The wait is over without a clip (failed, cancelled): its card goes.
    func endPreparation() {
        guard moments[.listen]?.state.phase == .preparingAudio else { return }
        moments[.listen] = nil
        apply()
    }

    /// A clip is about to play. The press that made the audio keeps its job (so a «إخفاء» during the wait covers the clip too); a clip
    /// that was already made, or one after another clip, is a new job: the person's earlier «إخفاء» does not apply to it.
    func begin() {
        if moments[.listen]?.state.phase != .preparingAudio { moments[.listen] = nil }
    }

    /// Starts the card or updates it in place (playing, paused, a skip).
    func show(_ state: TebyanListenState) {
        launch()
        let now = Date()
        let existing = moments[.listen]
        moments[.listen] = TebyanMoment(kind: .listen, job: existing?.job ?? UUID().uuidString, state: state,
                                        startedAt: existing?.startedAt ?? now, finalAt: nil, touchedAt: now)
        apply()
    }

    /// The clip ran out: «انتهى، اسأل سؤالاً جديداً» for a few minutes, then the system removes it.
    func finish(_ state: TebyanListenState) {
        guard let existing = moments[.listen] else { return }
        let now = Date()
        moments[.listen] = TebyanMoment(kind: .listen, job: existing.job, state: state, startedAt: existing.startedAt, finalAt: now, touchedAt: now)
        apply()
    }

    /// Playback stopped for good (the person's stop, leaving the answer, a call, a failure): the card goes at once.
    func end() {
        guard moments[.listen] != nil else { return }
        moments[.listen] = nil
        apply()
    }

    // MARK: An answer's card (the question the person asked)

    /// The person asked a question and the answer is being made (up to 30 s).
    func answerStarted() {
        launch()
        let now = Date()
        let state = TebyanListenState.preparing(.preparingAnswer, english: KitConfig.english, since: now)
        moments[.answer] = TebyanMoment(kind: .answer, job: UUID().uuidString, state: state, startedAt: now, finalAt: nil, touchedAt: now)
        apply()
    }

    /// The request is over. A card that was on screen turns into «الجواب جاهز» only if the person went away; in front of the screen,
    /// or on a failure, it simply goes.
    func answerEnded(success: Bool) {
        guard let m = moments[.answer], m.state.isPreparing else { return }
        let hadCard = displayed?.key == m.eventKey
        let active = !TebyanAppPresence.inactive(resigned: resigned, forced: false, systemActive: UIApplication.shared.applicationState == .active)
        switch TebyanAnswerEnd.result(hadCard: hadCard, appActive: active, succeeded: success) {
        case .nothing, .endNow:
            moments[.answer] = nil
        case .finalCard:
            let now = Date()
            moments[.answer] = TebyanMoment(kind: .answer, job: m.job, state: .ready(english: KitConfig.english, at: now), startedAt: m.startedAt,
                                            finalAt: now, touchedAt: now)
        }
        apply()
    }

    // MARK: «إخفاء»

    /// «إخفاء» on the card: this press or question shows no card any more; the clip or the request itself is not touched.
    func hide() { hideDisplayed(endFinalCards: true) }

    private func hideDisplayed(endFinalCards: Bool = false) {
        guard let shown = displayed else { return }
        calm.hidden(eventKey: shown.key, kind: shown.kind)
        displayed = nil
        apply()
        if endFinalCards {
            // A final card waiting out its minutes goes too: hiding it is the person's own choice.
            for old in coordinator.activities where old.activityState == .ended { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    /// The person changed a switch or answered a question: bring the card in line with it.
    func refresh() { apply() }

    // MARK: Bringing the one Live Activity in line with the moments

    private func live() -> [Activity<TebyanLiveAttributes>] {
        coordinator.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    private func apply(forceInactive: Bool = false) {
        wake?.cancel(); wake = nil
        let now = Date()
        let inactive = TebyanAppPresence.inactive(resigned: resigned, forced: forceInactive, systemActive: UIApplication.shared.applicationState == .active)
        let decision = TebyanLiveHub.decide(moments: moments, hide: calm.hide, settings: calm.settings, now: now, appInactive: inactive)
        for kind in decision.forget { moments[kind] = nil }
        let running = live()

        guard let primary = decision.primary, let content = decision.content else {
            // Nothing is the card (nothing running, all hidden, or switched off): every live card goes. A final card keeps its minutes.
            for activity in running { coordinator.end(activity) }
            // The main switch off takes a finished card's last minutes too.
            if calm.settings.allOff { coordinator.endAll() }
            displayed = nil
            scheduleWake(now: now, inactive: inactive)
            return
        }

        guard coordinator.enabled else {
            // Live Activities are off in Settings: the first time a moment that deserves a card happens, the person is asked once.
            if !primary.isFinal { calm.noteWorthyMoment(activitiesEnabled: false) }
            displayed = nil
            scheduleWake(now: now, inactive: inactive)
            return
        }

        switch decision.life {
        case .lingering(let dismissAt):
            // A final state. A card that is on screen becomes the final one and stays its minutes; none is ever created for it.
            guard let current = running.first(where: { $0.activityState == .active }) ?? running.first else { break }
            for extra in running where extra.id != current.id { coordinator.end(extra) }
            coordinator.end(current, final: content, linger: max(1, dismissAt.timeIntervalSince(now)))
            displayed = (primary.eventKey, primary.kind)
        case .live, .stale, .none:
            let activityContent = ActivityContent(state: content, staleDate: primary.state.phase == .paused
                                                  ? primary.touchedAt.addingTimeInterval(TebyanListenState.pauseLimit) : content.staleDate(now: now))
            if let current = running.first(where: { $0.activityState == .active }) ?? running.first {
                for extra in running where extra.id != current.id { coordinator.end(extra) }
                coordinator.update(current, content: activityContent)
            } else {
                // The final card of the moment before goes before this one's card appears.
                for old in coordinator.activities where old.activityState == .ended { Task { await old.end(nil, dismissalPolicy: .immediate) } }
                coordinator.request(TebyanLiveAttributes(), content: activityContent)
                // A refused request (the system says no, for instance from the background) is no card: nothing is shown or counted.
                guard !live().isEmpty else { displayed = nil; scheduleWake(now: now, inactive: inactive); return }
            }
            displayed = (primary.eventKey, primary.kind)
            if counted.insert(primary.eventKey).inserted { calm.record(.shown, kind: primary.kind) }
        case .dismissed:
            for activity in running { coordinator.end(activity) }
            displayed = nil
        }
        scheduleWake(now: now, inactive: inactive)
    }

    /// The next moment the app must look again: a wait that becomes visible, the end of a wait or a clip, a pause that has gone on too long,
    /// the end of a final card's minutes. A timer cannot run while the app is suspended; the next launch or foreground ends what is over.
    private func scheduleWake(now: Date, inactive: Bool) {
        var at: [Date] = []
        for m in moments.values {
            if let v = TebyanLiveHub.becomesVisible(m, now: now) { at.append(v) }
            switch m.state.phase {
            case .playing, .preparingAudio, .preparingAnswer: at.append(m.state.end.addingTimeInterval(0.5))
            case .paused: at.append(m.touchedAt.addingTimeInterval(TebyanListenState.pauseLimit))
            case .finished, .answerReady: if let f = m.finalAt { at.append(f.addingTimeInterval(TebyanCalm.policy.linger + 1)) }
            }
        }
        guard let next = at.filter({ $0 > now }).min() else { return }
        let seconds = max(0.2, next.timeIntervalSince(now))
        wake = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.apply()
        }
    }
}
#endif
