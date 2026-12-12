import SwiftUI

// MARK: - اسأل تبيان (the Oracle)

@MainActor
final class AskModel: ObservableObject {
    enum Phase: Equatable { case idle, running, done(String), failed(String) }

    @Published var persona = "student"
    @Published var input = ""
    @Published private(set) var phase = Phase.idle
    /// The question the shown answer was made for (what a save keeps).
    @Published private(set) var askedText = ""
    @Published private(set) var askedPersona = "student"
    @Published var consent: TConsent?
    @Published var showConsent = false
    @Published var declined = false
    private var task: Task<Void, Never>?

    private var native: TebyanNative { TebyanNative.shared }

    var running: Bool { phase == .running }
    var canRun: Bool { TOracle.canRun(input) && !running }

    func run() {
        guard canRun else { return }
        KitHaptics.tap()
        task?.cancel()
        task = Task { await start() }
    }

    func cancel() { task?.cancel(); if running { phase = .idle; TebyanLive.shared.answerEnded(success: false) } }

    private func start() async {
        declined = false
        // Apple 5.1.1(i): nothing leaves the device for the AI before the person agrees, and the page records that agreement.
        if !native.aiConsent && !native.demo {
            // Read the page's answer afresh every time: an agreement withdrawn on the web since the last read must not be taken as given.
            do { consent = try await native.api.get("/native/ai-consent", as: TConsent.self) }
            catch let e as KitError { if e != .cancelled { phase = .failed(e.message) }; return }
            catch { return }
            // Never an empty agreement: the words must have arrived.
            guard let c = consent, !c.text.title.isEmpty else { consent = nil; phase = .failed(KitError.offline.message); return }
            if c.granted { await ask(); return }
            showConsent = true; return
        }
        await ask()
    }

    func accept() async {
        showConsent = false
        _ = try? await native.api.send("POST", "/native/ai-consent", json: ["granted": true], as: TConsent.self)
        await ask()
    }

    func decline() async {
        showConsent = false; declined = true
        _ = try? await native.api.send("POST", "/native/ai-consent", json: ["granted": false], as: TConsent.self)
    }

    private func ask() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        phase = .running
        let p = persona
        // The wait for the answer: a Lock Screen card shows only if it lasts or the person leaves the app (nothing of the question is on it).
        TebyanLive.shared.answerStarted()
        var delivered = false
        defer { TebyanLive.shared.answerEnded(success: delivered) }
        do {
            let a = try await native.api.send("POST", "/native/oracle", json: ["input": String(text.prefix(2000)), "persona": p], as: TOracleAnswer.self)
            guard !Task.isCancelled else { return }
            if a.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                phase = .failed(KitConfig.say("لم يصل جواب. أعد المحاولة.", "No answer came back. Try again."))
            } else {
                askedText = text; askedPersona = p; phase = .done(a.text); delivered = true; KitHaptics.success()
            }
        } catch let e as KitError {
            guard e != .cancelled else { return }
            phase = .failed(e.message); KitHaptics.error()
        } catch { phase = .failed(KitError.server(0, nil).message) }
    }
}

struct AskScreen: View {
    @StateObject private var model = AskModel()
    @ObservedObject private var native = TebyanNative.shared
    @ObservedObject private var library = LibraryData.shared
    @Environment(\.tbEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var toast: String?

    var body: some View {
        TStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: KitTheme.Space.l) {
                        hero
                        modes
                        personas
                        composer
                        if model.declined { declinedNote }
                        result.id("result")
                        #if canImport(ActivityKit) && os(iOS)
                        if #available(iOS 16.2, *) { TebyanCardsRow() }
                        #endif
                    }
                    .padding(KitTheme.Space.l).tReadable(760)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: model.phase) { p in
                    if case .done = p { withAnimation { proxy.scrollTo("result", anchor: .top) } }
                }
            }
            .navigationTitle(en ? "Ask Tebyan" : "اسأل تبيان")
            .tInlineTitle()
            .toolbar { TMenu(screen: .ask) {} }
            .tToast($toast)
            .sheet(isPresented: $model.showConsent) { ConsentSheet(model: model).tMacSheetSize(minWidth: 520, idealWidth: 620, minHeight: 560, idealHeight: 680) }
        }
        .task { await library.load() }
        .onAppear { takeSeed(); takeFocus(); offerDraft() }
        .onDisappear { ShellContinuity.shared.askClosed() }
        .onChange(of: native.askSeed) { _ in takeSeed() }
        .onChange(of: native.askFocusPending) { _ in takeFocus() }
        .onChange(of: model.input) { _ in offerDraft() }
        .onChange(of: model.persona) { _ in offerDraft() }
    }

    /// Handoff: the question being written can be continued on the person's other device, into the same field.
    private func offerDraft() { ShellContinuity.shared.askDraftChanged(text: model.input, persona: model.persona) }

    /// Asked for from outside (the Control Center control, the Mac's ask field): the caret goes to the question field.
    private func takeFocus() {
        guard native.askFocusPending else { return }
        native.askFocusPending = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { focused = true }
    }

    private func takeSeed() {
        guard let s = native.askSeed, !s.isEmpty else { return }
        model.input = s
        native.askSeed = nil
        if let p = native.askPersonaSeed { model.persona = p; native.askPersonaSeed = nil }
    }

    private var hero: some View {
        THero {
            VStack(alignment: .leading, spacing: 8) {
                Label(en ? "Counselor" : "المستشار", systemImage: "sparkles").font(.footnote.weight(.bold)).foregroundStyle(Color(kitHex: "#F2D58E"))
                Text(en ? "Total guidance for your own perspective" : "استشارة شاملة لمنظورك الشخصي")
                    .font(.system(.title2, design: .serif).weight(.bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(en ? "Pick who should answer, write your question in any dialect, and press Run."
                        : "اختر من تريد أن يجيبك، واكتب سؤالك بأي لهجة، ثم اضغط «تشغيل».")
                    .font(.subheadline).foregroundStyle(Color.white.opacity(0.86))
            }
        }.kitReveal()
    }

    /// The door's six answer styles. «مستشار» answers here; the other five open the web door on that style with the
    /// question written in its field. Nothing is sent from either: the person presses the style's own button there, and the
    /// page asks for the AI consent first, exactly as on the web.
    private var modes: some View {
        VStack(alignment: .leading, spacing: 8) {
            TSectionHeader(title: en ? "Answer style" : "أسلوب الجواب", symbol: "wand.and.stars")
            TFlow(spacing: 8) {
                ForEach(TAskModes.all) { m in
                    TPill(title: m.label(english: en), symbol: m.symbol, selected: m.isNative, tint: TTheme.tone(0)) {
                        guard !m.isNative else { return }
                        native.openAskStyle(m.id, text: model.input)
                    }
                    .accessibilityHint(m.hint(english: en) + (m.isNative ? "" : (en ? ". Opens on the web page; nothing is sent." : ". يفتح في صفحة الويب، ولا يُرسَل شيء.")))
                }
            }
            Text(en ? "Counsel answers here. The other styles open in the web page with your question written in, and nothing is sent until you press there."
                    : "المستشار يجيبك هنا. الأساليب الأخرى تفتح في صفحة الويب وسؤالك مكتوب فيها، ولا يُرسَل شيء حتى تضغط هناك.")
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var personas: some View {
        VStack(alignment: .leading, spacing: 8) {
            TSectionHeader(title: en ? "Answer as" : "يجيبك بصفة", symbol: "person.crop.circle")
            TFlow(spacing: 8) {
                ForEach(TOracle.personas) { p in
                    TPill(title: p.label(english: en), selected: model.persona == p.id, tint: TTheme.tone(0)) { model.persona = p.id }
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 12) {
            TextField("", text: $model.input, prompt: Text(en ? "Ask Tebyan in any dialect…" : "اسأل تبيان بأي لهجة...").foregroundColor(KitTheme.textSecondary), axis: .vertical)
                .lineLimit(3...8)
                .multilineTextAlignment(.leading)
                .focused($focused)
                .font(.body).foregroundStyle(KitTheme.textPrimary)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KitTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(focused ? KitTheme.accent : KitTheme.separator, lineWidth: focused ? 1.6 : 1))
                .onChange(of: model.input) { if $0.count > 2000 { model.input = String($0.prefix(2000)) } }
            HStack(spacing: 10) {
                TPrimaryButton(title: model.running ? (en ? "Thinking…" : "جاري التفكير…") : (en ? "Run" : "تشغيل"), symbol: model.running ? nil : "play.fill", busy: model.running, enabled: model.canRun) {
                    focused = false; model.run()
                }
                if model.running {
                    TSecondaryButton(title: en ? "Stop" : "إيقاف", symbol: "stop.fill") { model.cancel() }
                }
            }
            Text(en ? "Your question is sent to an AI service only after you agree." : "لا يُرسَل سؤالك إلى خدمة الذكاء الاصطناعي إلا بعد موافقتك.")
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .kitCard()
    }

    private var declinedNote: some View {
        Label(model.consent?.text.declinedNote.isEmpty == false ? model.consent!.text.declinedNote : (en ? "Nothing was sent. AI answers need your agreement; the library and the other sections remain available." : "لم يُرسَل شيء. تحتاج إجابات الذكاء الاصطناعي إلى موافقتك، وما زالت المكتبة وبقية الأقسام متاحة لك."), systemImage: "hand.raised")
            .font(.subheadline).foregroundStyle(KitTheme.textPrimary).frame(maxWidth: .infinity, alignment: .leading).kitCard()
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        switch model.phase {
        case .idle:
            if !model.declined {
                VStack(spacing: 10) {
                    Image(systemName: "text.bubble").font(.system(size: 36, weight: .light)).foregroundStyle(KitTheme.accent.opacity(0.8))
                    Text(en ? "Write your question, pick a perspective, then press Run." : "اكتب سؤالك، واختر من تريد أن يجيبك، ثم اضغط «تشغيل».")
                        .font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.vertical, 28)
            }
        case .running:
            ThinkingView().transition(.opacity)
        case .failed(let message):
            VStack(spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.danger).multilineTextAlignment(.leading)
                TSecondaryButton(title: en ? "Try again" : "أعد المحاولة", symbol: "arrow.clockwise") { model.run() }
            }
            .frame(maxWidth: .infinity, alignment: .leading).kitCard()
            .accessibilityElement(children: .combine)
        case .done(let text):
            answer(text)
        }
    }

    private func answer(_ text: String) -> some View {
        let saved = library.isSaved(oracle: text)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(en ? "The answer" : "الجواب", systemImage: "sparkles").font(.headline).foregroundStyle(TTheme.tone(0))
                Spacer()
                ShareLink(item: text) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                    .accessibilityLabel(en ? "Share" : "مشاركة")
            }
            TBlocksView(blocks: TMarkdown.blocks(text), accent: TTheme.tone(0))
            Divider()
            Text(en ? "Take this idea further" : "خذ هذه الفكرة أبعد").font(.footnote.weight(.bold)).foregroundStyle(KitTheme.textSecondary)
            TFlow(spacing: 8) {
                TSecondaryButton(title: en ? "Time Machine" : "آلة الزمن", symbol: "clock.arrow.circlepath") { native.openInPage("timemachine", context: model.askedText) }
                TSecondaryButton(title: en ? "Simulator" : "المحاكي", symbol: "flask") { native.openInPage("simulation", context: model.askedText) }
                TSecondaryButton(title: en ? "Mind map" : "الخريطة الذهنية", symbol: "point.3.connected.trianglepath.dotted") { native.openInPage("mindmap", context: model.askedText) }
            }
            HStack {
                Spacer()
                TSecondaryButton(title: saved ? (en ? "Saved" : "محفوظ") : (en ? "Save to library" : "إضافة للمكتبة"), symbol: saved ? "bookmark.fill" : "bookmark", tint: TTheme.gold) {
                    Task {
                        if saved { if await library.remove(oracle: text) { toast = en ? "Removed from your library" : "أُزيل من مكتبتك" } }
                        else if await library.addOracle(question: model.askedText, content: text, persona: model.askedPersona) { toast = en ? "Saved to your library" : "حُفظ في مكتبتك" }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
    }
}

/// Calm waiting: three slow pulses (still, with Reduce Motion).
private struct ThinkingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tbEnglish) private var en
    @State private var on = false
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(TTheme.tone(0)).frame(width: 12, height: 12)
                        .scaleEffect(on && !reduceMotion ? 1.0 : 0.6).opacity(on || reduceMotion ? 1 : 0.4)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever().delay(Double(i) * 0.18), value: on)
                }
            }
            Text(en ? "Analysing your question and composing the answer…" : "جاري تحليل سؤالك وترتيب الجواب…").font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 32).kitCard()
        .onAppear { on = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(en ? "Analysing your question" : "جاري تحليل السؤال")
    }
}

// MARK: - The consent sheet (Apple 5.1.1(i)); the words are the page's own

struct ConsentSheet<Host: ConsentHost>: View {
    @ObservedObject var model: Host
    @Environment(\.tbEnglish) private var en
    var body: some View {
        let t = model.consent?.text ?? TConsentText()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "hand.raised.square").font(.system(size: 44, weight: .light)).foregroundStyle(KitTheme.accent)
                    Text(t.title).font(.title3.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    Text(t.intro).font(.body).foregroundStyle(KitTheme.textPrimary)
                    section(t.whatTitle) { ForEach(t.what, id: \.self) { w in Label { Text(w) } icon: { Image(systemName: "circle.fill").font(.system(size: 6)) }.font(.subheadline) } }
                    Text(t.notSent).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.success)
                    section(t.whoTitle) { Text(t.who).font(.subheadline) }
                    section(t.whyTitle) { Text(t.why).font(.subheadline) }
                    Button { tOpen(URL(string: model.consent?.policyPath ?? "/privacy-policy.html", relativeTo: TebyanConfig.baseURL)?.absoluteURL) } label: {
                        Text(t.policyLead + " " + t.policy).font(.subheadline.weight(.semibold)).underline()
                    }
                    VStack(spacing: 10) {
                        TPrimaryButton(title: t.accept.isEmpty ? (en ? "Agree and continue" : "أوافق وأتابع") : t.accept, symbol: "checkmark") { Task { await model.accept() } }
                        Button(t.decline.isEmpty ? (en ? "No, thanks" : "لا، شكراً") : t.decline) { Task { await model.decline() } }
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(KitTheme.textPrimary)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 1.2))
                    }
                }
                .padding(KitTheme.Space.l).tReadable(640)
            }
            .background(KitBackdrop().ignoresSafeArea())
            .tInlineTitle()
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .interactiveDismissDisabled()
        .presentationDetents([.large])
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ body: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.weight(.bold)).foregroundStyle(KitTheme.accent)
            body().foregroundStyle(KitTheme.textPrimary)
        }
    }
}
