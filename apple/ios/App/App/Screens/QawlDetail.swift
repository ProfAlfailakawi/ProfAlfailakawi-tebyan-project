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
            TDuoPanes(maxWidth: 760) {
                header
                trustBadge
                AnswerHubMap(question: question, trust: trust) { target in
                    switch target {
                    case .quick: tab = .quick
                    case .age: tab = .age
                    case .steps: tab = .steps
                    case .resources: tab = .resources
                    }
                }
            } second: {
                tabBar
                content
                    .id(tab)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                trustPanel
                if !related.isEmpty { relatedSection }
            }
            .animation(reduceMotion ? nil : KitMotion.spring, value: tab)
        }
        .tInlineTitle()
        .navigationTitle(en ? "Answer" : "الجواب")
        .background(KitBackdrop().ignoresSafeArea())
        .tToast($toast)
        .sheet(isPresented: $reporting) { ReportSheet(question: question) { thanks = true }.tMacSheetSize() }
        .sheet(isPresented: $gate.showConsent) { ConsentSheet(model: gate).tMacSheetSize(minWidth: 520, idealWidth: 620, minHeight: 560, idealHeight: 680) }
        .onAppear { ShellContinuity.shared.answerOpened(id: question.id, title: question.question) }
        .onDisappear { voice.stop(); ShellContinuity.shared.answerClosed(id: question.id) }
        .onChange(of: question.id) { _ in voice.stop(); shadow.reset() }
        .task(id: question.id) {
            data.markViewed(question.id)
            data.countView(question.id)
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
            TFlow(spacing: 10) {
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
        case .paused:
            // Paused from the Lock Screen or the Island: continue, or stop for good.
            TSecondaryButton(title: en ? "Resume" : "استئناف", symbol: "play.circle", tint: KitTheme.info) { voice.resume() }
            TSecondaryButton(title: en ? "Stop" : "إيقاف", symbol: "stop.circle", tint: KitTheme.info) { voice.stop() }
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
            if trust.hasReviewData { ReviewStepper(states: TTrustLogic.reviewSteps(trust), labels: TTrustLogic.reviewLabels(english: en)) }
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

    /// The web's DnaTimeline: one node per age on a vertical line, the answer growing with the child.
    @ViewBuilder private var age: some View {
        if question.byAge.isEmpty { nothing("لا توجد نسخ حسب العمر لهذا السؤال.", "No age versions for this question.", symbol: "person.2") }
        else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(question.byAge.enumerated()), id: \.offset) { i, v in
                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 0) {
                            Circle().fill(TTheme.tone(0)).frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(KitTheme.surface, lineWidth: 3))
                                .padding(.top, 4)
                            if i < question.byAge.count - 1 {
                                Rectangle().fill(TTheme.tone(0).opacity(0.25)).frame(width: 2).frame(maxHeight: .infinity)
                            }
                        }
                        .frame(width: 14)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text((en ? "Age: " : "عمر: ") + v.age).font(.headline).foregroundStyle(TTheme.tone(0))
                            Text(v.text).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                        .padding(.bottom, i < question.byAge.count - 1 ? KitTheme.Space.l : 0)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard()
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
                    TextField(en ? "Email or phone" : "بريد أو هاتف", text: $contact).tContactField()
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
            .tInlineTitle()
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

// MARK: - Review stepper (DnaStepper): التربوية → الشرعية → المصادر → معتمد

private struct ReviewStepper: View {
    let states: [TStepState]
    let labels: [String]
    @Environment(\.tbEnglish) private var en

    private func tint(_ s: TStepState) -> Color {
        switch s { case .done: return KitTheme.success; case .current: return KitTheme.warning; case .pending: return KitTheme.textSecondary }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(states.enumerated()), id: \.offset) { i, st in
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        Rectangle().fill(i == 0 ? Color.clear : tint(states[i - 1] == .done ? .done : .pending).opacity(0.5)).frame(height: 2)
                        ZStack {
                            Circle().fill(st == .done ? tint(st) : KitTheme.surface)
                            Circle().strokeBorder(tint(st), lineWidth: 2)
                            if st == .done { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(Color.white) }
                            else if st == .current { Circle().fill(tint(st)).frame(width: 8, height: 8) }
                        }
                        .frame(width: 24, height: 24)
                        Rectangle().fill(i == states.count - 1 ? Color.clear : tint(st == .done ? .done : .pending).opacity(0.5)).frame(height: 2)
                    }
                    Text(labels[i]).font(.caption.weight(st == .pending ? .regular : .semibold))
                        .foregroundStyle(st == .pending ? KitTheme.textSecondary : KitTheme.textPrimary)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(en ? "Review stages" : "مراحل مراجعة الجواب")
        .accessibilityValue(zip(labels, states).map { l, s in
            l + " " + (s == .done ? (en ? "done" : "مكتملة") : s == .current ? (en ? "in progress" : "جارية") : (en ? "pending" : "لم تبدأ"))
        }.joined(separator: en ? ", " : "، "))
    }
}

// MARK: - The answer map (DnaHubMap «خريطة الجواب»)

/// The question in the middle, six tappable nodes around it that jump to their tab, and «درجة الحسم».
private struct AnswerHubMap: View {
    let question: QawlQuestion
    let trust: TTrust
    var go: (THubNode.Target) -> Void
    @Environment(\.tbEnglish) private var en
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let nodes = TTrustLogic.hubNodes(question, trust: trust)
        let columns = typeSize.isAccessibilitySize ? 2 : 3
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(en ? "Qawl Fasl document" : "وثيقة قول فصل").font(.caption.weight(.bold)).foregroundStyle(TTheme.gold)
                Spacer(minLength: 6)
                Label {
                    Text((en ? "Decisiveness: " : "درجة الحسم: ") + TTrustLogic.decisiveness(question, english: en))
                } icon: { Image(systemName: "gauge.medium") }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(question.isHighRisk ? Color.kitDynamic(light: "#A6603F", dark: "#F0A184") : KitTheme.success)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill((question.isHighRisk ? Color.kitDynamic(light: "#A6603F", dark: "#F0A184") : KitTheme.success).opacity(0.12)))
            }
            HStack(spacing: 10) {
                Image(systemName: "questionmark.bubble.fill").font(.title3).foregroundStyle(Color.white)
                    .frame(width: 40, height: 40).background(Circle().fill(KitTheme.brand))
                    .accessibilityHidden(true)
                Text(en ? "Answer map" : "خريطة الجواب").font(.headline).foregroundStyle(KitTheme.textPrimary).accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                ForEach(nodes) { n in
                    let tone = TTheme.tone(n.tone)
                    Button { KitHaptics.select(); go(n.target) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: n.symbol).font(.body.weight(.semibold)).foregroundStyle(n.on ? tone : KitTheme.textSecondary)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill((n.on ? tone : KitTheme.textSecondary).opacity(0.13)))
                            Text(n.label(english: en)).font(.caption.weight(.semibold)).foregroundStyle(n.on ? KitTheme.textPrimary : KitTheme.textSecondary)
                                .multilineTextAlignment(.center).lineLimit(2)
                            if let v = n.value {
                                Text(verbatim: TText.latin(v)).font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(n.on ? tone : KitTheme.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous).fill(n.on ? tone.opacity(0.06) : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous)
                            .strokeBorder(n.on ? tone.opacity(0.35) : KitTheme.separator, style: StrokeStyle(lineWidth: 1, dash: n.on ? [] : [4, 3])))
                    }
                    .buttonStyle(KitPress())
                    .disabled(!n.on)
                    .accessibilityLabel(n.label(english: en) + (n.value.map { " \($0)" } ?? ""))
                    .accessibilityHint(n.on ? (en ? "Opens this part of the answer" : "يفتح هذا الجزء من الجواب") : (en ? "Not in this answer" : "غير موجود في هذا الجواب"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
    }
}
