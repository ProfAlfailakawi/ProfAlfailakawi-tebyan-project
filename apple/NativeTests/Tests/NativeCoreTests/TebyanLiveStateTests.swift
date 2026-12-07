import XCTest
@testable import TebyanLogic

/// The Live Activity of the read-aloud button: what the Lock Screen may carry, and when the card is alive.
final class TebyanLiveStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testOrdinaryQuestionShowsOnlyItsCategory() {
        let s = TebyanListenState.make(category: " السلوك ", highRisk: false, english: false, start: t0, duration: 90)
        XCTAssertEqual(s.category, "السلوك")
        let keys = Set((try! JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]).keys)
        XCTAssertEqual(keys, ["category", "english", "start", "duration"], "no question text, no id, nothing of the person")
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
        XCTAssertEqual(s.staleDate, t0.addingTimeInterval(115))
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
}
