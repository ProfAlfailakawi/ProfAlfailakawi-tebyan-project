#if canImport(ActivityKit) && os(iOS)
import UIKit
import SwiftUI

// MARK: - What the calm charter remembers for this app, and the one settings page
//
// Everything here stays on the device (`UserDefaults.standard`, no App Group): the hidden events, the person's switches, the
// counters and the one permission question. The counters never leave the phone: sending them anywhere is the owner's decision.
// Nothing is written at launch: every key below appears only after a real card, swipe, switch or question, so a key's presence is
// never mistaken for «this person already uses cards».

@available(iOS 16.2, *)
@MainActor
final class TebyanCalmStore: ObservableObject {
    static let shared = TebyanCalmStore()

    private let store: LiveCalmStore
    private(set) var hide: LiveHideMemory
    private(set) var settings: LiveCalmSettings
    private(set) var metrics: LiveMetrics
    private(set) var permission: LivePermissionState
    /// A question the person is owed but could not be shown yet (the app was in the background). It is shown once the app is active.
    private var pending: [Question] = []

    enum Question: Equatable { case stop(kind: String), enable }

    init(store: LiveCalmStore = LiveCalmStore(prefix: "tebyan.live")) {
        self.store = store
        hide = store.load("hide", default: LiveHideMemory())
        settings = store.load("settings", default: LiveCalmSettings())
        metrics = store.load("metrics", default: LiveMetrics())
        permission = store.load("permission", default: LivePermissionState())
    }

    // MARK: Counters (rule 12)

    func record(_ event: LiveMetrics.Event, kind: TebyanCardKind) {
        guard metrics.record(event, kind: kind.rawValue, allowed: TebyanCalm.kinds) else { return }
        store.save(metrics, "metrics")
    }

    // MARK: «Hide» is remembered (rule 6)

    /// The person hid (or swiped away) the card of this event.
    func hidden(eventKey: String, kind: TebyanCardKind, now: Date = Date()) {
        let outcome = hide.hide(eventKey: eventKey, kind: kind.rawValue, now: now)
        store.save(hide, "hide")
        guard outcome != .ignored, outcome != .alreadyHidden else { return }
        record(.hidden, kind: kind)
        if case .askToStop(let k) = outcome { enqueue(.stop(kind: k)) }
    }

    func answerStop(kind: String, stop: Bool) {
        hide.answerStop(kind: kind, stop: stop)
        // «Stop» also switches the kind off in the settings page, where the person can switch it back on.
        if stop { settings.setCard(kind, on: false); store.save(settings, "settings") }
        store.save(hide, "hide")
        TebyanLiveController.shared.refresh()
    }

    // MARK: The person's switches (rule 7)

    func update(_ new: LiveCalmSettings) {
        let old = settings
        settings = new
        store.save(new, "settings")
        // A kind switched back on is no longer «stopped».
        for kind in TebyanCalm.kinds where !old.cardAllowed(kind: kind) && new.cardAllowed(kind: kind) { hide.resume(kind: kind) }
        store.save(hide, "hide")
        objectWillChange.send()
        TebyanLiveController.shared.refresh()
    }

    // MARK: Permission at its moment (rule 8)

    /// A moment that deserves a card happened while Live Activities are switched off: the first time only, ask. Never at launch.
    func noteWorthyMoment(activitiesEnabled: Bool) {
        let status: LivePermissionStatus = activitiesEnabled ? .allowed : .notDetermined
        guard permission.decide(worthyEvent: true, status: status) == .ask else { return }
        permission.recordAsked(now: Date())
        store.save(permission, "permission")
        enqueue(.enable)
    }

    func answerEnable(yes: Bool) {
        permission.recordAnswer(yes: yes)
        store.save(permission, "permission")
        if yes, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    // MARK: The questions (one at a time, only while the app is in front)

    private func enqueue(_ q: Question) {
        guard !pending.contains(q) else { return }
        pending.append(q)
        presentNext()
    }

    func presentNext() {
        guard UIApplication.shared.applicationState == .active, let q = pending.first, let top = Self.topController() else { return }
        pending.removeFirst()
        let en = KitConfig.english
        switch q {
        case .stop(let kind):
            let a = UIAlertController(
                title: en ? "Stop this card?" : "إيقاف هذه البطاقة؟",
                message: en ? "You hid this card three times. Stop showing it on the Lock Screen? You can turn it back on in More, under Lock Screen."
                            : "أخفيت هذه البطاقة ثلاث مرات. نوقف ظهورها على شاشة القفل؟ تعيدها متى شئت من «المزيد ‹ شاشة القفل».",
                preferredStyle: .alert)
            a.addAction(UIAlertAction(title: en ? "Stop it" : "أوقفها", style: .default) { _ in
                Task { @MainActor in TebyanCalmStore.shared.answerStop(kind: kind, stop: true); TebyanCalmStore.shared.presentNext() } })
            a.addAction(UIAlertAction(title: en ? "Keep it" : "أبقها", style: .cancel) { _ in
                Task { @MainActor in TebyanCalmStore.shared.answerStop(kind: kind, stop: false); TebyanCalmStore.shared.presentNext() } })
            top.present(a, animated: true)
        case .enable:
            let text = LivePermissionCopy.question(english: en)
            let a = UIAlertController(
                title: text.text,
                message: en ? "Live Activities are switched off for this app, so the waiting and reading cards cannot show."
                            : "بطاقات الشاشة الحيّة مغلقة لهذا التطبيق، فلا تظهر بطاقات الانتظار والقراءة.",
                preferredStyle: .alert)
            a.addAction(UIAlertAction(title: text.yes, style: .default) { _ in
                Task { @MainActor in TebyanCalmStore.shared.answerEnable(yes: true); TebyanCalmStore.shared.presentNext() } })
            a.addAction(UIAlertAction(title: text.notNow, style: .cancel) { _ in
                Task { @MainActor in TebyanCalmStore.shared.answerEnable(yes: false); TebyanCalmStore.shared.presentNext() } })
            top.present(a, animated: true)
        }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    // MARK: The settings page, mounted once (rule 7)

    func controlCenterModel() -> LiveControlCenterModel {
        let en = KitConfig.english
        let kinds = TebyanCardKind.allCases.map {
            LiveControlKind(kind: $0.rawValue, title: TebyanCardWords.kindTitle($0, english: en),
                            detail: TebyanCardWords.kindDetail($0, english: en), symbol: $0.symbol, hasAlert: false)
        }
        let tidy = TebyanCalm.normalised(settings)
        if tidy != settings { update(tidy) }
        return LiveControlCenterModel(kinds: kinds, settings: tidy, english: en) { TebyanCalmStore.shared.update($0) }
    }
}

/// «شاشة القفل»: the shared page with the app's own card on it, one main switch and the two kinds. Tebyan's cards never make a
/// sound and send no ordinary notification, so there are no sound or quiet-hours controls.
@available(iOS 16.2, *)
struct TebyanCardsScreen: View {
    @StateObject private var model = TebyanCalmStore.shared.controlCenterModel()

    var body: some View {
        let en = model.english
        LiveScreenPage(tint: ShellBrand.primary,
                       summary: en ? "A card appears while an answer is read aloud, or while you wait for it outside the app, and goes when it is over."
                                   : "تظهر بطاقة أثناء قراءة الجواب، أو حين تنتظره خارج التطبيق، وتختفي حين ينتهي.",
                       privacy: en ? "Your question and its answer are never shown." : "لا يظهر سؤالك ولا جوابه على البطاقة.",
                       model: model) {
            TebyanCardPreview(english: en)
        }
        // Switching off the last kind is switching the page off, so the main switch never says «on» for nothing.
        .onChange(of: model.settings) { settings in
            let tidy = TebyanCalm.normalised(settings)
            if tidy != settings { model.settings = tidy }
        }
    }
}

/// The real card (the widget's own `TebyanCardBody`) with a made-up clip. The buttons are pictures here.
@available(iOS 16.2, *)
private struct TebyanCardPreview: View {
    let english: Bool

    var body: some View {
        let now = Date()
        let state = TebyanListenState(category: english ? "Conduct" : "السلوك", english: english,
                                      start: now.addingTimeInterval(-48), duration: 135)
        TebyanCardBody(state: state, mode: .playing, driven: false, now: now) { action in
            TebyanActionLabel(action: action, mode: .playing, english: english)
        }
        .background(TebyanPalette.night, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
    }
}
#endif
