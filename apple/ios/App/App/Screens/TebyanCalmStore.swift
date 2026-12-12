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
                message: en ? "You hid this card three times. Stop showing it on the Lock Screen? You can turn it back on in Lock Screen cards, at the end of the Ask screen."
                            : "أخفيت هذه البطاقة ثلاث مرات. نوقف ظهورها على شاشة القفل؟ تعيدها متى شئت من «بطاقات شاشة القفل» في آخر شاشة «اسأل».",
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
        var strings: LiveControlStrings = en ? .english : .arabic
        strings.title = TebyanCardWords.pageTitle(english: en)
        let kinds = TebyanCardKind.allCases.map {
            LiveControlKind(kind: $0.rawValue, title: TebyanCardWords.kindTitle($0, english: en),
                            detail: TebyanCardWords.kindDetail($0, english: en), symbol: $0.symbol, hasAlert: false)
        }
        return LiveControlCenterModel(kinds: kinds, settings: settings, english: en, strings: strings) { TebyanCalmStore.shared.update($0) }
    }
}

/// The page: the kit's model and words, but only the cards section. Tebyan's cards never make a sound and send no ordinary
/// notification, so the kit's alert, quiet-hours and fallback sections would be dead switches and are not drawn. The kit is not edited.
@available(iOS 16.2, *)
struct TebyanCardsScreen: View {
    @StateObject private var model = TebyanCalmStore.shared.controlCenterModel()

    var body: some View {
        let strings = model.strings
        Form {
            Section {
                ForEach(model.kinds) { kind in
                    Toggle(isOn: model.cardBinding(kind.kind)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label { Text(verbatim: kind.title) } icon: { Image(systemName: kind.symbol ?? "rectangle") }
                            if let detail = kind.detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
            } header: { Text(verbatim: strings.cardsHeader) } footer: { Text(verbatim: strings.cardsFooter) }
        }
        .navigationTitle(Text(verbatim: strings.title))
        .environment(\.layoutDirection, model.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, Locale(identifier: model.english ? "en_US" : "ar_KW@numbers=latn"))
    }
}

/// The one row that opens the page: at the end of the Ask screen. The page has no search, help or bell of its own, so nothing is repeated.
@available(iOS 16.2, *)
struct TebyanCardsRow: View {
    var body: some View {
        NavigationLink {
            TebyanCardsScreen()
        } label: {
            Label(TebyanCardWords.pageTitle(english: KitConfig.english), systemImage: "lock.rectangle.on.rectangle")
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }
}
#endif
