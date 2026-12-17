import Foundation

// MARK: - The cards, as the calm charter wants them (pure: no ActivityKit, no UI, no sound, no network)
//
// Two kinds of moment can be the person's one card in Tebyan:
//   `listen`  a clip of an answer: its audio being made, then read aloud, paused, finished;
//   `answer`  an answer being made for a question the person asked, then ready.
// Both start with the person's own button, and both live in the app, so nothing here is sent to a server. `LivePriorityEngine`
// picks the one that gets the card; the other is only the number in the chip («و1 غيرها»). The rules of its life come from the
// kit (`LiveLifetime`, `LiveHideMemory`, `LiveCalmSettings`). This file only says how Tebyan uses them, so tests run it.
// The kit files it uses (`LiveKitCalm`, `LiveKitCalmState`) are compiled next to it in the app and in the tests.

/// What can feed the card. The raw value is the static kind label that the person's switches and the counters use (never an id).
enum TebyanCardKind: String, CaseIterable, Equatable {
    case listen, answer

    /// The written order of charter section 6.11 for the user: the reading first, then the waiting for an answer.
    var rank: Int {
        switch self {
        case .listen: return 1
        case .answer: return 2
        }
    }

    /// The SF Symbol of the app's card for this kind (system symbols only: no logo).
    var symbol: String {
        switch self {
        case .listen: return "waveform"
        case .answer: return "sparkles"
        }
    }

    /// The kind a state belongs to.
    static func of(_ phase: TebyanListenState.Phase) -> TebyanCardKind {
        switch phase {
        case .playing, .paused, .finished, .preparingAudio: return .listen
        case .preparingAnswer, .answerReady: return .answer
        }
    }
}

/// The charter's constants for this app, in one place so the tests and the settings page read the same numbers.
enum TebyanCalm {
    /// The kinds this app registers with the kit (`LiveMetrics.record(... allowed:)`, the settings page). Fixed labels only.
    static let kinds: Set<String> = Set(TebyanCardKind.allCases.map(\.rawValue))
    /// How long a final state (the clip ended, the answer is ready) stays on the Lock Screen (rule 5). The kit allows up to 30 minutes.
    static let policy = LiveLifetimePolicy(finalLinger: TebyanListenState.finishedLinger, hideNumberAfterStale: 30 * 60)
    /// A wait shorter than this shows no card at all: nobody needs a Lock Screen banner for a few seconds of waiting in front of
    /// the screen (rule 4). The card also shows at once when the person leaves the app while the wait goes on.
    static let showAfter: TimeInterval = 6

    /// Every kind off one by one is the same as the main switch off: say it that way, and keep nothing switched off behind it,
    /// so switching on again brings the cards back.
    static func normalised(_ settings: LiveCalmSettings) -> LiveCalmSettings {
        guard !settings.allOff, kinds.allSatisfy({ settings.disabledCards.contains($0) }) else { return settings }
        var out = settings
        out.disabledCards.subtract(kinds)
        out.allOff = true
        return out
    }

    /// No moment here is decisive: the app can only update a card while it runs, and nothing that comes from the app deserves a sound
    /// of its own (rule 3). So there is never an alert, quiet hours have nothing to silence, and the page for the person's switches
    /// has no alert or quiet-hours section.
    static func alertVerdict(settings: LiveCalmSettings, kind: TebyanCardKind, now: Date, calendar: Calendar = .current) -> LiveAlertVerdict {
        LiveAlertPolicy.verdict(decisive: false, kindAlertsOn: settings.alertsAllowed(kind: kind.rawValue), quiet: settings.quiet,
                                now: now, calendar: calendar)
    }
    /// Rules 10 and 11: Tebyan sends no ordinary notification for either kind, so when no card shows there is nothing in its place.
    static func fallback(settings: LiveCalmSettings, cardVisible: Bool, kind: TebyanCardKind, now: Date) -> LiveDelivery {
        settings.fallback.delivery(cardVisible: cardVisible, alreadyNotified: false,
                                   verdict: alertVerdict(settings: settings, kind: kind, now: now))
    }
}

// MARK: - The moments that could be the card

/// One moment, as the controller keeps it.
struct TebyanMoment: Equatable {
    var kind: TebyanCardKind
    /// Names this one press or question. A hidden job stays hidden; the next press or question is a new job (rule 6).
    var job: String
    var state: TebyanListenState
    /// When the person's action began (the grace before a wait shows a card counts from here).
    var startedAt: Date
    /// When the moment reached its final state, if it did.
    var finalAt: Date?
    /// When the moment last changed (a pause counts from here: a clip left on pause is not a card for ever).
    var touchedAt: Date

    var eventKey: String { kind.rawValue + "#" + job }
    var isFinal: Bool { state.phase == .finished || state.phase == .answerReady }
}

struct TebyanDecision: Equatable {
    /// The moment that gets the card, and the content to show (its state with the chip applied).
    var primary: TebyanMoment?
    var content: TebyanListenState?
    /// What the lifetime rules say about the primary: live, stale, lingering (a final state on screen) or dismissed.
    var life: LiveLifetime.State?
    /// Kinds whose moment is over (dismissed by the lifetime rules) and must be forgotten by the controller.
    var forget: [TebyanCardKind]
}

enum TebyanLiveHub {
    /// A wait shows a card only after `TebyanCalm.showAfter`, or at once when the person is already leaving; anything else shows at once.
    static func isVisible(_ m: TebyanMoment, now: Date, appInactive: Bool) -> Bool {
        guard m.state.isPreparing else { return true }
        return appInactive || now.timeIntervalSince(m.startedAt) >= TebyanCalm.showAfter
    }

    /// The date at which a wait that is not visible yet becomes visible (the controller wakes then), nil when it already is or cannot be.
    static func becomesVisible(_ m: TebyanMoment, now: Date) -> Date? {
        guard m.state.isPreparing else { return nil }
        let at = m.startedAt.addingTimeInterval(TebyanCalm.showAfter)
        return at > now ? at : nil
    }

    /// The lifetime of one moment (rules 5 and 13). A wait or a clip that ran out with nobody to say so is over; a final state lingers.
    static func life(_ m: TebyanMoment, now: Date) -> LiveLifetime.State {
        let s = m.state
        if m.isFinal {
            return LiveLifetime.state(isFinal: true, finalAt: m.finalAt, staleDate: nil, now: now, policy: TebyanCalm.policy)
        }
        if !s.isLive(at: now) { return .dismissed }
        // A clip left on pause is not a card for ever: after a quarter of an hour of nobody touching it, it is over.
        if s.phase == .paused { return now >= m.touchedAt.addingTimeInterval(TebyanListenState.pauseLimit) ? .dismissed : .live }
        return LiveLifetime.state(isFinal: false, finalAt: nil, staleDate: s.staleDate(now: now), now: now, policy: TebyanCalm.policy)
    }

    static func candidate(_ m: TebyanMoment) -> LiveCandidate {
        let s = m.state
        let priority: LivePriorityClass
        switch s.phase {
        case .playing: priority = .endsSoonest          // it ends on its own, soon
        case .answerReady: priority = .needsYou         // the person should come and read it
        case .paused, .finished, .preparingAudio, .preparingAnswer: priority = .followOnly
        }
        let endsAt: Date? = (s.phase == .playing || s.isPreparing) ? s.end : nil
        // Each kind has its own key (one live card per key); `LivePriorityEngine` then picks one of them, and its `others` is the chip.
        return LiveCandidate(key: m.kind.rawValue, kind: m.kind.rawValue, priority: priority, endsAt: endsAt, rank: m.kind.rank,
                             tiebreak: m.job, eventKey: m.eventKey)
    }

    /// Picks the one card (rules 1 and 2). Moments that are over, hidden or switched off drop out; waits that are not visible yet do
    /// not count (not even in the chip).
    static func decide(moments: [TebyanCardKind: TebyanMoment], hide: LiveHideMemory, settings: LiveCalmSettings,
                       now: Date, appInactive: Bool) -> TebyanDecision {
        var alive: [TebyanMoment] = []
        var forget: [TebyanCardKind] = []
        for (kind, m) in moments {
            if life(m, now: now) == .dismissed { forget.append(kind); continue }
            if isVisible(m, now: now, appInactive: appInactive) { alive.append(m) }
        }
        // A final state is not the card's news once something live is going on: it neither takes the card nor counts in the chip.
        if alive.contains(where: { !$0.isFinal }) { alive = alive.filter { !$0.isFinal } }
        let byKey = Dictionary(uniqueKeysWithValues: alive.map { ($0.kind.rawValue, $0) })
        let pick = LivePriorityEngine.pick(alive.map(candidate), hide: hide, settings: settings)
        guard let primary = pick.primary.flatMap({ byKey[$0.key] }) else {
            return TebyanDecision(primary: nil, content: nil, life: nil, forget: forget.sorted { $0.rawValue < $1.rawValue })
        }
        var content = primary.state
        content.more = pick.othersCount > 0 ? pick.othersCount : nil
        return TebyanDecision(primary: primary, content: content, life: life(primary, now: now),
                              forget: forget.sorted { $0.rawValue < $1.rawValue })
    }
}

// MARK: - A card found at launch (the app was closed or killed)

enum TebyanLaunchRule {
    enum Found: Equatable { case live, ended }
    enum Action: Equatable { case end, dismissNow, keep }

    /// Nothing can be playing, waiting or answering in a process that has just started, so a live card is a killed run's and goes.
    /// A card that already ended is left to the system, except «الجواب جاهز»: its answer lived in the process that died, so a card
    /// that still says it is ready would lie.
    static func action(for state: TebyanListenState, found: Found) -> Action {
        switch found {
        case .live: return .end
        case .ended: return state.phase == .answerReady ? .dismissNow : .keep
        }
    }
}

/// What the answer's end does to the card: it goes at once when the person is looking at the screen anyway, and stays as a final
/// «الجواب جاهز» only when they went away while it was being made.
enum TebyanAnswerEnd {
    enum Result: Equatable { case endNow, finalCard, nothing }

    static func result(hadCard: Bool, appActive: Bool, succeeded: Bool) -> Result {
        guard hadCard else { return .nothing }
        return succeeded && !appActive ? .finalCard : .endNow
    }
}

/// The words of the settings page and of its row (kept apart so a test can read every one).
enum TebyanCardWords {
    static func pageTitle(english en: Bool) -> String { en ? "Lock Screen" : "شاشة القفل" }
    static func kindTitle(_ kind: TebyanCardKind, english en: Bool) -> String {
        switch kind {
        case .listen: return en ? "Reading an answer aloud" : "قراءة الجواب بصوت"
        case .answer: return en ? "Waiting for an answer" : "انتظار الجواب"
        }
    }
    static func kindDetail(_ kind: TebyanCardKind, english en: Bool) -> String {
        switch kind {
        case .listen: return en ? "While the audio is made, and while it is read" : "أثناء تجهيز الصوت وأثناء القراءة"
        case .answer: return en ? "If you leave the app while your answer is made" : "إن غادرتَ التطبيق وجوابك قيد التجهيز"
        }
    }
}

/// Is the app away? `applicationState` still reads active inside willResignActive, so the resign observer says so itself.
enum TebyanAppPresence {
    static func inactive(resigned: Bool, forced: Bool, systemActive: Bool) -> Bool { resigned || forced || !systemActive }
}
