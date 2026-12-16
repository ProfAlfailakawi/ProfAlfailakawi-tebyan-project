import XCTest
@testable import TebyanLogic

/// The Live Activity of the read-aloud button: what the Lock Screen may carry, and when the card is alive.
final class TebyanLiveStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testOrdinaryQuestionShowsOnlyItsCategory() {
        let s = TebyanListenState.make(category: " السلوك ", highRisk: false, english: false, start: t0, duration: 90)
        XCTAssertEqual(s.category, "السلوك")
        let keys = Set((try! JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]).keys)
        XCTAssertEqual(keys, ["category", "english", "start", "duration", "phase", "position"], "no question text, no id, nothing of the person")
    }

    func testHighRiskQuestionCarriesNothingAtAll() {
        XCTAssertEqual(TebyanListenState.make(category: "السلوك", highRisk: true, english: true, start: t0, duration: 90).category, "")
    }

    func testCategoryIsKeptShort() {
        let s = TebyanListenState.make(category: String(repeating: "ع", count: 200), highRisk: false, english: false, start: t0, duration: 10)
        XCTAssertEqual(s.category.count, 40)
    }

    func testAliveOnlyForAudioOfKnownLengthThatHasNotEnded() {
        let s = TebyanListenState.make(category: "", highRisk: false, english: false, start: t0, duration: 90)
        XCTAssertTrue(s.isLive(at: t0.addingTimeInterval(89)))
        XCTAssertFalse(s.isLive(at: t0.addingTimeInterval(90)))
        XCTAssertFalse(TebyanListenState.make(category: "", highRisk: false, english: false, start: t0, duration: 0).isLive(at: t0))
        XCTAssertFalse(TebyanListenState.make(category: "", highRisk: false, english: false, start: t0, duration: .infinity).isLive(at: t0))
    }

    func testStaleJustAfterTheEndAndProgressIsClamped() {
        let s = TebyanListenState.make(category: "", highRisk: false, english: false, start: t0, duration: 100)
        XCTAssertEqual(s.end, t0.addingTimeInterval(100))
        XCTAssertEqual(s.staleDate(), t0.addingTimeInterval(115))
        XCTAssertEqual(s.fraction(at: t0.addingTimeInterval(25)), 0.25, accuracy: 0.0001)
        XCTAssertEqual(s.fraction(at: t0.addingTimeInterval(-5)), 0)
        XCTAssertEqual(s.fraction(at: t0.addingTimeInterval(500)), 1)
    }

    func testResumedAudioKeepsItsOrigin() {
        // Started 30 s into the clip: the origin lies 30 s in the past, so the remaining time stays honest.
        let now = t0
        let s = TebyanListenState.make(category: "", highRisk: false, english: false, start: now.addingTimeInterval(-30), duration: 100)
        XCTAssertEqual(s.end, now.addingTimeInterval(70))
    }

    // MARK: Pause, skip, the end, and an old card

    private func state(_ phase: TebyanListenState.Phase = .playing, position: Double = 0, duration: Double = 100,
                       english: Bool = false, category: String = "السلوك") -> TebyanListenState {
        TebyanListenState.make(category: category, highRisk: false, english: english, start: t0.addingTimeInterval(-position), duration: duration,
                               phase: phase, position: position)
    }

    func testPausedCardIsFrozenAndLiveUntilTheEnd() {
        let s = state(.paused, position: 40)
        XCTAssertTrue(s.isLive(at: t0.addingTimeInterval(9_999)), "the wall clock does not end a paused clip")
        XCTAssertEqual(s.remaining(at: t0.addingTimeInterval(9_999)), 60, accuracy: 0.001)
        XCTAssertEqual(s.fraction(at: t0.addingTimeInterval(9_999)), 0.4, accuracy: 0.0001)
        XCTAssertEqual(s.staleDate(now: t0), t0.addingTimeInterval(TebyanListenState.pauseLimit))
        XCTAssertFalse(state(.paused, position: 100).isLive())
    }

    func testFinishedCardIsNotLiveNeverStaleAndFull() {
        let s = state(.finished, position: 100)
        XCTAssertFalse(s.isLive(at: t0))
        XCTAssertNil(s.staleDate())
        XCTAssertEqual(s.fraction(), 1)
        XCTAssertEqual(s.remaining(), 0)
    }

    func testModeFollowsThePhaseAndThePlayerThatCouldNotSayItEnded() {
        XCTAssertEqual(state().mode(isStale: false, now: t0.addingTimeInterval(10)), .playing)
        XCTAssertEqual(state(.paused, position: 10).mode(isStale: false, now: t0), .paused)
        XCTAssertEqual(state(.finished, position: 100).mode(isStale: false, now: t0), .finished)
        // The clock alone cannot confirm completion if the app was killed or playback was interrupted.
        XCTAssertEqual(state().mode(isStale: true, now: t0.addingTimeInterval(200)), .stale)
        XCTAssertEqual(state().mode(isStale: false, now: t0.addingTimeInterval(100)), .stale, "never a frozen 0:00")
        XCTAssertEqual(state().mode(isStale: true, now: t0.addingTimeInterval(10)), .stale)
        XCTAssertEqual(state(.finished, position: 100).mode(isStale: true, now: t0.addingTimeInterval(200)), .finished)
        XCTAssertEqual(state(.paused, position: 10).mode(isStale: true, now: t0), .stale)
    }

    func testTheWordsOfEachModeInBothLanguages() {
        let ar = state(), en = state(english: true)
        XCTAssertEqual(ar.line(.finished), "انتهى، اسأل سؤالاً جديداً")
        XCTAssertEqual(en.line(.finished), "Finished. Ask a new question")
        XCTAssertEqual(ar.line(.paused), "القراءة متوقفة")
        XCTAssertEqual(en.line(.stale), "Open the app to continue")
        XCTAssertFalse(ar.line(.finished).contains("0:00"))
    }

    func testOneSpokenSentenceCarriesTheStateAndTheTimeLeft() {
        let ar = state(.paused, position: 40)
        XCTAssertEqual(ar.spoken(.paused, now: t0), "قول فصل، القراءة متوقفة، المتبقي 1:00")
        let en = state(.paused, position: 40, english: true)
        XCTAssertEqual(en.spoken(.paused, now: t0), "Qawl Fasl. Reading paused. 1:00 left")
        XCTAssertEqual(state(.finished, position: 100).spoken(.finished, now: t0), "قول فصل، انتهى، اسأل سؤالاً جديداً")
    }

    func testClockIsLatinMinutesAndHours() {
        XCTAssertEqual(TebyanListenState.clock(0), "0:00")
        XCTAssertEqual(TebyanListenState.clock(59.2), "1:00")
        XCTAssertEqual(TebyanListenState.clock(3725), "1:02:05")
        XCTAssertEqual(TebyanListenState.clock(-3), "0:00")
        XCTAssertEqual(TebyanListenState.clock(.nan), "0:00")
    }

    func testTheCardNeverCarriesTheQuestionOrAnythingOfThePerson() throws {
        for phase in [TebyanListenState.Phase.playing, .paused, .finished] {
            let keys = Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(state(phase, position: 10))) as! [String: Any]).keys)
            XCTAssertTrue(keys.isSubset(of: ["category", "english", "start", "duration", "phase", "position"]))
        }
        // A high-risk question: not even its category, in any phase or sentence.
        let risky = TebyanListenState.make(category: "السلوك", highRisk: true, english: false, start: t0, duration: 50, phase: .paused, position: 5)
        XCTAssertEqual(risky.category, "")
        XCTAssertFalse(risky.spoken(.paused, now: t0).contains("السلوك"))
        XCTAssertFalse(state(.playing, position: 5).spoken(.playing, now: t0).contains("السلوك"), "the category is never spoken, locked or not")
        XCTAssertFalse(risky.detail(.paused).contains("السلوك"))
    }

    // MARK: The contract with a card written by another build (one JSON file, read here and by tests/live-activity-tebyan.test.ts)

    private func fixture() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("tebyan-live-contract.json")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    func testContractFixtureDecodesAndAnOlderCardWasPlaying() throws {
        let fx = try fixture()
        let decoder = JSONDecoder()
        for name in ["playing", "paused", "finished", "legacyPlaying", "preparingAudio", "preparingAnswer", "answerReady", "playingWithChip"] {
            let data = try JSONSerialization.data(withJSONObject: fx[name]!)
            let s = try decoder.decode(TebyanListenState.self, from: data)
            XCTAssertEqual(s.phase.rawValue, (fx[name] as! [String: Any])["phase"] as? String ?? "playing", name)
        }
        let legacy = try decoder.decode(TebyanListenState.self, from: JSONSerialization.data(withJSONObject: fx["legacyPlaying"]!))
        XCTAssertEqual(legacy.position, 0)
        let allowed = Set(fx["allowedKeys"] as! [String])
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        XCTAssertEqual(Set(encoded.keys), allowed.subtracting(Set(fx["optionalKeys"] as! [String])), "adding or renaming a field breaks this on purpose: update the fixture and the widget together")
        // The chip is the only optional key, and it round-trips.
        let chip = try decoder.decode(TebyanListenState.self, from: JSONSerialization.data(withJSONObject: fx["playingWithChip"]!))
        XCTAssertEqual(chip.more, 1)
        XCTAssertEqual(Set((try JSONSerialization.jsonObject(with: JSONEncoder().encode(chip)) as! [String: Any]).keys), allowed)
    }
}
