import XCTest
@testable import TebyanLogic

private func rec(_ id: String, _ question: String, summary: String = "ملخص", category: String = "السلوك", risk: String = "", keywords: [String] = []) -> [String: TJSON] {
    ["id": .string(id), "question": .string(question), "quickSummary": .string(summary), "category": .string(category),
     "riskLevel": .string(risk), "keywords": .array(keywords.map { .string($0) })]
}
private func q(_ id: String, _ question: String, summary: String = "ملخص", risk: String = "", keywords: [String] = []) -> QawlQuestion {
    QawlQuestion(raw: .object(rec(id, question, summary: summary, risk: risk, keywords: keywords)))
}
private func saved(_ fields: [String: TJSON], index: Int) -> TebyanLogic.LibraryItem {
    var o = fields; o["type"] = .string("qawlfasl")
    return TebyanLogic.LibraryItem(index: index, raw: .object(o))
}

final class TebyanSystemIndexTests: XCTestCase {
    func testPublicIndexSkipsSensitiveIncompleteAndUnsafeIDs() {
        let list = [q("b", "سؤال ب"), q("a", "سؤال أ"), q("h", "حساس", risk: "high"), q("e", "بلا ملخص", summary: ""), q("bad id", "معرّف غير آمن")]
        let cards = TSystemIndex.publicAnswers(list, excluding: [])
        XCTAssertEqual(cards.map(\.id), ["a", "b"])
        XCTAssertTrue(cards.allSatisfy { !$0.saved })
        XCTAssertTrue(cards[0].keywords.contains("قول فصل"))
    }

    func testSavedAnswersAreIndexedOnceAndLeftOutOfThePublicList() {
        let items = [saved(rec("a", "سؤال أ"), index: 0), saved(rec("a", "سؤال أ"), index: 1),
                     TebyanLogic.LibraryItem(index: 2, raw: .object(["type": .string("oracle"), "question": .string("سؤالي الخاص"), "content": .string("جواب")]))]
        let mine = TSystemIndex.saved(items, library: [])
        XCTAssertEqual(mine.map(\.id), ["a"])
        XCTAssertTrue(mine[0].saved)
        XCTAssertTrue(mine[0].keywords.contains("مكتبتي"))
        // The person's own AI question is never a Spotlight entry.
        XCTAssertFalse(mine.contains { $0.question == "سؤالي الخاص" })
        let rest = TSystemIndex.publicAnswers([q("a", "سؤال أ"), q("b", "سؤال ب")], excluding: Set(mine.map(\.id)))
        XCTAssertEqual(rest.map(\.id), ["b"])
    }

    func testSavedCardWithoutItsTextIsCompletedFromTheLibrary() {
        let thin = saved(["id": .string("z")], index: 0)
        XCTAssertEqual(TSystemIndex.saved([thin], library: [q("z", "سؤال ز")]).map(\.question), ["سؤال ز"])
        XCTAssertTrue(TSystemIndex.saved([thin], library: []).isEmpty)
        XCTAssertTrue(TSystemIndex.saved([saved(rec("s", "حساس", risk: "high"), index: 0)], library: []).isEmpty)
    }

    func testCatalogPutsSavedFirstThenLibraryEachOnce() {
        let cat = TSystemIndex.catalog(library: [q("a", "أ"), q("b", "ب"), q("c", "ج")], items: [saved(rec("c", "ج"), index: 0)])
        XCTAssertEqual(cat.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(cat.map(\.saved), [true, false, false])
    }

    func testMatchingFollowsThePageOrderAndFoldsArabic() {
        let cards = [q("1", "كيف أتعامل مع العناد", keywords: []), q("2", "سؤال آخر", keywords: ["عناد الطفل"])].map { TSystemIndex.card($0, saved: false) }
        XCTAssertEqual(TSystemIndex.matching(cards, term: "العناد").map(\.id), ["1"])
        XCTAssertEqual(TSystemIndex.matching(cards, term: "عناد").map(\.id), ["1", "2"])
        XCTAssertEqual(TSystemIndex.matching(cards, term: "  ").count, 2)
    }

    func testSectionsMapToTheShellDestinations() {
        XCTAssertEqual(TShortcutSection.allCases.map(\.destination), ["qawlfasl", "mylibrary", "ask", "discover"])
        // Shortcuts open shell destinations (ShellModel.open): «قول فصل» is native, the other three are web pages in the shell.
        XCTAssertEqual(TShortcutSection.allCases.filter { TScreen.screen(for: $0.destination) != nil }.map(\.destination), ["qawlfasl"])
    }
}

final class TebyanAskContinuityTests: XCTestCase {
    func testEmptyDraftOffersNothing() {
        XCTAssertNil(TAskContinuity.draft(text: "   \n", persona: "parent"))
    }

    func testDraftIsTrimmedCappedAndPersonaChecked() {
        let d = TAskContinuity.draft(text: "  ولدي لا ينام  ", persona: "parent")
        XCTAssertEqual(d, .init(text: "ولدي لا ينام", persona: "parent"))
        XCTAssertEqual(TAskContinuity.draft(text: "سؤال", persona: "hacker")?.persona, TAskContinuity.defaultPersona)
        XCTAssertEqual(TAskContinuity.draft(text: String(repeating: "س", count: 5000), persona: "expert")?.text.count, TAskContinuity.limit)
    }

    func testRoundTripThroughUserInfo() {
        let d = TAskContinuity.Draft(text: "كيف أبدأ؟", persona: "expert")
        let info: [AnyHashable: Any] = TAskContinuity.userInfo(d).reduce(into: [:]) { $0[$1.key] = $1.value }
        XCTAssertEqual(TAskContinuity.draft(from: info), d)
    }

    func testForeignOrMalformedPayloadsNameNothing() {
        XCTAssertNil(TAskContinuity.draft(from: nil))
        XCTAssertNil(TAskContinuity.draft(from: ["draft": "x"]))
        XCTAssertNil(TAskContinuity.draft(from: ["v": 2, "draft": "x"]))
        XCTAssertNil(TAskContinuity.draft(from: ["v": 1, "draft": 5]))
        XCTAssertEqual(TAskContinuity.activityType(bundleID: "com.x"), "com.x.ask")
    }
}

final class TebyanDailyCursorTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private let items = ["a", "b", "c"].map { TebyanDaily(id: $0, question: $0, summary: "", category: "") }

    func testOffsetStepsAlongTheSameList() {
        let b = TebyanBriefing(updatedAt: Date(), items: items, english: false)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let base = b.item(on: now, calendar: cal)!
        let next = b.item(on: now, offset: 1, calendar: cal)!
        let i = items.firstIndex(of: base)!
        XCTAssertEqual(next, items[(i + 1) % 3])
        XCTAssertEqual(b.item(on: now, offset: 3, calendar: cal), base)
    }

    func testCursorAdvancesWrapsAndResetsOnANewDay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var c = TebyanDailyCursor(day: 0, offset: 0).advanced(now: now, count: 3, calendar: cal)
        XCTAssertEqual(c.offset(on: now, calendar: cal), 1)
        c = c.advanced(now: now, count: 3, calendar: cal).advanced(now: now, count: 3, calendar: cal)
        XCTAssertEqual(c.offset(on: now, calendar: cal), 0)
        let tomorrow = now.addingTimeInterval(86_400)
        XCTAssertEqual(c.advanced(now: now, count: 3, calendar: cal).offset(on: tomorrow, calendar: cal), 0)
        XCTAssertEqual(c.advanced(now: tomorrow, count: 3, calendar: cal).offset(on: tomorrow, calendar: cal), 1)
        XCTAssertEqual(TebyanDailyCursor(day: 0, offset: 0).advanced(now: now, count: 0, calendar: cal).offset, 0)
    }
}
