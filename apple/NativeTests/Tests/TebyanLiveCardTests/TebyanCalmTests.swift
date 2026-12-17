import XCTest
@testable import TebyanLiveCard

/// The calm charter as Tebyan applies it, and the scenarios of section 10 of the plan (static for two hours, offline and old, relaunch from
/// memory, two moments at once, hide then a new event, two devices, the app fully closed). Pure: no ActivityKit, no network, no sound.
final class TebyanCalmTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Builders

    private func listen(_ phase: TebyanListenState.Phase = .playing, job: String = "j1", at: Date? = nil, position: Double = 0,
                        duration: Double = 90, finalAt: Date? = nil, started: Date? = nil) -> TebyanMoment {
        let when = at ?? t0
        let begin = started ?? when
        let state = TebyanListenState.make(category: "السلوك", highRisk: false, english: false, start: begin.addingTimeInterval(-position),
                                           duration: duration, phase: phase, position: position)
        return TebyanMoment(kind: .listen, job: job, state: state, startedAt: begin, finalAt: finalAt, touchedAt: when)
    }

    private func preparingAudio(job: String = "p1", since: Date? = nil) -> TebyanMoment {
        let at = since ?? t0
        return TebyanMoment(kind: .listen, job: job, state: .preparing(.preparingAudio, category: "السلوك", english: false, since: at),
                            startedAt: at, finalAt: nil, touchedAt: at)
    }

    private func preparingAnswer(job: String = "a1", since: Date? = nil) -> TebyanMoment {
        let at = since ?? t0
        return TebyanMoment(kind: .answer, job: job, state: .preparing(.preparingAnswer, english: false, since: at), startedAt: at, finalAt: nil, touchedAt: at)
    }

    private func ready(job: String = "a1", at: Date? = nil) -> TebyanMoment {
        let when = at ?? t0
        return TebyanMoment(kind: .answer, job: job, state: .ready(english: false, at: when), startedAt: when.addingTimeInterval(-10), finalAt: when, touchedAt: when)
    }

    private func decide(_ ms: [TebyanMoment], hide: LiveHideMemory = LiveHideMemory(), settings: LiveCalmSettings = LiveCalmSettings(),
                        now: Date, inactive: Bool = false) -> TebyanDecision {
        TebyanLiveHub.decide(moments: Dictionary(uniqueKeysWithValues: ms.map { ($0.kind, $0) }), hide: hide, settings: settings, now: now, appInactive: inactive)
    }

    // MARK: The state: the new phases, the words, what may be carried

    func testTheWaitsAreNamedInBothLanguagesAndCarryNothingOfTheQuestion() {
        let ar = TebyanListenState.preparing(.preparingAnswer, english: false, since: t0)
        let en = TebyanListenState.preparing(.preparingAnswer, english: true, since: t0)
        XCTAssertEqual(ar.line(.preparingAnswer), "جارٍ تجهيز الجواب")
        XCTAssertEqual(en.line(.preparingAnswer), "Preparing your answer")
        XCTAssertEqual(ar.title(.preparingAnswer), "اسأل تبيان")
        XCTAssertEqual(en.title(.preparingAnswer), "Ask Tebyan")
        XCTAssertEqual(ar.category, "", "an answer being made never names a category")
        XCTAssertEqual(ar.line(.answerReady), "الجواب جاهز")
        XCTAssertEqual(en.line(.answerReady), "Your answer is ready")
        let audio = TebyanListenState.preparing(.preparingAudio, category: "السلوك", english: false, since: t0)
        XCTAssertEqual(audio.line(.preparingAudio), "جارٍ تجهيز الصوت")
        XCTAssertEqual(audio.title(.preparingAudio), "قول فصل")
        XCTAssertEqual(audio.category, "السلوك")
        XCTAssertEqual(TebyanListenState.preparing(.preparingAudio, category: "السلوك", highRisk: true, english: false, since: t0).category, "")
        XCTAssertEqual(audio.detail(.preparingAudio), "السلوك · تبيان")
        XCTAssertEqual(ar.detail(.preparingAnswer), "تبيان")
    }

    func testTheKeysOfEveryPhaseAreTheAllowedOnes() throws {
        let allowed: Set<String> = ["category", "english", "start", "duration", "phase", "position", "more"]
        let phases: [TebyanListenState.Phase] = [.playing, .paused, .finished, .preparingAudio, .preparingAnswer, .answerReady]
        for phase in phases {
            var s = TebyanListenState(category: "السلوك", english: false, start: t0, duration: 90, phase: phase, position: 10, more: 1)
            let keys = Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]).keys)
            XCTAssertEqual(keys, allowed, "\(phase)")
            s.more = nil
            XCTAssertFalse(Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]).keys).contains("more"))
        }
    }

    func testACardFromAnOlderBuildStillDecodes() throws {
        // An app update over a running activity: the old payload has no phase and no chip.
        let json = #"{"category":"السلوك","english":false,"start":787000000,"duration":90}"#
        let s = try JSONDecoder().decode(TebyanListenState.self, from: Data(json.utf8))
        XCTAssertEqual(s.phase, .playing)
        XCTAssertNil(s.more)
        // A phase this build does not know reads as the older default instead of failing.
        let future = #"{"category":"","english":true,"start":787000000,"duration":10,"phase":"somethingNew"}"#
        XCTAssertEqual(try JSONDecoder().decode(TebyanListenState.self, from: Data(future.utf8)).phase, .playing)
    }

    func testTheChipWordsAndTheSpokenSentence() {
        var s = TebyanListenState.preparing(.preparingAudio, category: "السلوك", english: false, since: t0)
        XCTAssertNil(s.chip())
        s.more = 1
        XCTAssertEqual(s.chip(), "و1 غيرها")
        s.english = true
        XCTAssertEqual(s.chip(), "+1 more")
        XCTAssertEqual(s.spoken(.preparingAudio, now: t0), "Qawl Fasl. Preparing the audio. +1 more")
        s.english = false
        XCTAssertEqual(s.spoken(.preparingAudio, now: t0), "قول فصل، جارٍ تجهيز الصوت، و1 غيرها")
        XCTAssertFalse(s.spoken(.preparingAudio, now: t0).contains("السلوك"), "the category is never spoken")
    }

    // MARK: Rule 4 and 5: no card for a short wait, and the card ends in its time

    func testAShortWaitShowsNoCardAndALongOneDoes() {
        let m = preparingAnswer(since: t0)
        XCTAssertFalse(TebyanLiveHub.isVisible(m, now: t0.addingTimeInterval(5.9), appInactive: false))
        XCTAssertTrue(TebyanLiveHub.isVisible(m, now: t0.addingTimeInterval(6), appInactive: false))
        XCTAssertEqual(TebyanLiveHub.becomesVisible(m, now: t0), t0.addingTimeInterval(6))
        XCTAssertNil(TebyanLiveHub.becomesVisible(m, now: t0.addingTimeInterval(7)))
        XCTAssertNil(decide([m], now: t0.addingTimeInterval(2)).primary, "two seconds in: nothing on the Lock Screen")
        XCTAssertNotNil(decide([m], now: t0.addingTimeInterval(7)).primary)
    }

    func testLeavingTheAppDuringAWaitShowsTheCardAtOnce() {
        XCTAssertNotNil(decide([preparingAudio()], now: t0.addingTimeInterval(1), inactive: true).primary)
        XCTAssertNil(decide([preparingAudio()], now: t0.addingTimeInterval(1), inactive: false).primary)
    }

    /// Inside willResignActive `applicationState` still says active: the observer's own word must be enough to make the card.
    func testResignActiveAloneMakesTheCardEvenWhileTheSystemStillSaysActive() {
        let resignOnly = TebyanAppPresence.inactive(resigned: false, forced: true, systemActive: true)
        XCTAssertTrue(resignOnly)
        XCTAssertTrue(TebyanAppPresence.inactive(resigned: true, forced: false, systemActive: true), "stays away until didBecomeActive")
        XCTAssertFalse(TebyanAppPresence.inactive(resigned: false, forced: false, systemActive: true))
        XCTAssertTrue(TebyanAppPresence.inactive(resigned: false, forced: false, systemActive: false))
        XCTAssertNotNil(decide([preparingAudio()], now: t0.addingTimeInterval(1), inactive: resignOnly).primary, "leaving in the first second shows the card")
        XCTAssertNotNil(decide([preparingAnswer()], now: t0.addingTimeInterval(2), inactive: resignOnly).primary)
    }

    func testAWaitThatRanOutWithNobodyToSayItIsOver() {
        let m = preparingAudio()
        XCTAssertEqual(TebyanLiveHub.life(m, now: t0.addingTimeInterval(89)), .live)
        XCTAssertEqual(TebyanLiveHub.life(m, now: t0.addingTimeInterval(90)), .dismissed)
        XCTAssertEqual(decide([m], now: t0.addingTimeInterval(120), inactive: true).forget, [.listen])
        let a = preparingAnswer()
        XCTAssertEqual(TebyanLiveHub.life(a, now: t0.addingTimeInterval(30)), .dismissed)
    }

    func testAPausedClipLeftAloneIsOverAfterAQuarterOfAnHour() {
        let m = listen(.paused, at: t0, position: 40)
        XCTAssertEqual(TebyanLiveHub.life(m, now: t0.addingTimeInterval(14 * 60)), .live)
        XCTAssertEqual(TebyanLiveHub.life(m, now: t0.addingTimeInterval(15 * 60)), .dismissed)
    }

    func testAFinalStateLingersFiveMinutesThenGoes() {
        let m = ready(at: t0)
        if case .lingering(let at) = TebyanLiveHub.life(m, now: t0.addingTimeInterval(60)) { XCTAssertEqual(at, t0.addingTimeInterval(300)) } else { XCTFail("lingers") }
        XCTAssertEqual(TebyanLiveHub.life(m, now: t0.addingTimeInterval(301)), .dismissed)
        // A final time far in the future is a bad clock, not a card for ever.
        XCTAssertEqual(TebyanLiveHub.life(ready(at: t0.addingTimeInterval(3600)), now: t0), .dismissed)
    }

    // MARK: Rules 1 and 2: one card, a written order, a chip

    func testPlayingBeatsAWaitAndTheWaitIsTheChip() {
        let now = t0.addingTimeInterval(10)
        let d = decide([listen(.playing, at: t0, position: 5, started: t0), preparingAnswer(since: t0)], now: now)
        XCTAssertEqual(d.primary?.kind, .listen)
        XCTAssertEqual(d.content?.more, 1)
        XCTAssertEqual(d.content?.chip(), "و1 غيرها")
    }

    func testAFinalAnswerNeverTakesTheCardFromALiveClip() {
        let paused = listen(.paused, at: t0, position: 40)
        let d = decide([paused, ready(at: t0)], now: t0.addingTimeInterval(20))
        // The ready answer is final: it does not take the card from a live clip (it would only be a chip), and with nothing live it is the card.
        XCTAssertEqual(d.primary?.kind, .listen)
        let alone = decide([ready(at: t0)], now: t0.addingTimeInterval(20))
        XCTAssertEqual(alone.primary?.kind, .answer)
        XCTAssertNil(alone.content?.more)
    }

    func testTheOrderDoesNotDependOnTheInput() {
        let a = listen(.paused, at: t0, position: 10)
        let b = preparingAnswer(since: t0)
        let now = t0.addingTimeInterval(10)
        XCTAssertEqual(decide([a, b], now: now).primary?.eventKey, decide([b, a], now: now).primary?.eventKey)
        // A wait outranks a pause (it ends sooner), and the pause is the chip.
        let d = decide([a, b], now: now)
        XCTAssertEqual(d.primary?.kind, .answer)
        XCTAssertEqual(d.content?.more, 1)
    }

    func testAFinalCardNeverCountsInTheChipOfALiveOne() {
        let d = decide([listen(.playing, at: t0, position: 5, started: t0), ready(at: t0)], now: t0.addingTimeInterval(10))
        XCTAssertNil(d.content?.more)
    }

    // MARK: Rule 6: «Hide» is remembered, and a new event shows again

    func testHideThenANewEvent() {
        var hide = LiveHideMemory()
        let first = preparingAnswer(job: "a1")
        let now = t0.addingTimeInterval(10)
        XCTAssertNotNil(decide([first], hide: hide, now: now).primary)
        XCTAssertEqual(hide.hide(eventKey: first.eventKey, kind: "answer", now: now), .hidden)
        XCTAssertNil(decide([first], hide: hide, now: now).primary, "the hidden question shows no card again")
        // The next question is a new event.
        let second = preparingAnswer(job: "a2", since: t0)
        XCTAssertNotNil(decide([second], hide: hide, now: now).primary)
        // A hidden press hides its playing card too (same job), the next press shows.
        XCTAssertEqual(hide.hide(eventKey: "listen#p1", kind: "listen", now: now), .hidden)
        XCTAssertNil(decide([listen(.playing, job: "p1", at: t0, position: 5, started: t0)], hide: hide, now: now).primary)
        XCTAssertNotNil(decide([listen(.playing, job: "p2", at: t0, position: 5, started: t0)], hide: hide, now: now).primary)
    }

    func testTheThirdHideAsksOnceAndStopHoldsUntilSwitchedBackOn() {
        var hide = LiveHideMemory()
        var settings = LiveCalmSettings()
        XCTAssertEqual(hide.hide(eventKey: "answer#1", kind: "answer", now: t0), .hidden)
        XCTAssertEqual(hide.hide(eventKey: "answer#2", kind: "answer", now: t0), .hidden)
        XCTAssertEqual(hide.hide(eventKey: "answer#3", kind: "answer", now: t0), .askToStop(kind: "answer"))
        XCTAssertEqual(hide.hide(eventKey: "answer#4", kind: "answer", now: t0), .hidden, "never asked twice")
        hide.answerStop(kind: "answer", stop: true); settings.setCard("answer", on: false)
        let now = t0.addingTimeInterval(10)
        XCTAssertNil(decide([preparingAnswer(job: "a9")], hide: hide, settings: settings, now: now).primary)
        // The re-enable path (the settings page) brings it back.
        settings.setCard("answer", on: true); hide.resume(kind: "answer")
        XCTAssertNotNil(decide([preparingAnswer(job: "a9")], hide: hide, settings: settings, now: now).primary)
        // Switching one kind off leaves the other alone.
        settings.setCard("listen", on: false)
        XCTAssertNotNil(decide([preparingAnswer(job: "a9")], hide: hide, settings: settings, now: now).primary)
        XCTAssertNil(decide([listen(.playing, at: t0, position: 5, started: t0)], hide: hide, settings: settings, now: now).primary)
    }

    // MARK: Rules 3, 10, 11: no alert, no ordinary notification in its place

    func testNothingHereMakesASoundOrSendsANotification() {
        var settings = LiveCalmSettings()
        settings.quiet = LiveQuietHours(enabled: false)
        for kind in TebyanCardKind.allCases {
            XCTAssertEqual(TebyanCalm.alertVerdict(settings: settings, kind: kind, now: t0), .silent(.notDecisive))
            XCTAssertEqual(TebyanCalm.fallback(settings: settings, cardVisible: false, kind: kind, now: t0), .nothing)
            XCTAssertEqual(TebyanCalm.fallback(settings: settings, cardVisible: true, kind: kind, now: t0), .liveCard)
        }
    }

    // MARK: Rule 8: the permission question, once, at the first worthy moment

    func testThePermissionQuestionIsAskedOnceAndNeverAtLaunch() {
        var p = LivePermissionState()
        XCTAssertEqual(p.decide(worthyEvent: false, status: .notDetermined), .skip(.noWorthyEvent), "launch is not a worthy event")
        XCTAssertEqual(p.decide(worthyEvent: true, status: .allowed), .skip(.alreadyDecided), "a person who has cards is never asked")
        XCTAssertEqual(p.decide(worthyEvent: true, status: .notDetermined), .ask)
        p.recordAsked(now: t0)
        XCTAssertEqual(p.decide(worthyEvent: true, status: .notDetermined), .skip(.alreadyAsked))
    }

    // MARK: §10 scenarios

    /// Static for two hours: every state, judged two hours after it was written, shows no number and no frozen «0:00».
    func testStaticForTwoHoursNeverShowsAFrozenNumber() {
        let later = t0.addingTimeInterval(2 * 3600)
        let waits: [TebyanListenState] = [
            .preparing(.preparingAudio, category: "", english: false, since: t0), .preparing(.preparingAnswer, english: true, since: t0),
            TebyanListenState(category: "", english: false, start: t0, duration: 90, phase: .playing),
        ]
        for s in waits {
            let mode = s.mode(isStale: false, now: later)
            XCTAssertFalse(s.isLive(at: later), "\(s.phase)")
            XCTAssertTrue(mode == .stale || mode == .finished, "\(s.phase) is old or over, never still going: \(mode)")
            XCTAssertFalse(TebyanCardClock.hasNumber(mode), "no number is drawn for \(mode)")
            XCTAssertFalse(s.line(mode).contains("0:00"))
        }
        // A paused clip does not tick, but the card ends rather than staying two hours.
        XCTAssertEqual(TebyanLiveHub.life(listen(.paused, at: t0, position: 30), now: later), .dismissed)
        // Whatever each moment did, none of them is still a card two hours on.
        for m in [preparingAudio(), preparingAnswer(), listen(.playing, at: t0, position: 5, started: t0), ready(at: t0), listen(.finished, at: t0, position: 90, finalAt: t0)] {
            XCTAssertEqual(TebyanLiveHub.life(m, now: later), .dismissed, m.eventKey)
        }
    }

    /// Offline and old: the system says the card is stale; it asks the person to open the app and shows no number.
    func testOfflineAndStaleSaysOpenTheApp() {
        for phase in [TebyanListenState.Phase.preparingAudio, .preparingAnswer, .playing, .paused, .answerReady] {
            let s = TebyanListenState(category: "", english: false, start: t0, duration: 90, phase: phase, position: 10)
            XCTAssertEqual(s.mode(isStale: true, now: t0.addingTimeInterval(5)), .stale, "\(phase)")
        }
        let s = TebyanListenState.preparing(.preparingAudio, category: "", english: false, since: t0)
        XCTAssertEqual(s.line(.stale), "افتح التطبيق للمتابعة")
        XCTAssertEqual(LiveFreshness.display(staleDate: s.staleDate(), now: t0.addingTimeInterval(200)), .old)
        XCTAssertEqual(LiveFreshness.display(staleDate: s.staleDate(), now: t0.addingTimeInterval(60)), .fresh)
    }

    /// Relaunch from memory, with the REAL UserDefaults keys the app writes (a suite stands in for the standard defaults).
    func testRelaunchRemembersWhatWasHiddenAndSwitchedOff() throws {
        let suite = "tebyan.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LiveCalmStore(prefix: "tebyan.live", defaults: defaults)

        // A fresh install writes nothing just by reading: no key can be mistaken for a footprint.
        _ = store.load("hide", default: LiveHideMemory()); _ = store.load("settings", default: LiveCalmSettings())
        _ = store.load("metrics", default: LiveMetrics()); _ = store.load("permission", default: LivePermissionState())
        XCTAssertTrue(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("tebyan.live") }.isEmpty)

        var hide = LiveHideMemory(); var settings = LiveCalmSettings(); var metrics = LiveMetrics(); var permission = LivePermissionState()
        _ = hide.hide(eventKey: "answer#a1", kind: "answer", now: t0)
        settings.setCard("listen", on: false)
        metrics.record(.shown, kind: "answer", allowed: TebyanCalm.kinds)
        permission.recordAsked(now: t0)
        store.save(hide, "hide"); store.save(settings, "settings"); store.save(metrics, "metrics"); store.save(permission, "permission")
        XCTAssertEqual(Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("tebyan.live") }),
                       ["tebyan.live.calm.hide", "tebyan.live.calm.settings", "tebyan.live.calm.metrics", "tebyan.live.calm.permission"])

        // A new process: a new store over the same defaults.
        let again = LiveCalmStore(prefix: "tebyan.live", defaults: defaults)
        let hide2 = again.load("hide", default: LiveHideMemory()); let settings2 = again.load("settings", default: LiveCalmSettings())
        let now = t0.addingTimeInterval(10)
        XCTAssertNil(decide([preparingAnswer(job: "a1")], hide: hide2, settings: settings2, now: now).primary, "still hidden after the relaunch")
        XCTAssertNotNil(decide([preparingAnswer(job: "a2")], hide: hide2, settings: settings2, now: now).primary)
        XCTAssertNil(decide([listen(.playing, at: t0, position: 5, started: t0)], hide: hide2, settings: settings2, now: now).primary, "the switch is still off")
        XCTAssertEqual(again.load("metrics", default: LiveMetrics()).kinds["answer"]?.shown, 1)
        XCTAssertNotNil(again.load("permission", default: LivePermissionState()).askedAt)
    }

    /// The app fully closed: what a launch does to each card it finds.
    func testWhatALaunchDoesToTheCardsItFinds() {
        let playing = TebyanListenState(category: "", english: false, start: t0, duration: 90, phase: .playing)
        let waiting = TebyanListenState.preparing(.preparingAnswer, english: false, since: t0)
        let readyCard = TebyanListenState.ready(english: false, at: t0)
        let finished = TebyanListenState(category: "", english: false, start: t0, duration: 90, phase: .finished, position: 90)
        XCTAssertEqual(TebyanLaunchRule.action(for: playing, found: .live), .end)
        XCTAssertEqual(TebyanLaunchRule.action(for: waiting, found: .live), .end)
        XCTAssertEqual(TebyanLaunchRule.action(for: readyCard, found: .live), .end)
        XCTAssertEqual(TebyanLaunchRule.action(for: readyCard, found: .ended), .dismissNow, "its answer died with the process")
        XCTAssertEqual(TebyanLaunchRule.action(for: finished, found: .ended), .keep, "«اسأل سؤالاً جديداً» is still true")
    }

    /// Two devices: the card is made by the device in the person's hand from its own player and request; there is no server and no token,
    /// so nothing here can reach a second device. The decision takes only local moments, the person's local switches and the clock.
    func testTheCardCarriesNoTokenAccountOrRoute() throws {
        let keys = Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(TebyanListenState.preparing(.preparingAudio, category: "السلوك", english: false, since: t0))) as! [String: Any]).keys)
        for forbidden in ["token", "user", "account", "email", "id", "question", "answer", "text", "title"] { XCTAssertFalse(keys.contains(forbidden), forbidden) }
    }

    // MARK: How an answer's end turns the card

    func testTheEndOfAnAnswerDependsOnWhetherAnyoneWasLooking() {
        XCTAssertEqual(TebyanAnswerEnd.result(hadCard: false, appActive: false, succeeded: true), .nothing)
        XCTAssertEqual(TebyanAnswerEnd.result(hadCard: true, appActive: true, succeeded: true), .endNow, "in front of the screen it simply goes")
        XCTAssertEqual(TebyanAnswerEnd.result(hadCard: true, appActive: false, succeeded: true), .finalCard)
        XCTAssertEqual(TebyanAnswerEnd.result(hadCard: true, appActive: false, succeeded: false), .endNow, "a failure never leaves «جاهز»")
    }

    // MARK: Every string the Lock Screen can show (the privacy review reads this list)

    func testEveryLockScreenStringIsAFixedWordOrTheCategory() {
        let modes: [TebyanListenState.Mode] = [.playing, .paused, .finished, .stale, .preparingAudio, .preparingAnswer, .answerReady]
        for english in [false, true] {
            let s = TebyanListenState(category: "", english: english, start: t0, duration: 90, phase: .playing, position: 0, more: 2)
            for mode in modes {
                for text in [s.title(mode), s.line(mode), s.detail(mode), s.spoken(mode, now: t0)] {
                    XCTAssertFalse(text.isEmpty)
                    XCTAssertFalse(text.contains("0:00"), "never a frozen zero")
                }
                for action in TebyanCardAction.actions(for: mode) {
                    XCTAssertFalse(action.title(mode, english: english).isEmpty)
                }
            }
        }
        // No card of this app has a button that starts audio or pays: the only buttons are the five fixed ones.
        XCTAssertEqual(Set(modes.flatMap { TebyanCardAction.actions(for: $0) }.map { "\($0)" }), ["toggle", "skip", "ask", "open", "hide"])
        for mode in [TebyanListenState.Mode.preparingAudio, .preparingAnswer, .answerReady, .stale, .finished] {
            XCTAssertFalse(TebyanCardAction.actions(for: mode).contains(.toggle), "nothing is loaded in \(mode): no play button")
        }
    }

    func testTheSettingsPageWordsAndKinds() {
        XCTAssertEqual(TebyanCalm.kinds, ["listen", "answer"])
        XCTAssertEqual(TebyanCardWords.pageTitle(english: false), "شاشة القفل")
        for kind in TebyanCardKind.allCases {
            XCTAssertFalse(TebyanCardWords.kindTitle(kind, english: false).isEmpty)
            XCTAssertFalse(TebyanCardWords.kindDetail(kind, english: true).isEmpty)
            XCTAssertNotNil(LiveMetrics.cleanKind(kind.rawValue), "the kind is a static label the counters accept")
        }
    }

    func testTheCountersHoldOnlyCountsPerKind() {
        var m = LiveMetrics()
        XCTAssertTrue(m.record(.shown, kind: "listen", allowed: TebyanCalm.kinds))
        XCTAssertFalse(m.record(.shown, kind: "ahmad", allowed: TebyanCalm.kinds), "an unregistered word is refused")
        XCTAssertFalse(m.record(.shown, kind: "listen123", allowed: TebyanCalm.kinds))
        XCTAssertEqual(Set(m.export().kinds.map(\.kind)), ["listen"])
    }
}

final class TebyanMainSwitchTests: XCTestCase {
    func testBothKindsOffBecomeTheMainSwitchOffAndStayOff() throws {
        var settings = LiveCalmSettings()
        for kind in TebyanCalm.kinds { settings.setCard(kind, on: false) }
        let off = TebyanCalm.normalised(settings)
        XCTAssertTrue(off.allOff)
        var loaded = try JSONDecoder().decode(LiveCalmSettings.self, from: JSONEncoder().encode(off))
        for kind in TebyanCalm.kinds { XCTAssertFalse(loaded.cardAllowed(kind: kind)) }
        loaded.allOff = false
        for kind in TebyanCalm.kinds { XCTAssertTrue(loaded.cardAllowed(kind: kind)) }
    }
}
