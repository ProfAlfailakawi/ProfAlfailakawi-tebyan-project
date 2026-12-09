import SwiftUI
import Combine

// MARK: - What each screen reads: one copy each, shared by every tab and every window

/// A nested resource must forward its own changes, or a screen watching only this object would never redraw.
@MainActor
final class QawlData: ObservableObject {
    static let shared = QawlData()
    @Published private(set) var library = KitResource<QawlLibraryPayload>()
    @Published private(set) var trends = KitResource<QawlTrends>()
    private var bag: [AnyCancellable] = []
    private var native: TebyanNative { TebyanNative.shared }

    init() { forward() }
    private func forward() {
        bag = [library.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
               trends.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }]
    }

    var questions: [QawlQuestion] { library.value?.questions ?? [] }
    var isDemo: Bool { library.value?.demo ?? native.demo }

    func reset() { library = KitResource<QawlLibraryPayload>(); trends = KitResource<QawlTrends>(); forward() }

    func load(force: Bool = false) async {
        await library.load(key: "qawl-library", store: native.store, force: force) { [native] in
            try await native.api.get("/native/qawl/library", as: QawlLibraryPayload.self)
        }
        if let qs = library.value?.questions, !qs.isEmpty { TebyanCompanion.shared.update(questions: qs, english: native.english) }
    }

    func loadTrends(force: Bool = false) async {
        await trends.load(key: "qawl-trends", store: native.store, force: force) { [native] in
            try await native.api.get("/native/qawl/trends", as: QawlTrends.self)
        }
    }

    // The last question opened, per person (the page keeps its own in localStorage, which only the page can read).
    private var lastKey: String { "tebyan.native.lastViewed." + (native.identity ?? "guest") }
    var lastViewedId: String? { UserDefaults.standard.string(forKey: lastKey) }
    func markViewed(_ id: String) { UserDefaults.standard.set(id, forKey: lastKey); objectWillChange.send() }

    /// The web's incrementViewCount on opening an answer. The library's rules accept it from the admin only, so the page
    /// counts only that view; nothing is asked of anyone else.
    func countView(_ id: String) {
        guard native.canWrite, Self.validID(id) else { return }
        Task { try? await native.api.sendIgnoringBody("POST", "/native/qawl/view", json: ["id": id]) }
    }

    private static let idOK = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,128}$")
    static func validID(_ id: String) -> Bool { idOK.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) != nil }

    func related(to id: String) async -> [QawlQuestion] {
        guard Self.validID(id) else { return [] }
        return ((try? await native.api.get("/native/qawl/related/\(id)", as: QawlQuestionList.self)) ?? QawlQuestionList(questions: [])).questions
    }

    func remoteSearch(_ term: String) async -> [QawlQuestion] {
        guard term.count >= 3 else { return [] }
        return ((try? await native.api.get("/native/qawl/search", query: ["q": term], as: QawlQuestionList.self)) ?? QawlQuestionList(questions: [])).questions
    }

    /// Every search the page makes is logged the same way (anyone may add one; the demo logs nothing).
    func logSearch(_ term: String, found: Bool) {
        guard term.count >= 3 else { return }
        Task { try? await native.api.sendIgnoringBody("POST", "/native/qawl/log-search", json: ["query": term, "found": found]) }
    }

    func report(question: QawlQuestion, note: String, contact: String) async throws {
        try await native.api.sendIgnoringBody("POST", "/native/qawl/report", json: [
            "questionId": question.id, "questionTitle": String(question.question.prefix(300)),
            "note": String(note.prefix(1000)), "contact": String(contact.prefix(200))])
    }

    func feedback(id: String, type: String) async throws {
        try await native.api.sendIgnoringBody("POST", "/native/qawl/feedback", json: ["id": id, "type": type])
    }
}

@MainActor
final class LibraryData: ObservableObject {
    static let shared = LibraryData()
    @Published private(set) var list = KitResource<LibraryPayload>()
    /// Writes in flight, by item id: that card rests meanwhile.
    @Published private(set) var busy: Set<String> = []
    @Published var actionError: String?
    private var bag: [AnyCancellable] = []
    private var rev = Int.min
    private var native: TebyanNative { TebyanNative.shared }

    init() { forward() }
    private func forward() { bag = [list.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }] }

    var items: [LibraryItem] { list.value?.list ?? [] }

    func reset() { list = KitResource<LibraryPayload>(); busy = []; actionError = nil; rev = Int.min; forward() }

    func load(force: Bool = false) async {
        await list.load(key: "library", store: native.store, force: force) { [native] in
            try await native.api.get("/native/library", as: LibraryPayload.self)
        }
        if let payload = list.value { TebyanCompanion.shared.updateSaved(items: payload.list, english: native.english) }
    }

    /// Kept fresh from the model (TebyanNative.receive) whatever the tab shows: the first reading loads the list
    /// (cache, then network), and each new revision the page announces reads it again.
    func follow(rev r: Int) async {
        guard r != rev, !following else { return }
        following = true
        defer { following = false }
        let first = rev == Int.min
        rev = r
        await load(force: !first)
    }
    private var following = false

    /// The page says the saved list changed (a save on the web, or ours): read it again.
    func pageChanged(rev r: Int) async {
        guard r != rev else { return }
        let first = rev == Int.min
        rev = r
        if !first { await load(force: true) }
    }

    func isSaved(qawl id: String) -> Bool { items.contains { $0.cardType == "qawlfasl" && $0.storedId == id } }
    func isSaved(oracle content: String) -> Bool { items.contains { $0.cardType == "oracle" && $0.raw["content"].text == content } }

    /// A write that is already on its way for the same thing is not sent a second time (a double tap, a slow connection).
    private var inFlight = Set<String>()
    private func once(_ key: String, _ op: () async -> Bool) async -> Bool {
        guard inFlight.insert(key).inserted else { return false }
        defer { inFlight.remove(key) }
        return await op()
    }

    func addQawl(_ id: String) async -> Bool {
        await once("add-qawl:" + id) { await write { try await $0.sendIgnoringBody("POST", "/native/library/add-qawl", json: ["id": id]) } }
    }

    func addOracle(question: String, content: String, persona: String) async -> Bool {
        await once("add-oracle:" + content) { await write { try await $0.sendIgnoringBody("POST", "/native/library/add-oracle", json: ["question": question, "content": content, "persona": persona]) } }
    }

    func remove(_ item: LibraryItem) async -> Bool {
        guard !busy.contains(item.id) else { return false }
        busy.insert(item.id); defer { busy.remove(item.id) }
        var body: [String: Any] = ["index": item.index]
        if !item.storedId.isEmpty { body["id"] = item.storedId }
        return await write { try await $0.sendIgnoringBody("POST", "/native/library/remove", json: body) }
    }

    func remove(oracle content: String) async -> Bool {
        guard let item = items.first(where: { $0.cardType == "oracle" && $0.raw["content"].text == content }) else { return false }
        return await remove(item)
    }

    func remove(qawl id: String) async -> Bool {
        guard let item = items.first(where: { $0.cardType == "qawlfasl" && $0.storedId == id }) else { return false }
        return await remove(item)
    }

    private func write(_ op: (KitAPI) async throws -> Void) async -> Bool {
        do {
            try await op(native.api)
            actionError = nil
            KitHaptics.success()
            // The page updates its state a beat later; its next publish also says so.
            try? await Task.sleep(nanoseconds: 250_000_000)
            await load(force: true)
            return true
        } catch let e as KitError {
            if e != .cancelled { actionError = e.message; KitHaptics.error() }
            return false
        } catch { return false }
    }
}

@MainActor
final class ServicesData: ObservableObject {
    static let shared = ServicesData()
    @Published private(set) var list = KitResource<TServicesPayload>()
    private var bag: [AnyCancellable] = []
    private var native: TebyanNative { TebyanNative.shared }

    init() { forward() }
    private func forward() { bag = [list.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }] }

    var payload: TServicesPayload? { list.value }
    func reset() { list = KitResource<TServicesPayload>(); forward() }

    func load(force: Bool = false) async {
        // Titles come in the page's language: one reading per language.
        await list.load(key: "services-" + (native.english ? "en" : "ar"), store: native.store, force: force) { [native] in
            try await native.api.get("/native/services", as: TServicesPayload.self)
        }
    }
}

// MARK: - AI consent (Apple 5.1.1(i)): the page's own text, the page records the answer

struct TConsentText: Codable, Equatable {
    var title = "", intro = "", whatTitle = "", notSent = "", whoTitle = "", who = "", whyTitle = "", why = ""
    var policyLead = "", policy = "", accept = "", decline = "", declinedNote = ""
    var what: [String] = []

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        func s(_ k: K) -> String { (try? c.decode(String.self, forKey: k)) ?? "" }
        title = s(.title); intro = s(.intro); whatTitle = s(.whatTitle); notSent = s(.notSent); whoTitle = s(.whoTitle); who = s(.who)
        whyTitle = s(.whyTitle); why = s(.why); policyLead = s(.policyLead); policy = s(.policy); accept = s(.accept); decline = s(.decline)
        declinedNote = s(.declinedNote)
        what = (try? c.decode([String].self, forKey: .what)) ?? []
    }
    enum K: String, CodingKey { case title, intro, whatTitle, what, notSent, whoTitle, who, whyTitle, why, policyLead, policy, accept, decline, declinedNote }
}

struct TConsent: Codable, Equatable {
    var granted = false
    var text = TConsentText()
    var policyPath = "/privacy-policy.html"
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        granted = (try? c.decode(Bool.self, forKey: .granted)) ?? false
        text = (try? c.decode(TConsentText.self, forKey: .text)) ?? TConsentText()
        policyPath = (try? c.decode(String.self, forKey: .policyPath)) ?? "/privacy-policy.html"
    }
    enum K: String, CodingKey { case granted, text, policyPath }
}

struct TOracleAnswer: Decodable {
    var text: String
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
    }
    enum K: String, CodingKey { case text }
}
