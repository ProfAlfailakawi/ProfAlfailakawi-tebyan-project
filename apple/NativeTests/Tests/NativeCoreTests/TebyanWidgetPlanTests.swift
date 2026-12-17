import XCTest
@testable import TebyanLogic

/// What each widget shows: no two show the same question, the lists turn by day, and a category that is gone falls back.
final class TebyanWidgetPlanTests: XCTestCase {
    private func q(_ id: String, _ category: String) -> TebyanDaily { TebyanDaily(id: id, question: "س " + id, summary: "ج", category: category) }
    private var briefing: TebyanBriefing {
        TebyanBriefing(updatedAt: Date(), items: [q("1", "أ"), q("2", "أ"), q("3", "ب"), q("4", "ب"), q("5", "ج"), q("6", "د")], english: false)
    }
    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(n) * 86_400) }

    func testTheWidgetsNeverShowTheSameQuestion() {
        for d in 0..<30 {
            for step in 0..<6 {
                let today = briefing.item(on: day(d), calendar: calendar)!
                let stepped = briefing.item(on: day(d), offset: step, calendar: calendar)!
                let others = briefing.others(on: day(d), step: step, calendar: calendar)
                XCTAssertEqual(others.count, 3)
                XCTAssertEqual(Set(others.map(\.id)).count, 3)
                XCTAssertFalse(others.map(\.id).contains(today.id))
                XCTAssertFalse(others.map(\.id).contains(stepped.id))
                XCTAssertFalse(others.prefix(2).map(\.category).contains(today.category))
                XCTAssertNotEqual(others[0].category, others[1].category)
                XCTAssertNotEqual(briefing.topic(nil, on: day(d), step: step, calendar: calendar).item, stepped)
            }
            let auto = briefing.topic(nil, on: day(d), calendar: calendar)
            XCTAssertNotEqual(auto.item, briefing.item(on: day(d), calendar: calendar))
            XCTAssertFalse(briefing.others(on: day(d), calendar: calendar).prefix(2).contains(auto.item!))
        }
    }

    func testAChosenCategoryIsKeptAndAGoneOneFallsBack() {
        for d in 0..<14 {
            let t = briefing.topic("ب", on: day(d), calendar: calendar)
            XCTAssertEqual(t.item?.category, "ب")
            XCTAssertFalse(t.missing)
            XCTAssertNotEqual(t.item, briefing.item(on: day(d), calendar: calendar))
        }
        let gone = briefing.topic("ز", on: day(0), calendar: calendar)
        XCTAssertTrue(gone.missing)
        XCTAssertNotNil(gone.item)
    }

    func testSmallAndEmptyLibraries() {
        let one = TebyanBriefing(updatedAt: Date(), items: [q("1", "أ")], english: false)
        XCTAssertEqual(one.others(on: day(0), calendar: calendar).map(\.id), ["1"], "only today's is eligible")
        XCTAssertEqual(one.topic(nil, on: day(0), calendar: calendar).item?.id, "1")
        let none = TebyanBriefing(updatedAt: Date(), items: [], english: false)
        XCTAssertTrue(none.others(on: day(0), calendar: calendar).isEmpty)
        XCTAssertNil(none.topic("أ", on: day(0), calendar: calendar).item)
        XCTAssertEqual(briefing.categories, ["أ", "ب", "ج", "د"])
    }
}

/// Sensitive public answers stay in the app but never reach a widget or the Lock Screen.
final class TebyanWidgetExclusionTests: XCTestCase {
    func testSensitiveAnswersAreLeftOutById() throws {
        let ids = ["q-1", "q-2", "q-3", "q-11", "q-14", "q-15", "q-38", "q-49", "q-50"]
        let list = ids.map { id in
            QawlQuestion(raw: .object(["id": .string(id), "question": .string("س " + id), "quickSummary": .string("ج"),
                                       "isDailyPick": .bool(true)]))
        }
        let b = try XCTUnwrap(TebyanBriefing.make(from: list, english: false))
        XCTAssertEqual(b.items.map(\.id), ["q-1", "q-50"])
    }
}
