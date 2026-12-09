#if canImport(UIKit)
import UIKit
#endif
import WebKit

/// Handoff: the page the person is on can be continued on their other device (or in Safari on the Mac).
/// Only the address travels (see KitContinuity.safeURL: same host, https, no query, route-like fragment); the
/// shared-payment pages (`/split/<order>`) name an order and never leave the device. No server, no App Group.
@MainActor
final class ShellContinuity {
    static let shared = ShellContinuity()
    private var observation: NSKeyValueObservation?
    private weak var watched: WKWebView?
    private var current: NSUserActivity?
    /// The answer on screen in the native layer: its real web address («/qawl/<id>») is what the other device opens.
    /// Nil on every other screen: the page's own address is handed over.
    private var answer: (id: String, title: String)?

    func answerOpened(id: String, title: String) {
        guard TebyanLink.validID(id) else { return }
        answer = (id, title); refresh()
    }
    func answerClosed(id: String) {
        guard answer?.id == id else { return }
        answer = nil; refresh()
    }

    /// The question being written in «اسأل» (and its persona): continued on the other device into the same field, never sent.
    /// Nil on every other screen, or while the field is empty.
    private var askDraft: TAskContinuity.Draft?

    func askDraftChanged(text: String, persona: String) {
        let next = TAskContinuity.draft(text: text, persona: persona)
        guard next != askDraft else { return }
        askDraft = next; refresh()
    }
    func askClosed() {
        guard askDraft != nil else { return }
        askDraft = nil; refresh()
    }

    private var bundleID: String { Bundle.main.bundleIdentifier ?? "app" }
    private var askType: String { TAskContinuity.activityType(bundleID: bundleID) }
    private static let deny = ["token", "secret", "password", "code=", "/share/", "/s/", "/admin", "/dashboard"]

    /// Called whenever the page publishes to the shell (the web view exists by then).
    func pageChanged() {
        if let web = ShellModel.shared.bridge.webView, web !== watched {
            watched = web
            observation = web.observe(\.url, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        let model = ShellModel.shared
        guard model.signedIn, let web = model.bridge.webView else { stop(); return }
        if let askDraft { offerAsk(askDraft); return }
        var title = model.active.map { model.label(for: $0) } ?? ShellBrand.name
        var page = web.url
        if let answer {
            title = answer.title
            page = KitConfig.current.baseURL.appendingPathComponent("qawl").appendingPathComponent(answer.id)
        }
        guard let next = KitContinuity.activity(bundleID: bundleID, title: title, page: page, base: KitConfig.current.baseURL, deny: Self.deny, keepQuery: ["tab"]) else { stop(); return }
        if current?.webpageURL == next.webpageURL, current?.title == next.title { return }
        current?.invalidate()
        current = next
        model.bridge.userActivity = next
        next.becomeCurrent()
    }

    /// «اسأل» with a question in its field: the other device opens «اسأل» with the same words, ready for its own «تشغيل».
    /// Handoff only (no web address: the words never go into a URL), never indexed.
    private func offerAsk(_ draft: TAskContinuity.Draft) {
        let english = TebyanNative.shared.english
        if let current, current.activityType == askType {
            current.userInfo = TAskContinuity.userInfo(draft)
            current.needsSave = true
            return
        }
        let a = NSUserActivity(activityType: askType)
        a.title = english ? "Ask Tebyan" : "اسأل تبيان"
        a.userInfo = TAskContinuity.userInfo(draft)
        a.requiredUserInfoKeys = ["v", "draft", "persona"]
        a.isEligibleForHandoff = true
        a.isEligibleForSearch = false
        a.isEligibleForPublicIndexing = false
        current?.invalidate()
        current = a
        ShellModel.shared.bridge.userActivity = a
        a.becomeCurrent()
    }

    func stop() {
        guard current != nil else { return }
        current?.invalidate()
        current = nil
        ShellModel.shared.bridge.userActivity = nil
    }

    /// The person continued this app's page from another device: open the same page once the shell is up.
    func continueActivity(_ activity: NSUserActivity) -> Bool {
        if activity.activityType == askType {
            // Written into «اسأل» only: the person presses «تشغيل» on this device, after the AI consent as always.
            guard let d = TAskContinuity.draft(from: activity.userInfo) else { return false }
            ShellModel.shared.whenSignedIn { TebyanNative.shared.prefillAsk(d.text, persona: d.persona) }
            return true
        }
        guard let url = KitContinuity.incoming(activity, bundleID: bundleID, base: KitConfig.current.baseURL, deny: Self.deny, keepQuery: ["tab"]) else { return false }
        ShellModel.shared.whenSignedIn {
            ShellModel.shared.runPage("window.location.assign(\(ShellModel.quote(url.absoluteString)))")
        }
        return true
    }
}
