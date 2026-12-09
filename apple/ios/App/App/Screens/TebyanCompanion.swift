#if canImport(UIKit)
import UIKit
#endif
import WidgetKit

/// Everything that lives outside the app's own screens: the widget's reading (a different public answer each day), Spotlight
/// entries for the library's answers, and `tebyan://open/...` links. Home Screen quick actions and the destinations' Spotlight
/// entries stay with the shell (ShellModel). No audio, no speech here: only what the screens already show.
@MainActor
final class TebyanCompanion {
    static let shared = TebyanCompanion()
    private var lastBriefing: TebyanBriefing?
    private var launchedClean = false
    private var indexed: [KitSpotlight.Entry] = []
    private static let domain = "tebyan.answers"
    /// A Spotlight id is «question#<id>» or a bare destination.
    private static let destinations = ["qawlfasl", "mylibrary", "ask", "discover"]

    // MARK: A new reading of the library

    func update(questions: [QawlQuestion], english: Bool) {
        // A Live Activity left by a run that was killed while an answer was read aloud: nothing plays after a launch, so it goes.
        if !launchedClean { launchedClean = true; TebyanLive.shared.end() }
        guard let b = TebyanBriefing.make(from: questions, english: english) else { return }
        var previous = lastBriefing
        previous?.updatedAt = b.updatedAt
        if previous != b {
            lastBriefing = b
            TebyanShared.writeBriefing(b)
            WidgetCenter.shared.reloadAllTimelines()
        }
        index(questions, english: english)
    }

    // MARK: Spotlight (public answers only: nothing of the person's own library or questions)

    private func index(_ questions: [QawlQuestion], english: Bool) {
        let entries = questions
            .filter { !$0.isHighRisk && !$0.quickSummary.isEmpty && TebyanLink.validID($0.id) }
            .sorted { $0.id < $1.id }
            .prefix(60)
            .map { q in
                KitSpotlight.Entry(id: "question#" + q.id, title: q.question, detail: String(q.quickSummary.prefix(160)),
                                   keywords: Array(Set(q.keywords + [q.category, "قول فصل", "تبيان"].filter { !$0.isEmpty })))
            }
        guard entries != indexed else { return }
        indexed = Array(entries)
        KitSpotlight.replace(domain: Self.domain, appName: english ? "Tebyan" : "تبيان", entries: Array(entries))
    }

    /// `question#<id>` opens that answer; a bare destination opens it.
    func route(spotlightID id: String) -> Bool {
        let parts = id.split(separator: "#", maxSplits: 1).map(String.init)
        guard let head = parts.first else { return false }
        if head == "question", parts.count == 2 { return openQuestion(parts[1]) }
        guard Self.destinations.contains(head) else { return false }
        ShellModel.shared.open(head)
        return true
    }

    private func openQuestion(_ id: String) -> Bool {
        guard TebyanLink.validID(id) else { return false }
        TebyanNative.shared.openQuestionID = id
        ShellModel.shared.open("qawlfasl")
        return true
    }

    // MARK: Links

    /// `tebyan://open/<destination>` and `tebyan://open/question/<id>` (widgets). Anything else is ignored.
    func handle(url: URL) -> Bool {
        guard url.scheme == TebyanLink.scheme else { return false }
        switch TebyanLink.target(from: url) {
        case .question(let id)?: _ = openQuestion(id)
        case .destination(let d)?: if Self.destinations.contains(d) { ShellModel.shared.open(d) }
        case nil: break
        }
        return true
    }
}
