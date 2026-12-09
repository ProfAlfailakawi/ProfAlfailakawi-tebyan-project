import UIKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - «اشرح لي في تبيان»: selected text → a sheet → (consent + «اشرح») → the explanation, in the sheet
//
// Nothing leaves the device until the person turns on the consent switch and presses «اشرح». The containing app is
// never opened (no responder-chain tricks; `extensionContext.open` does not work in a Share extension anyway).
// Text only; no web view; one small ephemeral request. No usable pass from the app (signed out, or its token expired) → «افتح تبيان مرة ثم أعد المحاولة».

final class ShareViewController: UIViewController {
    private var model: ShareModel?

    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel(items: extensionContext?.inputItems as? [NSExtensionItem] ?? [])
        self.model = model
        let english = model.english
        let root = ShareSheet(model: model) { [weak self] in self?.finish() }
            .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
            .environment(\.locale, Locale(identifier: english ? "en" : "ar"))
            .tint(Color(red: 53 / 255, green: 83 / 255, blue: 154 / 255))
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        model.load()
    }

    private func finish() {
        model?.cancel()
        extensionContext?.completeRequest(returningItems: nil)
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase: Equatable { case loading, signedOut, noText, ready, sending, answer(String), failed(String) }

    @Published var phase: Phase = .loading
    @Published var consent = false
    @Published private(set) var text = ""
    @Published private(set) var clipped = false

    let english: Bool
    private let items: [NSExtensionItem]
    private var task: Task<Void, Never>?

    init(items: [NSExtensionItem]) {
        self.items = items
        english = TebyanShareKeychain.read()?.english ?? false
    }

    /// The app's pass, read again each time (the app may have renewed it meanwhile); nil when missing or expired.
    private func usablePass() -> TebyanSharePass? {
        guard let pass = TebyanShareKeychain.read(), pass.usable() else { return nil }
        return pass
    }

    func say(_ ar: String, _ en: String) -> String { english ? en : ar }

    func load() {
        guard usablePass() != nil else { phase = .signedOut; return }
        Task {
            let raw = await Self.sharedText(items)
            let c = TebyanExplain.clip(raw ?? "")
            text = c.text; clipped = c.clipped
            phase = c.text.isEmpty ? .noText : .ready
        }
    }

    /// The selection as plain text: the item's own text, else the first plain-text attachment.
    private static func sharedText(_ items: [NSExtensionItem]) async -> String? {
        for item in items {
            if let s = item.attributedContentText?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let s = await load(provider), !s.isEmpty { return s }
            }
        }
        return nil
    }

    private static func load(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { done in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let s = item as? String { done.resume(returning: s) }
                else if let d = item as? Data { done.resume(returning: String(data: d, encoding: .utf8)) }
                else if let a = item as? NSAttributedString { done.resume(returning: a.string) }
                else { done.resume(returning: nil) }
            }
        }
    }

    /// Only after the switch is on and «اشرح» is pressed.
    func explain() {
        guard consent, phase == .ready || isFailed else { return }
        guard let pass = usablePass() else { phase = .signedOut; return }
        guard let request = TebyanExplain.request(text: text, english: english, idToken: pass.idToken) else { return }
        phase = .sending
        task = Task {
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch TebyanExplain.outcome(status: status, data: data) {
                case .answer(let a): phase = .answer(a)
                case .busy: phase = .failed(say("تبيان مشغول الآن. حاول بعد قليل.", "Tebyan is busy right now. Try again shortly."))
                case .expired: phase = .signedOut
                case .failed: phase = .failed(say("تعذّر الشرح الآن. حاول مرة أخرى.", "Could not explain it right now. Please try again."))
                }
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                phase = .failed(say("تحقّق من اتصالك بالإنترنت ثم حاول مرة أخرى.", "Check your internet connection, then try again."))
            }
        }
    }

    var isFailed: Bool { if case .failed = phase { return true } else { return false } }

    func cancel() { task?.cancel(); task = nil }
}

struct ShareSheet: View {
    @ObservedObject var model: ShareModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(20)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .navigationTitle(model.say("اشرح لي في تبيان", "Explain in Tebyan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.say("إغلاق", "Close"), action: close)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        case .signedOut:
            notice(symbol: "person.crop.circle.badge.exclamationmark",
                   title: model.say("افتح تبيان مرة ثم أعد المحاولة", "Open Tebyan once, then try again"),
                   detail: model.say("افتح تطبيق تبيان وأنت مسجّل الدخول، ثم شارك النص من جديد.", "Open the Tebyan app while signed in, then share the text again."))
        case .noText:
            notice(symbol: "text.badge.xmark",
                   title: model.say("لا يوجد نص", "No text"),
                   detail: model.say("حدّد نصاً ثم اختر «اشرح لي في تبيان» من قائمة المشاركة.", "Select some text, then choose «Explain in Tebyan» from the share menu."))
        case .ready, .sending, .failed:
            sharedText
            consentBox
            if case .failed(let message) = model.phase {
                Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
            }
            if model.phase == .sending {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(model.say("يكتب تبيان الشرح…", "Tebyan is writing…")).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            } else {
                Button(action: model.explain) {
                    Text(model.say("اشرح", "Explain")).font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.consent)
            }
        case .answer(let answer):
            sharedText
            VStack(alignment: .leading, spacing: 8) {
                Text(model.say("الشرح", "Explanation")).font(.headline)
                Text(Self.markdown(answer)).textSelection(.enabled)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
            Text(model.say("شرح مولَّد بالذكاء الاصطناعي، وقد يكون ناقصاً. راجعه قبل الاعتماد عليه.", "AI-generated; it may be incomplete. Check it before relying on it."))
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button { UIPasteboard.general.string = answer } label: { Label(model.say("نسخ الشرح", "Copy"), systemImage: "doc.on.doc") }
                    .buttonStyle(.bordered)
                Spacer()
                Button(model.say("تم", "Done"), action: close).buttonStyle(.borderedProminent)
            }
        }
    }

    private var sharedText: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.say("النص", "Text")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(model.text).lineLimit(10).frame(maxWidth: .infinity, alignment: .leading)
            if model.clipped {
                Text(model.say("يُشرح أول \(TebyanExplain.maxCharacters) حرف فقط.", "Only the first \(TebyanExplain.maxCharacters) characters are explained."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
    }

    private var consentBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.say(
                "لا يُرسَل شيء قبل أن توافق وتضغط «اشرح». عندها يُرسَل هذا النص وحده عبر خادم تبيان إلى Google (واجهة Gemini) لتوليد الشرح، ولا يُرسَل بريدك ولا معرّف حسابك. التفاصيل في سياسة الخصوصية على موقع تبيان.",
                "Nothing is sent until you agree and press «Explain». Then only this text goes through the Tebyan server to Google (the Gemini API) to write the explanation; your email and account ID are not sent. Details are in the privacy policy on the Tebyan website."))
                .font(.footnote).foregroundStyle(.secondary)
            Toggle(model.say("أوافق على إرسال هذا النص لشرحه", "I agree to send this text to be explained"), isOn: $model.consent)
                .font(.callout.weight(.semibold))
                .disabled(model.phase == .sending)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.secondary.opacity(0.25)))
    }

    private func notice(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(.tint)
            Text(title).font(.title3.weight(.bold)).multilineTextAlignment(.center)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
