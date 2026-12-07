import SwiftUI

// MARK: - The answer: five tabs, trust, report, related

private enum AnswerTab: String, CaseIterable, Identifiable {
    case quick, deep, age, steps, resources
    var id: String { rawValue }
    func title(_ en: Bool) -> String {
        switch self {
        case .quick: return en ? "Quick answer" : "الجواب السريع"
        case .deep: return en ? "Behaviour & context" : "تحليل السلوك والسياق"
        case .age: return en ? "By age" : "حسب العمر"
        case .steps: return en ? "Steps & exercises" : "خطوات وتمارين"
        case .resources: return en ? "Learn more" : "للاستزادة"
        }
    }
    var symbol: String {
        switch self {
        case .quick: return "checkmark.circle"
        case .deep: return "lightbulb"
        case .age: return "person.2"
        case .steps: return "list.bullet.clipboard"
        case .resources: return "books.vertical"
        }
    }
}

struct QuestionDetailScreen: View {
    let question: QawlQuestion
    @ObservedObject private var data = QawlData.shared
    @ObservedObject private var library = LibraryData.shared
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.tbEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tab: AnswerTab = .quick
    @State private var related: [QawlQuestion] = []
    @State private var doneSteps: Set<Int> = []
    @State private var reporting = false
    @State private var thanks = false
    @State private var toast: String?
    @State private var feedbackSent = false
    @State private var savingBusy = false
    @State private var feedbackBusy = false
    @State private var feedbackError: String?
    @StateObject private var voice = AnswerVoice()
    @StateObject private var shadow = ShadowModel()
    @StateObject private var gate = ConsentGate()

    private var trust: TTrust { TTrustLogic.trust(question) }
    private var audience: TTrustLogic.Audience { TTrustLogic.audience(question.ageGroups) }
    private var saved: Bool { library.isSaved(qawl: question.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                header
                trustBadge
                tabBar
                content
                    .id(tab)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                trustPanel
                if !related.isEmpty { relatedSection }
            }
            .padding(KitTheme.Space.l).tReadable(760)
            .animation(reduceMotion ? nil : KitMotion.spring, value: tab)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(en ? "Answer" : "الجواب")
        .background(KitBackdrop().ignoresSafeArea())
        .tToast($toast)
        .sheet(isPresented: $reporting) { ReportSheet(question: question) { thanks = true } }
        .sheet(isPresented: $gate.showConsent) { ConsentSheet(model: gate) }
        .onAppear { ShellContinuity.shared.answerOpened(id: question.id, title: question.question) }
        .onDisappear { voice.stop(); ShellContinuity.shared.answerClosed(id: question.id) }
        .onChange(of: question.id) { _ in voice.stop(); shadow.reset() }
        .task(id: question.id) {
            data.markViewed(question.id)
            related = await data.related(to: question.id)
            await library.load()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(question.question).font(.system(.title2, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            TFlow(spacing: 6) {
                if !question.category.isEmpty { KitChip(text: question.category) }
                if question.isHighRisk { KitChip(text: en ? "Sensitive" : "حساسية", tint: Color.kitDynamic(light: "#A6603F", dark: "#F0A184")) }
                if !question.ageGroups.isEmpty {
                    KitChip(text: (en ? "Ages: " : "الأعمار: ") + TTrustLogic.ageLine(question.ageGroups, english: en), tint: KitTheme.info)
                }
            }
            HStack(spacing: 10) {
                TSecondaryButton(title: saved ? (en ? "Saved" : "محفوظ") : (en ? "Save to library" : "حفظ في المكتبة"), symbol: saved ? "bookmark.fill" : "bookmark", tint: TTheme.gold) {
                    Task { await toggleSave() }
                }
                .accessibilityValue(saved ? (en ? "Saved" : "محفوظ") : "")
                readAloud
                ShareLink(item: shareText) {
                    Label(en ? "Share" : "مشاركة", systemImage: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(KitTheme.accent).background(Capsule().fill(KitTheme.accent.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(KitTheme.accent.opacity(0.35), lineWidth: 1))
                }
            }
            if case .failed(let m) = voice.phase {
                Label(m, systemImage: "exclamationmark.triangle").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.danger).multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
    }

    /// «استمع للجواب»: the page's own spoken answer, started only by this button (and stopped by it).
    @ViewBuilder private var readAloud: some View {
        switch voice.phase {
        case .preparing:
            TSecondaryButton(title: en ? "Preparing…" : "جارٍ التجهيز", symbol: "hourglass", tint: KitTheme.info) { voice.toggle(questionID: question.id, gate: gate, category: question.category, highRisk: question.isHighRisk) }
        case .playing:
            TSecondaryButton(title: en ? "Stop" : "إيقاف", symbol: "stop.circle", tint: KitTheme.info) { voice.toggle(questionID: question.id, gate: gate, category: question.category, highRisk: question.isHighRisk) }
        default:
            TSecondaryButton(title: en ? "Listen to the answer" : "استمع للجواب", symbol: "speaker.wave.2", tint: KitTheme.info) { voice.toggle(questionID: question.id, gate: gate, category: question.category, highRisk: question.isHighRisk) }
        }
    }

    private var shareText: String {
        en ? "An important question my child asked: \"\(question.question)\". Here is the best answer I found in Qawl Fasl:"
           : "سؤال مهم سأله طفلي: \"\(question.question)\". إليك أفضل جواب وجدته في قول فصل:"
    }

    private func toggleSave() async {
        guard !savingBusy else { return }
        savingBusy = true; defer { savingBusy = false }
        if saved {
            if await library.remove(qawl: question.id) { toast = en ? "Removed from your library" : "أُزيل من مكتبتك" }
        } else if await library.addQawl(question.id) {
            toast = en ? "Saved to your library" : "حُفظ في مكتبتك"
        }
        if let e = library.actionError { toast = nil; feedbackError = e }
    }

    // MARK: Trust

    private var trustBadge: some View {
        let (title, detail, tint, symbol): (String, String, Color, String) = {
            switch trust.badge {
            case .approved: return (en ? "Reviewed and approved" : "جواب مُراجَع ومعتمد", trust.reviewers.map { TText.isolate($0) }.joined(separator: en ? ", " : "، "), KitTheme.success, "checkmark.seal.fill")
            case .inReview: return (en ? "Under review" : "قيد المراجعة", en ? "Waiting for the review to be approved" : "بانتظار اعتماد المراجعة", KitTheme.warning, "hourglass")
            case .published: return (en ? "Published answer" : "جواب منشور", en ? "Review stages are not recorded for this answer yet" : "لم تُسجَّل مراحل المراجعة لهذا الجواب بعد", KitTheme.textSecondary, "doc.text")
            }
        }()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.title3).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    Text(detail).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if trust.hasReviewData {
                let labels = en ? ["Educational", "Religious", "Sources"] : ["التربوية", "الشرعية", "المصادر"]
                TFlow(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        KitChip(text: (trust.flags[i] ? "✓ " : "") + labels[i], tint: trust.flags[i] ? KitTheme.success : KitTheme.textSecondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }

    // MARK: Tabs

    private var tabBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AnswerTab.allCases) { t in
                        TPill(title: t.title(en), symbol: t.symbol, selected: tab == t) { tab = t }.id(t)
                    }
                }.padding(.vertical, 2).id(THScroll<EmptyView>.firstID)
            }
            .onAppear { DispatchQueue.main.async { proxy.scrollTo(THScroll<EmptyView>.firstID, anchor: .leading) } }
            .onChange(of: tab) { t in withAnimation { proxy.scrollTo(t, anchor: .center) } }
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .quick: quick
        case .deep: deep
        case .age: age
        case .steps: steps
        case .resources: resources
        }
    }

    private func block(_ title: String, symbol: String, tint: Color, text: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(tint)
            Text(text).font(emphasized ? .title3.weight(.semibold) : .body).foregroundStyle(KitTheme.textPrimary).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint.opacity(0.8)).frame(width: 3).padding(.vertical, 14) }
        .textSelection(.enabled)
    }

    private func nothing(_ ar: String, _ eng: String, symbol: String = "tray") -> some View {
        KitEmptyView(symbol: symbol, title: en ? eng : ar).frame(minHeight: 200)
    }

    private var quick: some View {
        VStack(spacing: KitTheme.Space.m) {
            Text(TTrustLogic.reassurance(audience, english: en)).font(.subheadline.italic()).foregroundStyle(KitTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !question.quickSummary.isEmpty { block(en ? "Quick summary" : "الملخص السريع", symbol: "lightbulb", tint: KitTheme.accent, text: question.quickSummary) }
            ShadowSection(questionID: question.id, model: shadow, gate: gate)
            if !question.sayThis.isEmpty { block(TTrustLogic.sayLabel(audience, english: en).replacingOccurrences(of: ":", with: ""), symbol: "quote.bubble", tint: KitTheme.success, text: question.sayThis, emphasized: true) }
            if !question.dontSayThis.isEmpty { block(en ? "Don't say" : "لا تقل", symbol: "hand.raised", tint: Color.kitDynamic(light: "#B3261E", dark: "#F0867F"), text: question.dontSayThis) }
            if !question.doThisNow.isEmpty { block(en ? "Do now" : "افعل الآن", symbol: "bolt", tint: TTheme.gold, text: question.doThisNow) }
            if question.quickSummary.isEmpty && question.sayThis.isEmpty && question.dontSayThis.isEmpty && question.doThisNow.isEmpty {
                nothing("لا يوجد جواب سريع لهذا السؤال بعد.", "No quick answer for this question yet.")
            }
        }
    }

    private var deep: some View {
        VStack(spacing: KitTheme.Space.m) {
            if !question.commonMistake.isEmpty { block(en ? "A common mistake to avoid" : "خطأ شائع احذره", symbol: "exclamationmark.triangle", tint: Color.kitDynamic(light: "#A6603F", dark: "#F0A184"), text: question.commonMistake) }
            if !question.educationalView.isEmpty { block(en ? "Strategic and psychological analysis" : "التحليل الاستراتيجي والنفسي", symbol: "brain.head.profile", tint: KitTheme.info, text: question.educationalView) }
            if !question.suggestedAnswer.isEmpty { block(en ? "A suggested answer" : "جواب استرشادي", symbol: "text.bubble", tint: TTheme.gold, text: question.suggestedAnswer) }
            if !question.religiousReference.isEmpty { block(en ? "Religious guidance" : "إضاءة شرعية وتوجيه محكم", symbol: "book.closed", tint: KitTheme.success, text: question.religiousReference) }
            if question.commonMistake.isEmpty && question.educationalView.isEmpty && question.suggestedAnswer.isEmpty && question.religiousReference.isEmpty {
                nothing("لا يوجد تحليل لهذا السؤال بعد.", "No analysis for this question yet.")
            }
        }
    }

    private var age: some View {
        VStack(spacing: KitTheme.Space.m) {
            if question.byAge.isEmpty { nothing("لا توجد نسخ حسب العمر لهذا السؤال.", "No age versions for this question.", symbol: "person.2") }
            ForEach(Array(question.byAge.enumerated()), id: \.offset) { _, v in
                block((en ? "Age: " : "عمر: ") + v.age, symbol: "person.crop.circle", tint: KitTheme.info, text: v.text)
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            if !question.practicalSteps.isEmpty {
                HStack {
                    TSectionHeader(title: en ? "Practical steps" : "خطوات عملية", symbol: "checkmark.circle", tint: KitTheme.success)
                    Text(verbatim: "\(doneSteps.count)/\(question.practicalSteps.count)").font(.footnote.monospacedDigit().weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                }
                ProgressView(value: Double(doneSteps.count), total: Double(max(1, question.practicalSteps.count))).tint(KitTheme.success)
                    .accessibilityLabel(en ? "Your progress in the steps" : "تقدّمك في الخطوات")
                ForEach(Array(question.practicalSteps.enumerated()), id: \.offset) { i, s in
                    Button {
                        KitHaptics.select()
                        if doneSteps.contains(i) { doneSteps.remove(i) } else { doneSteps.insert(i) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: doneSteps.contains(i) ? "checkmark.circle.fill" : "circle").font(.title3)
                                .foregroundStyle(doneSteps.contains(i) ? KitTheme.success : KitTheme.textSecondary)
                            Text(s).font(.body).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineSpacing(4)
                                .strikethrough(doneSteps.contains(i), color: KitTheme.textSecondary)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).kitCard(padding: KitTheme.Space.m)
                    }
                    .buttonStyle(KitPress())
                    .accessibilityAddTraits(doneSteps.contains(i) ? [.isSelected] : [])
                }
            }
            if !question.exercises.isEmpty {
                TSectionHeader(title: en ? "Practical exercises" : "تمارين تطبيقية", symbol: "figure.mind.and.body", tint: TTheme.gold).padding(.top, 6)
                ForEach(Array(question.exercises.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).kitCard(padding: KitTheme.Space.m)
                }
            }
            if !question.whenToWorry.isEmpty {
                block(en ? "When to ask for a specialist" : "متى أطلب التدخل المختص؟", symbol: "stethoscope", tint: Color.kitDynamic(light: "#B3261E", dark: "#F0867F"), text: question.whenToWorry)
            }
            if question.practicalSteps.isEmpty && question.exercises.isEmpty && question.whenToWorry.isEmpty {
                nothing("لا توجد خطوات لهذا السؤال بعد.", "No steps for this question yet.", symbol: "list.bullet.clipboard")
            }
        }
    }

    private var resources: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            ForEach(Array(question.resources.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: resourceSymbol(r.type)).foregroundStyle(KitTheme.accent)
                        Text(r.title).font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                    }
                    if !r.detail.isEmpty { Text(r.detail).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                    if let url = r.url {
                        TSecondaryButton(title: en ? "Open" : "افتح", symbol: "arrow.up.forward.square") { tOpen(url) }
                    } else {
                        Text(en ? "Available in libraries" : "متوفر في المكتبات").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).kitCard()
            }
            if !question.closingThought.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(en ? "A closing thought" : "ومضة ختامية").font(.system(.headline, design: .serif).italic()).foregroundStyle(TTheme.gold)
                    Text(question.closingThought).font(.system(.title3, design: .serif)).foregroundStyle(KitTheme.textPrimary).lineSpacing(5)
                }
                .frame(maxWidth: .infinity, alignment: .leading).kitCard()
            }
            if question.resources.isEmpty && question.closingThought.isEmpty { nothing("لا توجد مراجع إضافية.", "No further reading.", symbol: "books.vertical") }
            feedback
        }
    }

    private func resourceSymbol(_ t: String) -> String {
        switch t { case "video": return "play.rectangle"; case "book": return "book"; case "study": return "doc.text.magnifyingglass"; default: return "globe" }
    }

    /// The library's rules let only the admin write to a question's record, so nobody else is shown a button that would be refused.
    @ViewBuilder private var feedback: some View {
        if native.canWrite && QawlData.validID(question.id) {
            VStack(spacing: 10) {
                Text(en ? "Was this answer useful for your situation?" : "هل وجدت هذه الإجابة مفيدة لموقفك؟").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                if feedbackSent {
                    Label(en ? "Thank you, your opinion helps." : "شكراً لمساهمتك، رأيك يهمنا.", systemImage: "heart.fill").foregroundStyle(KitTheme.success).font(.subheadline.weight(.semibold))
                } else {
                    TFlow(spacing: 8) {
                        ForEach([("positive", en ? "Yes, very" : "نعم، جداً"), ("partial", en ? "Partly" : "جزئياً"), ("negative", en ? "Not really" : "لا")], id: \.0) { f in
                            TSecondaryButton(title: f.1) { Task { await sendFeedback(f.0) } }
                        }
                    }
                }
                if let e = feedbackError { Text(e).font(.footnote).foregroundStyle(KitTheme.danger) }
            }
            .frame(maxWidth: .infinity).kitCard()
        }
    }

    private func sendFeedback(_ type: String) async {
        guard !feedbackBusy, !feedbackSent else { return }
        feedbackBusy = true; defer { feedbackBusy = false }
        do { try await data.feedback(id: question.id, type: type); feedbackSent = true; KitHaptics.success() }
        catch let e as KitError { feedbackError = e.message } catch {}
    }

    // MARK: Trust panel

    private var trustPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            TSectionHeader(title: en ? "Verify this answer" : "التحقق من الجواب", symbol: "checkmark.shield")
            if !trust.sources.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(trust.sources.count > 1 ? (en ? "Sources" : "المصادر") : (en ? "Source" : "المصدر")).font(.footnote.weight(.bold)).foregroundStyle(KitTheme.accent)
                    ForEach(Array(trust.sources.enumerated()), id: \.offset) { _, s in
                        if let u = s.url {
                            Button { tOpen(u) } label: { Text(s.title).underline().multilineTextAlignment(.leading) }.font(.subheadline.weight(.semibold)).foregroundStyle(TTheme.gold)
                        } else { Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary) }
                    }
                }
            }
            if trust.approved {
                labeled(en ? "Reviewed by" : "راجعه", trust.reviewers.map { TText.isolate($0) }.joined(separator: en ? ", " : "، "))
                if let d = trust.reviewedAt { labeled(en ? "Last review" : "آخر مراجعة", TTrustLogic.reviewDate(d, english: en)) }
            }
            Divider()
            HStack {
                Text(en ? "Noticed something inaccurate? We review every report." : "لاحظت معلومة غير دقيقة؟ نراجع كل بلاغ.").font(.footnote).foregroundStyle(KitTheme.textSecondary)
                Spacer(minLength: 8)
                TSecondaryButton(title: en ? "Report" : "بلّغ", symbol: "flag", tint: KitTheme.warning) { reporting = true }
            }
            if thanks { Label(en ? "Thank you, the team will review your report." : "شكراً لك، وصل بلاغك وسيراجعه الفريق.", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.success) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
    }

    private func labeled(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.footnote.weight(.bold)).foregroundStyle(KitTheme.accent)
            Text(v).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
        }
    }

    // MARK: Related

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.s) {
            TSectionHeader(title: en ? "Other parents also asked" : "أهالي آخرون سألوا أيضاً", symbol: "person.2")
            ForEach(related.prefix(5)) { r in
                NavigationLink(value: QawlRoute.question(r)) {
                    HStack {
                        Text(r.question).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                        Spacer(minLength: 6)
                        Image(systemName: en ? "chevron.right" : "chevron.left").font(.footnote.weight(.semibold)).foregroundStyle(TTheme.gold)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).kitCard(padding: KitTheme.Space.m)
                }.buttonStyle(KitPress())
            }
        }
    }
}

// MARK: - Report an error

struct ReportSheet: View {
    let question: QawlQuestion
    var sent: () -> Void
    @ObservedObject private var data = QawlData.shared
    @Environment(\.tbEnglish) private var en
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var contact = ""
    @State private var sending = false
    @State private var error: String?

    /// A report with nothing written in it says nothing: the button waits for the note.
    private var ready: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(question.question).font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary).lineLimit(3)
                }
                    .listRowBackground(KitTheme.surface)
                Section(en ? "What looks inaccurate?" : "ما الذي تراه غير دقيق؟") {
                    TextField(en ? "Write your note" : "اكتب ملاحظتك", text: $note, axis: .vertical).lineLimit(4...8)
                        .onChange(of: note) { if $0.count > 1000 { note = String($0.prefix(1000)) } }
                    HStack { Spacer(); Text(verbatim: "\(note.count)/1000").font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary) }
                }
                    .listRowBackground(KitTheme.surface)
                Section(en ? "How can we reach you? (optional)" : "كيف نتواصل معك؟ (اختياري)") {
                    TextField(en ? "Email or phone" : "بريد أو هاتف", text: $contact).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                        .onChange(of: contact) { if $0.count > 200 { contact = String($0.prefix(200)) } }
                }
                    .listRowBackground(KitTheme.surface)
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(KitTheme.danger).font(.footnote) }.listRowBackground(KitTheme.surface) }
                Section {
                    TPrimaryButton(title: en ? "Send the report" : "أرسل البلاغ", symbol: "paperplane", busy: sending, enabled: ready) { Task { await send() } }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(KitBackdrop().ignoresSafeArea())
            .navigationTitle(en ? "Report an error" : "بلّغ عن خطأ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(en ? "Close" : "إغلاق") { dismiss() } } }
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .presentationDetents([.medium, .large])
    }

    private func send() async {
        sending = true; error = nil
        defer { sending = false }
        do { try await data.report(question: question, note: note, contact: contact); KitHaptics.success(); sent(); dismiss() }
        catch let e as KitError { self.error = e.message; KitHaptics.error() }
        catch {}
    }
}
