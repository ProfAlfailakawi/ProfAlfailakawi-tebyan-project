#if canImport(UIKit)
import UIKit
#endif
import WidgetKit

/// Everything that lives outside the app's own screens: the widget's reading (a different public answer each day), Spotlight
/// entries for the library's public answers and for the answers the person saved in «مكتبتي», and `tebyan://open/...` links.
/// Home Screen quick actions and the destinations' Spotlight entries stay with the shell (ShellModel). No audio, no speech here:
/// only what the screens already show.
@MainActor
final class TebyanCompanion {
    static let shared = TebyanCompanion()
    private var lastBriefing: TebyanBriefing?
    private var indexed: [KitSpotlight.Entry] = []
    private var indexedSaved: [KitSpotlight.Entry] = []
    private var lastQuestions: [QawlQuestion] = []
    private var lastEnglish = false
    /// The ids of the saved answers now in Spotlight: the public list leaves them out (one entry per answer).
    private var savedIDs = Set<String>()
    private static let domain = "tebyan.answers"
    /// The person's own saved answers: removed whenever the person on this device changes (TebyanNative.adopt).
    private static let savedDomain = "tebyan.library"
    /// A Spotlight id is «question#<id>», «saved#<id>» or a bare destination.
    private static let destinations = ["qawlfasl", "mylibrary", "ask", "discover"]

    // MARK: A new reading of the library

    func update(questions: [QawlQuestion], english: Bool) {
        // The same reading as the one already stored (also after a relaunch) writes nothing and reloads nothing.
        if let b = TebyanBriefing.make(from: questions, english: english) {
            var previous = lastBriefing ?? TebyanShared.readBriefing()
            previous?.updatedAt = b.updatedAt
            lastBriefing = b
            if previous != b {
                TebyanShared.writeBriefing(b)
                WidgetCenter.shared.reloadAllTimelines()
            }
        } else if !questions.isEmpty {
            // Nothing in the library may be shown outside the app any more: the old list must not stay on the Home Screen.
            lastBriefing = nil
            TebyanShared.clear()
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            return
        }
        lastQuestions = questions; lastEnglish = english
        index(questions, english: english)
    }

    // MARK: Spotlight (public answers, and the person's own saved Qawl Fasl answers; never their own AI questions)

    private static func entry(_ c: TAnswerCard, prefix: String) -> KitSpotlight.Entry {
        KitSpotlight.Entry(id: prefix + "#" + c.id, title: c.question, detail: c.summary, keywords: c.keywords)
    }

    private func index(_ questions: [QawlQuestion], english: Bool) {
        let entries = TSystemIndex.publicAnswers(questions, excluding: savedIDs).map { Self.entry($0, prefix: "question") }
        guard entries != indexed else { return }
        indexed = entries
        KitSpotlight.replace(domain: Self.domain, appName: english ? "Tebyan" : "تبيان", entries: entries)
        refreshShortcuts()
    }

    /// Siri and Shortcuts learn the answers they can open by name (TebyanAppIntents.swift; the iPhone and iPad app only).
    private func refreshShortcuts() {
        #if os(iOS)
        TebyanShortcuts.updateAppShortcutParameters()
        #endif
    }

    /// «مكتبتي» was read: its saved Qawl Fasl answers become Spotlight entries of their own («saved#<id>»).
    func updateSaved(items: [LibraryItem], english: Bool) {
        #if os(iOS)
        TebyanWatchLink.shared.updateSavedCount(items.count)
        #endif
        let cards = TSystemIndex.saved(items, library: QawlData.shared.questions.isEmpty ? lastQuestions : QawlData.shared.questions)
        let entries = cards.map { Self.entry($0, prefix: "saved") }
        guard entries != indexedSaved else { return }
        indexedSaved = entries
        savedIDs = Set(cards.map(\.id))
        KitSpotlight.replace(domain: Self.savedDomain, appName: english ? "Tebyan" : "تبيان", entries: entries)
        if !lastQuestions.isEmpty { index(lastQuestions, english: lastEnglish) }
        refreshShortcuts()
    }

    /// Another person on this device (or a sign-out): nothing of the previous person's library stays in Spotlight.
    func clearPersonal() {
        indexedSaved = []
        savedIDs = []
        #if os(iOS)
        TebyanWatchLink.shared.clearPersonalReading()
        #endif
        KitSpotlight.clear(domain: Self.savedDomain)
        if !lastQuestions.isEmpty { index(lastQuestions, english: lastEnglish) }
    }

    /// `question#<id>` opens that answer; a bare destination opens it.
    func route(spotlightID id: String) -> Bool {
        let parts = id.split(separator: "#", maxSplits: 1).map(String.init)
        guard let head = parts.first else { return false }
        if head == "question" || head == "saved", parts.count == 2 { return openAnswer(parts[1]) }
        guard Self.destinations.contains(head) else { return false }
        ShellModel.shared.open(head)
        return true
    }

    /// One answer of Qawl Fasl (public or saved), opened on its own screen once the library is here.
    @discardableResult
    func openAnswer(_ id: String) -> Bool {
        guard TebyanLink.validID(id) else { return false }
        TebyanNative.shared.openQuestionID = id
        ShellModel.shared.open("qawlfasl")
        return true
    }

    // MARK: Links

    /// A universal link to the site (https://<site>/qawl/<id>/, /?tab=…): the same place in the app. An answer or one of
    /// the native destinations opens natively; any other page of the site loads in the web view under the Handoff rule
    /// (same host, no secrets, only «tab» kept). False for another host, so the system's own handling goes on.
    func handle(webURL url: URL) -> Bool {
        let base = KitConfig.current.baseURL
        guard let host = base.host, url.host?.lowercased() == host.lowercased(), url.scheme?.lowercased() == "https" else { return false }
        switch TebyanLink.target(webURL: url, host: host) {
        case .question(let id)?: return openAnswer(id)
        case .destination(let d)? where Self.destinations.contains(d):
            ShellModel.shared.open(d)
            return true
        default: break
        }
        guard url.path != "/" || url.query != nil, let page = KitContinuity.safeURL(url, base: base, keepQuery: ["tab"]) else { return true }
        ShellModel.shared.whenSignedIn {
            ShellModel.shared.runPage("window.location.assign(\(ShellModel.quote(page.absoluteString)))")
        }
        return true
    }

    /// `tebyan://open/<destination>` and `tebyan://open/question/<id>` (widgets). Anything else is ignored.
    func handle(url: URL) -> Bool {
        guard url.scheme == TebyanLink.scheme else { return false }
        switch TebyanLink.target(from: url) {
        case .question(let id)?: openAnswer(id)
        case .destination(let d)?: if Self.destinations.contains(d) { ShellModel.shared.open(d) }
        case nil: break
        }
        return true
    }
}
