import XCTest
@testable import TebyanLogic

private func q(_ id: String, _ question: String, category: String = "", main: String = "", keywords: [String] = [], extra: [String: TJSON] = [:]) -> QawlQuestion {
    var o: [String: TJSON] = ["id": .string(id), "question": .string(question), "category": .string(category), "mainCategory": .string(main),
                              "keywords": .array(keywords.map { .string($0) })]
    for (k, v) in extra { o[k] = v }
    return QawlQuestion(raw: .object(o))
}

final class TextTests: XCTestCase {
    func testArabicFolding() {
        XCTAssertEqual(TText.normalizeForMatch("أَيْنَ الله؟"), TText.normalizeForMatch("اين الله"))
        XCTAssertEqual(TText.normalizeForMatch("إساءة"), TText.normalizeForMatch("اساءه"))
    }
    func testExplainSeedIsAKnownPrefix() {
        XCTAssertEqual(TText.explainSeed(english: false), "اشرح لي ببساطة:")
        XCTAssertEqual(TText.explainSeed(english: true), "Explain simply:")
        // If the seed reaches Qawl Fasl search, the page's own rule strips it, as it does on the web.
        XCTAssertEqual(TText.normalizeSearchText(TText.explainSeed(english: false) + " التنمر"), "التنمر")
    }
    func testSearchTextStripsPrefixAndDuplicates() {
        XCTAssertEqual(TText.normalizeSearchText("أريد فهماً واضحاً لهذا الموضوع: التنمر"), "التنمر")
        XCTAssertEqual(TText.normalizeSearchText("ولدي عنيد ولدي عنيد"), "ولدي عنيد")
    }
    func testIsolateWrapsMixedText() {
        let s = TText.isolate("abc")
        XCTAssertTrue(s.hasPrefix("\u{2068}") && s.hasSuffix("\u{2069}"))
    }
}

final class ModelsTests: XCTestCase {
    func testLenientDecode() throws {
        let data = #"{"questions":[{"id":"a","question":"س","quickAnswer":{"sayThis":"قل"},"reviewStatus":{"educational":"approved"},"createdAt":5}, {"id":"b"}],"demo":true}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(QawlLibraryPayload.self, from: data)
        XCTAssertEqual(p.questions.count, 2)
        XCTAssertEqual(p.questions[0].sayThis, "قل")
        XCTAssertTrue(p.questions[0].hasReviewData)
        XCTAssertFalse(p.questions[1].hasReviewData)
        XCTAssertTrue(p.demo)
    }
    func testGarbagePayloadIsEmptyNotACrash() throws {
        let p = try JSONDecoder().decode(QawlLibraryPayload.self, from: "{}".data(using: .utf8)!)
        XCTAssertTrue(p.questions.isEmpty)
    }
    func testRoundTripKeepsTheRecord() throws {
        let one = q("x", "سؤال", extra: ["custom": .string("keep")])
        let data = try JSONEncoder().encode(one)
        let back = try JSONDecoder().decode(QawlQuestion.self, from: data)
        XCTAssertEqual(back.raw["custom"].text, "keep")
    }
    func testWebURLOnlyHttp() {
        XCTAssertNil(QawlQuestion.webURL("javascript:alert(1)"))
        XCTAssertNotNil(QawlQuestion.webURL("https://example.com/a"))
    }
    func testLibraryItemKinds() {
        let items = LibraryPayload(items: [.string("نص"), .object(["type": .string("oracle"), "question": .string("س"), "content": .string("ج")])]).list
        XCTAssertEqual(items[0].cardType, "text"); XCTAssertEqual(items[0].type, "item")
        XCTAssertEqual(items[1].title, "س"); XCTAssertEqual(items[1].content, "ج")
        XCTAssertNotEqual(items[0].id, items[1].id)
    }
    func testLibraryQuestionNeedsFullRecord() {
        let thin = LibraryItem(index: 0, raw: .object(["type": .string("qawlfasl"), "id": .string("a")]))
        XCTAssertNil(thin.question)
        let full = LibraryItem(index: 0, raw: .object(["type": .string("qawlfasl"), "id": .string("a"), "question": .string("س"), "quickSummary": .string("م")]))
        XCTAssertNotNil(full.question)
    }
}

final class CategoryTests: XCTestCase {
    func testStandardNineAndExtras() {
        let all = TCategories.all(for: [q("1", "س", category: "باب جديد")])
        XCTAssertEqual(all.count, 10)
        XCTAssertEqual(all.last?.title, "باب جديد")
    }
    func testFilterByTitleOrId() {
        let a = q("1", "س", category: "التعلم والمدرسة"), b = q("2", "ص", category: "x", extra: ["categorySlug": .string("behavior")])
        XCTAssertEqual(TCategories.questions(in: "education", from: [a, b]).map(\.id), ["1"])
        XCTAssertEqual(TCategories.questions(in: "behavior", from: [a, b]).map(\.id), ["2"])
    }
}

final class TrustTests: XCTestCase {
    func testNoReviewDataIsNeutralAndDefaultReviewer() {
        let t = TTrustLogic.trust(q("1", "س"))
        XCTAssertEqual(t.badge, .published); XCTAssertEqual(t.reviewers, [TTrust.defaultReviewer])
    }
    func testApprovedNeedsAllThree() {
        let two = q("1", "س", extra: ["reviewStatus": .object(["educational": .string("approved"), "religious": .string("approved"), "sources": .string("draft")])])
        XCTAssertEqual(TTrustLogic.trust(two).badge, .inReview)
        let three = q("1", "س", extra: ["reviewStatus": .object(["educational": .string("approved"), "religious": .string("published"), "sources": .string("verified")])])
        XCTAssertEqual(TTrustLogic.trust(three).badge, .approved)
    }
    func testCitationFromReligiousReference() {
        XCTAssertEqual(TTrustLogic.citation("قال تعالى (سورة البقرة: 255)"), "القرآن الكريم — سورة البقرة، الآية 255")
        XCTAssertTrue(TTrustLogic.citation("رواه البخاري في صحيحه")?.hasPrefix("الحديث الشريف") == true)
        XCTAssertNil(TTrustLogic.citation("كلام عام"))
    }
    func testAudience() {
        XCTAssertEqual(TTrustLogic.audience(["0-3"]), .child)
        XCTAssertEqual(TTrustLogic.audience(["19-30", "كبار"]), .adult)
        XCTAssertEqual(TTrustLogic.audience([]), .child)
    }
    func testAgeLine() {
        XCTAssertEqual(TTrustLogic.ageLine(["7-9", "10-12"], english: false), "7 إلى 9، 10 إلى 12 سنوات")
        XCTAssertEqual(TTrustLogic.ageLine(["7-9"], english: true), "7 to 9 years")
    }
    func testReviewDateUsesLatinDigits() {
        let d = Date(timeIntervalSince1970: 1_700_000_000)
        let s = TTrustLogic.reviewDate(d, english: false, now: d)
        XCTAssertFalse(s.contains(where: { "٠١٢٣٤٥٦٧٨٩".contains($0) }), s)
    }
}

final class SearchTests: XCTestCase {
    let lib = [q("1", "أين الله؟", keywords: ["الله"]), q("2", "كيف أعلّم طفلي الادخار", category: "المال والاستهلاك", keywords: ["مال"]), q("3", "التنمر", keywords: ["أذى"])]
    func testToleratesHamzaAndPunctuation() { XCTAssertEqual(TSearch.firstMatch(lib, term: "اين الله")?.id, "1") }
    func testShortTermsMatchNothing() { XCTAssertTrue(TSearch.matches(lib, term: "ال").isEmpty) }
    func testKeywordThenCategoryOrder() {
        XCTAssertEqual(TSearch.matches(lib, term: "أذى").map(\.id), ["3"])
        XCTAssertEqual(TSearch.matches(lib, term: "الاستهلاك").map(\.id), ["2"])
    }
    func testTrendsOnlyLeadingToAnAnswerAndUnique() {
        let t = TSearch.visibleTrends([QawlTrend(query: "التنمر", count: 3), QawlTrend(query: "التنمر", count: 1), QawlTrend(query: "سؤال خاص جدا", count: 9)], questions: lib)
        XCTAssertEqual(t.map(\.query), ["التنمر"])
    }
    func testDailyPicksPreferMarked() {
        let marked = q("9", "س", extra: ["isDailyPick": .bool(true)])
        XCTAssertEqual(TSearch.dailyPicks(lib + [marked]).map(\.id), ["9"])
        XCTAssertEqual(TSearch.dailyPicks(lib).count, 3)
    }
    func testEmergencyFilter() {
        let a = q("1", "التنمر", extra: ["ageGroups": .array([.string("7-9")])])
        XCTAssertEqual(TSearch.emergency([a], search: "تنمر", age: "7-9").count, 1)
        XCTAssertEqual(TSearch.emergency([a], search: "", age: "0-3").count, 0)
    }
}

final class ServicesTests: XCTestCase {
    func svc(_ id: String, _ cat: String, _ name: String, kw: [String] = [], body: String = "") -> TService {
        try! JSONDecoder().decode(TService.self, from: JSONSerialization.data(withJSONObject: ["id": id, "category": cat, "title": name, "names": [name], "keywords": kw, "body": [body]]))
    }
    func testPartialMatchReordersNeverEmpties() {
        let list = [svc("a", "c1", "المحاكي"), svc("b", "c1", "المستشار", kw: ["قرار"])]
        XCTAssertEqual(TServices.filter(list, query: "قرار", category: nil).map(\.id), ["b"])
        XCTAssertEqual(TServices.filter(list, query: "zzzzzz", category: nil).count, 2)
        XCTAssertEqual(TServices.filter(list, query: "", category: "c2").count, 0)
    }
    func testWholeWordNotSubstring() {
        let list = [svc("a", "c", "الإبداع"), svc("b", "c", "بدا", kw: ["بدا"])]
        XCTAssertEqual(TServices.filter(list, query: "بدا", category: nil).first?.id, "b")
    }
}

final class MarkdownTests: XCTestCase {
    func testBlocks() {
        let b = TMarkdown.blocks("## عنوان\nسطر أول\nسطر ثان\n\n- نقطة\n1. أولا\n> اقتباس\n---")
        XCTAssertEqual(b, [.heading(2, "عنوان"), .paragraph("سطر أول سطر ثان"), .bullet("نقطة"), .numbered("1", "أولا"), .quote("اقتباس"), .rule])
    }
    func testRunNeedsText() { XCTAssertFalse(TOracle.canRun("  \n")); XCTAssertTrue(TOracle.canRun("س")) }
}

final class PageDataTests: XCTestCase {
    func testReadsAndNormalizes() {
        let d = TPageData(["v": 1, "account": "u1", "authenticated": true, "locale": "en", "path": "/qawlfasl/?x=1", "canWrite": false])
        XCTAssertEqual(d?.path, "qawlfasl"); XCTAssertEqual(d?.locale, "en")
        XCTAssertNil(TPageData(["v": 2]))
        XCTAssertNil(TPageData(nil))
    }
    func testScreens() {
        XCTAssertEqual(TScreen.screen(for: "qawlfasl"), .qawl)
        XCTAssertNil(TScreen.screen(for: "mylibrary"), "the library is the web gallery inside the shell")
        XCTAssertNil(TScreen.screen(for: "ask"), "Ask is the web door with its six answer styles")
        XCTAssertNil(TScreen.screen(for: "discover"), "All services is the web arcade")
        XCTAssertNil(TScreen.screen(for: "home"))
        XCTAssertTrue(TScreen.isAtRoot(pagePath: "/ask", destination: "ask"))
        XCTAssertFalse(TScreen.isAtRoot(pagePath: "oracle", destination: "ask"))
    }
    func testLanguageSupport() { XCTAssertTrue(TLang.supports("ar")); XCTAssertTrue(TLang.supports("en-US")); XCTAssertFalse(TLang.supports("fr")) }
}

final class LibraryTests: XCTestCase {
    func testSharesSumToOne() {
        let items = LibraryPayload(items: [.object(["type": .string("oracle")]), .object(["type": .string("oracle")]), .object(["type": .string("qawlfasl")])]).list
        let s = TLibrary.shares(items)
        XCTAssertEqual(s.map(\.fraction).reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertTrue(TLibrary.shares([]).isEmpty)
        XCTAssertEqual(TLibrary.filter(items, type: "oracle").count, 2)
    }

    // MARK: Widget reading, links

    func testBriefingKeepsPublicSummariesAndLeavesSensitiveTopicsOut() throws {
        let list = [
            q("q2", "لماذا يعاند طفلي؟", extra: ["quickSummary": .string("العناد مرحلة نمو.")]),
            q("q1", "كيف أتحدث عن الحزن؟", extra: ["quickSummary": .string("بهدوء وبكلمات بسيطة."), "isDailyPick": .bool(true)]),
            q("q3", "موضوع حساس", extra: ["quickSummary": .string("نص"), "riskLevel": .string("high")]),
            q("q4", "بلا ملخص"),
        ]
        let b = try XCTUnwrap(TebyanBriefing.make(from: list, english: false, now: Date(timeIntervalSince1970: 1)))
        XCTAssertEqual(b.items.map(\.id), ["q1", "q2"], "the daily pick leads; sensitive and empty answers stay out")
        XCTAssertNil(TebyanBriefing.make(from: [], english: false))
        let json = String(decoding: try JSONEncoder().encode(b), as: UTF8.self)
        for k in ["account", "token", "phone", "email"] { XCTAssertFalse(json.contains(k), k) }
    }

    func testTheWidgetsQuestionTurnsOncePerDay() throws {
        let items = (1...3).map { TebyanDaily(id: "q\($0)", question: "س\($0)", summary: "ج", category: "") }
        let b = TebyanBriefing(updatedAt: Date(), items: items, english: false)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d0 = Date(timeIntervalSince1970: 1_800_000_000)
        let ids = (0..<6).map { b.item(on: d0.addingTimeInterval(Double($0) * 86_400), calendar: cal)?.id }
        XCTAssertEqual(Set(ids[0..<3].compactMap { $0 }).count, 3, "three days show three different questions")
        XCTAssertEqual(ids[0], ids[3]); XCTAssertEqual(ids[1], ids[4])
        XCTAssertEqual(b.item(on: d0, calendar: cal)?.id, b.item(on: d0.addingTimeInterval(3_600), calendar: cal)?.id, "same day, same question")
        XCTAssertNil(TebyanBriefing(updatedAt: Date(), items: [], english: false).item(on: d0))
    }

    func testWidgetLinksNameOnlyTheTwoKnownShapes() {
        XCTAssertEqual(TebyanLink.target(from: URL(string: "tebyan://open/question/q-5")!), .question("q-5"))
        XCTAssertEqual(TebyanLink.target(from: URL(string: "tebyan://open/qawlfasl")!), .destination("qawlfasl"))
        XCTAssertNil(TebyanLink.target(from: URL(string: "tebyan://open/question/a%20b")!))
        XCTAssertNil(TebyanLink.target(from: URL(string: "tebyan://open/question/../x")!))
        XCTAssertNil(TebyanLink.target(from: URL(string: "https://x.test/open/qawlfasl")!))
        XCTAssertNil(TebyanLink.target(from: URL(string: "tebyan://elsewhere/qawlfasl")!))
    }

    /// Universal links (the AASA's «/», «/qawl», «/qawl/<id>/») land on the same place in the app.
    func testUniversalLinksNameTheSamePlace() {
        let host = "tebyan.dr-alfailakawi.com"
        func t(_ s: String) -> TebyanLink.Target? { TebyanLink.target(webURL: URL(string: s)!, host: host) }
        XCTAssertEqual(t("https://tebyan.dr-alfailakawi.com/qawl/q-12/"), .question("q-12"))
        XCTAssertEqual(t("https://tebyan.dr-alfailakawi.com/qawl/q-12"), .question("q-12"))
        XCTAssertEqual(t("https://TEBYAN.dr-alfailakawi.com/qawl/"), .destination("qawlfasl"))
        XCTAssertEqual(t("https://tebyan.dr-alfailakawi.com/?tab=qawlfasl&q=q-3"), .question("q-3"))
        XCTAssertEqual(t("https://tebyan.dr-alfailakawi.com/?tab=mylibrary"), .destination("mylibrary"))
        XCTAssertNil(t("https://tebyan.dr-alfailakawi.com/"))
        XCTAssertNil(t("https://tebyan.dr-alfailakawi.com/qawl/q-1/extra"))
        XCTAssertNil(t("https://tebyan.dr-alfailakawi.com/qawl/a%20b/"))
        XCTAssertNil(t("https://tebyan.dr-alfailakawi.com/?tab=a%20b"))
        XCTAssertNil(t("https://evil.example/qawl/q-1/"))
        XCTAssertNil(t("http://tebyan.dr-alfailakawi.com/qawl/q-1/"))
        XCTAssertNil(TebyanLink.target(webURL: URL(string: "https://tebyan.dr-alfailakawi.com/qawl/q-1/")!, host: ""))
    }
}

/// The Mac ask field: native «اسأل» when it can show, else the web «اسأل» filled (never sent).
final class AskHandoffTests: XCTestCase {
    func testNativeOnlyWhenTheScreenCanShow() {
        XCTAssertEqual(TAskHandoff.route("سؤال", settled: true, supported: true, webForced: []), .web(context: "[PREFILL]سؤال"), "Ask is web now: a typed question is a prefill only")
        XCTAssertEqual(TAskHandoff.route("سؤال", settled: false, supported: true, webForced: []), .web(context: "[PREFILL]سؤال"))
        XCTAssertEqual(TAskHandoff.route("q", settled: true, supported: false, webForced: []), .web(context: "[PREFILL]q"))
        XCTAssertEqual(TAskHandoff.route("q", settled: true, supported: true, webForced: ["ask"]), .web(context: "[PREFILL]q"))
        // «اسأل تبيان» on قول فصل and the Control Center control: with no native «اسأل», nothing waits in a native seed
        // or focus latch; the question goes to the web field (prefillAsk → .web).
        XCTAssertFalse(TAskHandoff.nativeAsk)
        XCTAssertEqual(TAskHandoff.route("لماذا يكذب طفلي؟", settled: true, supported: true, webForced: []), .web(context: "[PREFILL]لماذا يكذب طفلي؟"))
    }

    func testTheContextFitsTheBridgeLimit() {
        let ctx = TAskHandoff.webContext(String(repeating: "ب", count: 900))
        XCTAssertEqual(ctx.count, 400)
        XCTAssertTrue(ctx.hasPrefix(TAskHandoff.prefillMark))
    }
}

// MARK: - Hybrid parity: home counts, review stepper, answer map, ask styles, service category icons

final class ParityLogicTests: XCTestCase {
    func testCategoryCountLabelAndShare() {
        XCTAssertEqual(TCategories.countLabel(12, english: false), "12 حالة مؤكدة")
        XCTAssertEqual(TCategories.countLabel(0, english: false), "قيد الإعداد")
        XCTAssertEqual(TCategories.countLabel(0, english: true), "In preparation")
        XCTAssertEqual(TCategories.share(5, max: 10), 0.5)
        XCTAssertEqual(TCategories.share(0, max: 0), 0)
        XCTAssertEqual(TCategories.share(20, max: 10), 1)
        let qs = [q("a", "س١", category: "المشاعر والذكاء العاطفي"), q("b", "س٢", category: "المشاعر والذكاء العاطفي"), q("c", "س٣", category: "التعلم والمدرسة")]
        XCTAssertEqual(TCategories.maxCount(TCategories.all(for: qs), from: qs), 2)
        XCTAssertEqual(TCategories.maxCount([], from: []), 1)
    }

    func testReviewStepsFollowTheFirstPendingStage() {
        let rs: TJSON = .object(["educational": .string("approved"), "religious": .string("draft"), "sources": .string("draft")])
        let t = TTrustLogic.trust(q("a", "س", extra: ["reviewStatus": rs]))
        XCTAssertEqual(TTrustLogic.reviewSteps(t), [.done, .current, .pending, .pending])
        let all: TJSON = .object(["educational": .string("approved"), "religious": .string("approved"), "sources": .string("verified")])
        XCTAssertEqual(TTrustLogic.reviewSteps(TTrustLogic.trust(q("b", "س", extra: ["reviewStatus": all]))), [.done, .done, .done, .done])
        XCTAssertEqual(TTrustLogic.reviewLabels(english: false), ["التربوية", "الشرعية", "المصادر", "معتمد"])
    }

    func testAnswerMapNodesAndDecisiveness() {
        let question = q("a", "س", extra: [
            "quickAnswer": .object(["sayThis": .string("قل"), "dontSayThis": .string(""), "doThisNow": .string("افعل")]),
            "byAgeVersions": .array([.object(["age": .string("3-5"), "text": .string("x")]), .object(["age": .string("6-9"), "text": .string("y")])]),
            "practicalSteps": .array([.string("1"), .string("2"), .string("3")]),
            "riskLevel": .string("high"),
        ])
        let nodes = TTrustLogic.hubNodes(question, trust: TTrustLogic.trust(question))
        XCTAssertEqual(nodes.map(\.id), ["say", "dont", "do", "age", "steps", "res"])
        XCTAssertEqual(nodes.map(\.on), [true, false, true, true, true, false])
        XCTAssertEqual(nodes[3].value, 2)
        XCTAssertEqual(nodes[4].value, 3)
        XCTAssertEqual(nodes[3].target, .age)
        XCTAssertEqual(TTrustLogic.decisiveness(question, english: false), "حذر")
        XCTAssertEqual(TTrustLogic.decisiveness(q("b", "س"), english: false), "متزن")
    }

    func testAskStylesMatchTheDoorAndOnlyPrefill() {
        XCTAssertEqual(TAskModes.all.map(\.id), ["counsel", "simplify", "map", "story", "eras", "reflect"])
        XCTAssertEqual(TAskModes.all.filter(\.isNative).map(\.id), ["counsel"])
        let c = TAskModes.webContext(mode: "story", text: "  قصة عن الصبر \n")
        XCTAssertEqual(c, "[MODE:story][PREFILL]قصة عن الصبر")
        let long = TAskModes.webContext(mode: "reflect", text: String(repeating: "ب", count: 1000))
        XCTAssertEqual(long.count, 400)
        XCTAssertTrue(long.hasPrefix("[MODE:reflect]" + TAskHandoff.prefillMark))
    }

    func testServiceCategorySymbols() {
        XCTAssertEqual(TServices.categorySymbol("understand"), "book.pages")
        XCTAssertEqual(TServices.categorySymbol("decide"), "scalemass")
        XCTAssertEqual(TServices.categorySymbol(nil), "square.grid.3x3")
        XCTAssertEqual(TServices.categorySymbol("other"), "square.grid.2x2")
    }
}

/// «اشرح لي في تبيان» (Share extension): the pass in the shared keychain, and the one request it may make.
final class SharePassTests: XCTestCase {
    func testPassOnlyForARealSignedInPersonWithAFreshToken() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(TebyanShareKeychain.wanted(authenticated: true, demo: false))
        XCTAssertFalse(TebyanShareKeychain.wanted(authenticated: false, demo: false))
        XCTAssertFalse(TebyanShareKeychain.wanted(authenticated: true, demo: true))
        let page: [String: Any] = ["idToken": "tok", "exp": NSNumber(value: 1_800_003_600)]
        let p = try? XCTUnwrap(TebyanShareKeychain.pass(fromPage: page, english: true, now: now))
        XCTAssertEqual(p?.idToken, "tok")
        XCTAssertEqual(p?.exp, Date(timeIntervalSince1970: 1_800_003_600))
        XCTAssertEqual(p?.english, true)
        XCTAssertNil(TebyanShareKeychain.pass(fromPage: nil, english: false, now: now))
        XCTAssertNil(TebyanShareKeychain.pass(fromPage: ["idToken": "", "exp": NSNumber(value: 1_800_003_600)], english: false, now: now))
        XCTAssertNil(TebyanShareKeychain.pass(fromPage: ["idToken": "tok", "exp": NSNumber(value: 1_800_000_030)], english: false, now: now))
    }

    func testPassExpiryAndRefresh() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let pass = { (left: TimeInterval) in TebyanSharePass(english: false, idToken: "tok", exp: now.addingTimeInterval(left), at: now) }
        XCTAssertTrue(pass(3600).usable(now: now))
        XCTAssertFalse(pass(3600).needsRefresh(now: now))
        XCTAssertTrue(pass(5 * 60).needsRefresh(now: now))
        XCTAssertTrue(pass(5 * 60).usable(now: now))
        XCTAssertFalse(pass(30).usable(now: now))
        XCTAssertFalse(pass(-1).usable(now: now))
        XCTAssertFalse(TebyanSharePass(english: false, idToken: "", exp: now.addingTimeInterval(3600), at: now).usable(now: now))
    }

    func testPassRoundTripsRefusesOtherVersionsAndNeverPrintsTheToken() {
        let p = TebyanSharePass(english: false, idToken: "secret-token", exp: Date(timeIntervalSince1970: 1_800_003_600), at: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(TebyanShareKeychain.decode(TebyanShareKeychain.encode(p)!), p)
        XCTAssertNil(TebyanShareKeychain.decode(Data(#"{"v":1,"english":false,"at":1}"#.utf8)))
        XCTAssertNil(TebyanShareKeychain.decode(Data("not json".utf8)))
        let keys = try? JSONSerialization.jsonObject(with: TebyanShareKeychain.encode(p)!) as? [String: Any]
        XCTAssertEqual(Set(keys?.keys.map { $0 } ?? []), ["v", "english", "idToken", "exp", "at"])
        XCTAssertFalse(String(describing: p).contains("secret-token"))
        XCTAssertFalse(String(reflecting: p).contains("secret-token"))
    }

    func testClipCutsFirstThenFolds() {
        XCTAssertEqual(TebyanExplain.clip("  نص\n\n\n\nثانٍ  ").text, "نص\n\nثانٍ")
        let long = String(repeating: "ب", count: TebyanExplain.maxCharacters + 50)
        let c = TebyanExplain.clip(long)
        XCTAssertEqual(c.text.count, TebyanExplain.maxCharacters)
        XCTAssertTrue(c.clipped)
        XCTAssertFalse(TebyanExplain.clip("قصير").clipped)
        // The cut comes first: text past 4000 characters is never sent, even when folding would have made room.
        let blanky = String(repeating: "\n", count: TebyanExplain.maxCharacters) + "ذيل"
        let b = TebyanExplain.clip(blanky)
        XCTAssertTrue(b.clipped)
        XCTAssertFalse(b.text.contains("ذيل"))
    }

    func testRequestGoesToTheSitesOwnEndpointWithOnlyTheText() throws {
        XCTAssertNil(TebyanExplain.request(text: "   ", english: false, idToken: "tok"))
        XCTAssertNil(TebyanExplain.request(text: "التعلّم النشط", english: false, idToken: ""))
        let r = try XCTUnwrap(TebyanExplain.request(text: "التعلّم النشط", english: false, idToken: "tok"))
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.url?.absoluteString, "https://tebyan.dr-alfailakawi.com/api/ai/generate")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "gemini-2.5-flash")
        let contents = try XCTUnwrap(body["contents"] as? [[String: Any]])
        let text = try XCTUnwrap(((contents.first?["parts"] as? [[String: Any]])?.first?["text"]) as? String)
        XCTAssertTrue(text.hasSuffix("التعلّم النشط"))
        XCTAssertNotNil((body["config"] as? [String: Any])?["systemInstruction"] as? String)
    }

    func testOutcome() {
        XCTAssertEqual(TebyanExplain.outcome(status: 200, data: Data(#"{"text":" شرح "}"#.utf8)), .answer("شرح"))
        XCTAssertEqual(TebyanExplain.outcome(status: 200, data: Data(#"{"text":""}"#.utf8)), .failed)
        XCTAssertEqual(TebyanExplain.outcome(status: 429, data: Data()), .busy)
        XCTAssertEqual(TebyanExplain.outcome(status: 401, data: Data()), .expired)
        XCTAssertEqual(TebyanExplain.outcome(status: 500, data: Data(#"{"text":"x"}"#.utf8)), .failed)
    }
}
