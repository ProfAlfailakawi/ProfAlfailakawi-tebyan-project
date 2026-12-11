import SwiftUI

// MARK: - قول فصل: home, category, emergency, answer

enum QawlRoute: Hashable {
    case question(QawlQuestion)
    case category(String)
    case emergency
}

struct QawlScreen: View {
    @ObservedObject private var data = QawlData.shared
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.tbEnglish) private var en
    @Environment(\.tbEmbedded) private var embedded
    @State private var path: [QawlRoute] = []

    var body: some View {
        // A screen inside the shell's own stack (iPhone «المزيد») keeps that stack's back button; its answers open the same way.
        Group {
            if embedded { stack } else { NavigationStack(path: $path) { stack } }
        }
        .task { await data.load(); await data.loadTrends(); openRequested() }
        .onChange(of: native.openQuestionID) { _ in openRequested() }
    }

    private var stack: some View {
        QawlHome()
            .navigationDestination(for: QawlRoute.self) { route in
                switch route {
                case .question(let q): QuestionDetailScreen(question: q)
                case .category(let id): QawlCategoryScreen(categoryId: id)
                case .emergency: QawlEmergencyScreen()
                }
            }
    }

    /// The widget or Spotlight asked for one answer: it opens once the library is here.
    private func openRequested() {
        guard let id = native.openQuestionID, !embedded else { return }
        // A saved answer (Spotlight «مكتبتي», Shortcuts) that the public library no longer lists opens from the saved copy.
        guard let q = data.questions.first(where: { $0.id == id })
                ?? LibraryData.shared.items.first(where: { $0.cardType == "qawlfasl" && $0.storedId == id })?.question else {
            if data.library.value != nil, LibraryData.shared.list.value == nil {
                Task { await LibraryData.shared.load(); if LibraryData.shared.list.value != nil { openRequested() } }
            }
            return
        }
        native.openQuestionID = nil
        path = [.question(q)]
    }
}

// MARK: Home

private struct QawlHome: View {
    @ObservedObject private var data = QawlData.shared
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.tbEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var submitted = ""
    @State private var remote: [QawlQuestion] = []
    @State private var searching = false

    private var cleaned: String { TText.normalizeSearchText(query) }

    /// A search handed in from Shortcuts: written into the field (the library's own matches show); nothing is sent.
    private func takeSearchSeed() {
        guard let s = native.qawlSearchSeed else { return }
        native.qawlSearchSeed = nil
        query = s
    }
    private var local: [QawlQuestion] { TSearch.matches(data.questions, term: cleaned) }
    private var results: [QawlQuestion] { local.isEmpty ? (submitted == cleaned ? remote : []) : local }
    private var isSearching: Bool { cleaned.count >= 3 }

    var body: some View {
        KitResourceView(resource: data.library, skeletonRows: 4, retry: { Task { await data.load(force: true) } }) { payload in
            ScrollView {
                TDuoPanes(spacing: KitTheme.Space.xl) {
                    hero
                    if !isSearching && !payload.questions.isEmpty { quickHelp(payload.questions) }
                } second: {
                    if isSearching { searchResults }
                    else { browse(payload.questions) }
                    QawlDisclaimer()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await data.load(force: true); await data.loadTrends(force: true) }
        }
        .navigationTitle(en ? "Qawl Fasl" : "قول فصل")
        .tInlineTitle()
        .toolbar { TMenu(screen: .qawl) { Task { await data.load(force: true); await data.loadTrends(force: true) } } }
        .background(Color.clear)
        .onAppear { takeSearchSeed() }
        .onChange(of: native.qawlSearchSeed) { _ in takeSearchSeed() }
    }

    // MARK: Hero with the search

    private var hero: some View {
        THero(gold: true) {
            VStack(alignment: .leading, spacing: 14) {
                Text(en ? "A clear answer for every parenting question" : "جواب واضح لكل سؤال في تربية أبنائك")
                    .font(.system(.title2, design: .serif).weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(en ? "Write what worries you and get a calm answer and simple steps to start today."
                        : "اكتب ما يشغلك، وسنقدّم لك جواباً هادئاً وخطوات بسيطة تبدأ بها اليوم.")
                    .font(.subheadline).foregroundStyle(Color.white.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
                TSearchField(text: $query, prompt: en ? "What would you like advice on today?" : "عن ماذا تود استشارتنا اليوم؟") { submit() }
            }
        }
        .kitReveal()
    }

    private func submit() {
        let term = cleaned
        guard term.count >= 3 else { return }
        submitted = term
        if local.isEmpty {
            searching = true
            Task {
                let found = await data.remoteSearch(term)
                remote = found
                searching = false
                data.logSearch(term, found: !found.isEmpty)
            }
        } else { data.logSearch(term, found: true) }
    }

    // MARK: Search results and the «no ready answer» state

    @ViewBuilder private var searchResults: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            TSectionHeader(title: en ? "Results" : "النتائج", detail: results.isEmpty ? nil : TText.latin(results.count), symbol: "text.magnifyingglass")
            if searching {
                HStack(spacing: 10) { ProgressView(); Text(en ? "Searching the library…" : "نبحث في المكتبة…").font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                    .frame(maxWidth: .infinity, alignment: .leading).kitCard()
            } else if !results.isEmpty {
                ForEach(Array(results.prefix(8).enumerated()), id: \.element.id) { i, q in
                    NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q) }
                        .buttonStyle(KitPress()).kitReveal(delay: Double(min(i, 5)) * 0.04)
                }
            } else if submitted == cleaned {
                missCard
            } else {
                Text(en ? "Press search to look further." : "اضغط «بحث» للبحث بعمق أكثر.")
                    .font(.subheadline).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Generating a new answer is the admin's (the library refuses writes from anyone else), so a visitor is told so plainly
    /// and offered the next steps; nothing is sent to the AI from here without the person's own consent in «اسأل».
    private var missCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(en ? "No ready answer for this yet" : "لا يوجد جواب جاهز لهذا السؤال بعد", systemImage: "tray")
                .font(.headline).foregroundStyle(KitTheme.textPrimary)
            Text(en ? "Ask Tebyan to think it through with you, or browse the emergency guide for the closest case."
                    : "اسأل تبيان ليفكّر معك في سؤالك، أو تصفّح دليل الطوارئ لأقرب حالة.")
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            TPrimaryButton(title: en ? "Ask Tebyan" : "اسأل تبيان", symbol: "questionmark.bubble") { native.ask(cleaned) }
            NavigationLink(value: QawlRoute.emergency) {
                Label(en ? "Emergency guide" : "دليل الطوارئ", systemImage: "cross.case").font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered).tint(KitTheme.accent)
            if native.canWrite {
                TSecondaryButton(title: en ? "Generate this answer on the web" : "ولّد هذا الجواب في الويب", symbol: "safari") { native.forceWeb("qawlfasl") }
            }
        }
        .kitCard()
    }

    // MARK: Browse

    @ViewBuilder private func browse(_ questions: [QawlQuestion]) -> some View {
        if questions.isEmpty {
            KitEmptyView(symbol: "text.book.closed", title: en ? "The library is empty" : "المكتبة فارغة",
                         message: en ? "No published answers yet." : "لا توجد أجوبة منشورة بعد.",
                         actionTitle: en ? "Refresh" : "تحديث") { Task { await data.load(force: true) } }.frame(minHeight: 240)
        } else {
            daily(questions)
            categories(questions)
            statRow(questions)
        }
    }

    /// The first page: rapid help, where the person stopped, and what others are asking.
    @ViewBuilder private func quickHelp(_ questions: [QawlQuestion]) -> some View {
        emergencyCard
        if let last = questions.first(where: { $0.id == data.lastViewedId }) { lastViewed(last) }
        trends(questions)
    }

    /// The web bento's «خدمة التدخل السريع» card: a warm, hero-sized entry to the emergency guide.
    private var emergencyCard: some View {
        let warm = Color.kitDynamic(light: "#9A6042", dark: "#F0B48C")
        let shape = RoundedRectangle(cornerRadius: KitTheme.Radius.l + 4, style: .continuous)
        return NavigationLink(value: QawlRoute.emergency) {
            VStack(alignment: .leading, spacing: 14) {
                Text(en ? "Rapid help" : "خدمة التدخل السريع")
                    .font(.footnote.weight(.bold)).foregroundStyle(warm)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(KitTheme.surface.opacity(0.75)))
                    .overlay(Capsule().strokeBorder(warm.opacity(0.25), lineWidth: 1))
                (Text(en ? "Facing a " : "تواجه موقفاً ") + Text(en ? "hard, critical moment?" : "حرجاً وصعباً؟").foregroundColor(warm))
                    .font(.system(.title2, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(en ? "Quick, tested solutions for stressful moments." : "حلول سريعة ومجرّبة للمواقف الضاغطة.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Label(en ? "Emergency guide" : "دليل الطوارئ", systemImage: "exclamationmark.circle")
                    .font(.headline).foregroundStyle(Color.white)
                    .padding(.horizontal, 20).frame(minHeight: 48)
                    .background(Capsule().fill(KitTheme.brand))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(KitTheme.Space.l + 4)
            .background(
                ZStack {
                    KitTheme.surface
                    RadialGradient(colors: [Color(kitHex: "#C68B6A").opacity(0.24), .clear], center: .topTrailing, startRadius: 0, endRadius: 240)
                }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "exclamationmark.shield").font(.system(size: 64, weight: .light))
                        .foregroundStyle(Color(kitHex: "#C68B6A").opacity(0.55)).padding(KitTheme.Space.l)
                        .accessibilityHidden(true)
                }
                .clipShape(shape)
            )
            .overlay(shape.strokeBorder(warm.opacity(0.18), lineWidth: 1))
            .shadow(color: Color(kitHex: "#182231").opacity(0.10), radius: 18, y: 10)
        }
        .buttonStyle(KitPress())
        .accessibilityElement(children: .combine)
        .accessibilityHint(en ? "Opens the emergency guide" : "يفتح دليل الطوارئ")
    }

    private func lastViewed(_ q: QawlQuestion) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.s) {
            TSectionHeader(title: en ? "Continue where you stopped" : "أكمل من حيث توقفت", symbol: "clock.arrow.circlepath", tint: TTheme.gold)
            NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q) }.buttonStyle(KitPress())
        }
    }

    @ViewBuilder private func trends(_ questions: [QawlQuestion]) -> some View {
        let visible = TSearch.visibleTrends(data.trends.value?.trends ?? [], questions: questions).prefix(8)
        if !visible.isEmpty {
            VStack(alignment: .leading, spacing: KitTheme.Space.s) {
                TSectionHeader(title: en ? "Trending now" : "رائج الآن", symbol: "flame", tint: TTheme.gold)
                TFlow(spacing: 8) {
                    ForEach(Array(visible), id: \.query) { t in
                        Button { KitHaptics.select(); query = t.query; submit() } label: {
                            Text(t.query).font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 40)
                                .foregroundStyle(KitTheme.textPrimary)
                                .background(Capsule().fill(KitTheme.surface)).overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 1))
                        }.buttonStyle(KitPress())
                    }
                }
            }
        }
    }

    /// «مسائل اليوم»: the web's numbered list (01…10) with its caption.
    @ViewBuilder private func daily(_ questions: [QawlQuestion]) -> some View {
        let picks = TSearch.dailyPicks(questions)
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: KitTheme.Space.s) {
                TSectionHeader(title: en ? "Today's cases" : "مسائل اليوم", detail: TText.latin(picks.count), symbol: "sun.max", tint: TTheme.gold)
                VStack(spacing: 0) {
                    ForEach(Array(picks.enumerated()), id: \.element.id) { i, q in
                        NavigationLink(value: QawlRoute.question(q)) { DailyRow(number: i + 1, question: q) }.buttonStyle(KitPress())
                        if i < picks.count - 1 { Divider().padding(.leading, 44) }
                    }
                    Divider().padding(.top, 4)
                    Text(en ? "Today's picks help you understand your children" : "مختارات اليوم تساعدك على فهم أبنائك")
                        .font(.caption.weight(.medium)).foregroundStyle(KitTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                }
                .kitCard(padding: KitTheme.Space.m)
            }
        }
    }

    private func categories(_ questions: [QawlQuestion]) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.s) {
            TSectionHeader(title: en ? "Browse by topic" : "تصفح حسب الباب", symbol: "square.grid.2x2")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: KitTheme.Space.m)], spacing: KitTheme.Space.m) {
                let cats = TCategories.all(for: questions)
                let top = TCategories.maxCount(cats, from: questions)
                ForEach(cats) { c in
                    let n = TCategories.count(in: c, from: questions)
                    NavigationLink(value: QawlRoute.category(c.id)) { CategoryTile(category: c, count: n, share: TCategories.share(n, max: top)) }
                        .buttonStyle(KitPress())
                }
            }
        }
    }

    private func statRow(_ questions: [QawlQuestion]) -> some View {
        TStatRow {
            TStat(value: TText.latin(questions.count), label: en ? "answers in the library" : "جوابًا في المكتبة", tint: TTheme.gold)
            TStat(value: TText.latin(TCategories.all(for: questions).count), label: en ? "topics" : "أبواب")
        }
    }
}

// MARK: Parts

struct QuestionCard: View {
    let question: QawlQuestion
    /// The emergency guide's card (EmergencyView): the whole question, the age chip and an explicit «عرض الإجابة».
    var emergency = false
    @Environment(\.tbEnglish) private var en
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.question).font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(emergency ? nil : 3)
                .fixedSize(horizontal: false, vertical: emergency)
            if !question.quickSummary.isEmpty {
                Text(question.quickSummary).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(2)
            }
            TFlow(spacing: 6) {
                if !question.category.isEmpty { KitChip(text: question.category, tint: KitTheme.accent) }
                if question.isHighRisk { KitChip(text: en ? "Sensitive" : "حساسية", tint: Color.kitDynamic(light: "#A6603F", dark: "#F0A184")) }
                if emergency && !question.ageGroups.isEmpty {
                    KitChip(text: (en ? "Age: " : "العمر: ") + TTrustLogic.ageLine(question.ageGroups, english: en), tint: KitTheme.info)
                }
            }
            if emergency {
                HStack(spacing: 6) {
                    Text(en ? "View the answer" : "عرض الإجابة").font(.subheadline.weight(.bold))
                    Image(systemName: en ? "arrow.right" : "arrow.left").font(.footnote.weight(.bold))
                }
                .foregroundStyle(KitTheme.accent).padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint(en ? "Opens the answer" : "يفتح الجواب")
    }
}

private struct DailyRow: View {
    let number: Int
    let question: QawlQuestion
    @Environment(\.tbEnglish) private var en
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: String(format: "%02d", number)).font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(TTheme.gold)
                .frame(minWidth: 28, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(question.question).font(.subheadline.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    .multilineTextAlignment(.leading).lineLimit(2)
                Text(question.mainCategory.isEmpty ? (question.category.isEmpty ? (en ? "General" : "عام") : question.category) : question.mainCategory)
                    .font(.caption).foregroundStyle(KitTheme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: en ? "chevron.right" : "chevron.left").font(.caption.weight(.semibold)).foregroundStyle(TTheme.gold).padding(.top, 4)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct CategoryTile: View {
    let category: TCategory
    let count: Int
    /// This tile's count against the largest tile (the web's progress bar).
    var share: Double = 0
    @Environment(\.tbEnglish) private var en
    var body: some View {
        let tone = TTheme.tone(category.tone)
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: category.symbol).font(.title3.weight(.semibold)).foregroundStyle(tone)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tone.opacity(0.14)))
            Text(category.title).font(.subheadline.weight(.bold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Label(TCategories.countLabel(count, english: en), systemImage: count > 0 ? "checkmark.seal" : "clock")
                .font(.caption.weight(.semibold)).foregroundStyle(count > 0 ? tone : KitTheme.textSecondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill((count > 0 ? tone : KitTheme.textSecondary).opacity(0.12)))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(TTheme.tone(0).opacity(0.15))
                    Capsule().fill(TTheme.tone(0)).frame(width: g.size.width * share)
                }
            }
            .frame(height: 4)
            .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Category

struct QawlCategoryScreen: View {
    let categoryId: String
    @ObservedObject private var data = QawlData.shared
    @Environment(\.tbEnglish) private var en

    var body: some View {
        let cat = TCategories.standard(id: categoryId) ?? TCategories.standard(title: categoryId)
        let list = TCategories.questions(in: categoryId, from: data.questions)
        ScrollView {
            TDuoPanes(spacing: KitTheme.Space.m) {
                if let d = cat?.detail, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading) }
            } second: {
                if list.isEmpty {
                    KitEmptyView(symbol: "tray", title: en ? "No answers in this topic yet" : "لا توجد أجوبة في هذا الباب بعد",
                                 message: en ? "Try the search on the first page." : "جرّب البحث من الصفحة الرئيسية.").frame(minHeight: 260)
                } else {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, q in
                        NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q) }.buttonStyle(KitPress()).kitReveal(delay: Double(min(i, 6)) * 0.03)
                    }
                }
            }
        }
        .navigationTitle(cat?.title ?? categoryId)
        .tInlineTitle()
        .background(KitBackdrop().ignoresSafeArea())
    }
}

// MARK: Emergency

struct QawlEmergencyScreen: View {
    @ObservedObject private var data = QawlData.shared
    @Environment(\.tbEnglish) private var en
    @State private var search = ""
    @State private var age: String?

    var body: some View {
        let list = TSearch.emergency(data.questions, search: search.trimmingCharacters(in: .whitespaces), age: age)
        ScrollView {
            TDuoPanes(spacing: KitTheme.Space.m) {
                Text(en ? "Don't worry… pick the closest case" : "لا تقلق… اختر أقرب حالة")
                    .font(.system(.title2, design: .serif).weight(.heavy)).foregroundStyle(KitTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TSearchField(text: $search, prompt: en ? "Search: bullying, fear…" : "ابحث: تنمر، خوف…")
                THScroll {
                    HStack(spacing: 8) {
                        Text(en ? "Age:" : "العمر:").font(.footnote.weight(.bold)).foregroundStyle(KitTheme.textSecondary)
                        ForEach(TSearch.ageFilters, id: \.self) { a in
                            TPill(title: a, selected: age == a) { age = age == a ? nil : a }
                        }
                    }
                }
            } second: {
                if list.isEmpty {
                    KitEmptyView(symbol: "magnifyingglass", title: en ? "No matching case" : "لا توجد حالة مطابقة",
                                 message: en ? "Try another word or another age." : "جرّب كلمة أخرى أو عمرًا آخر.",
                                 actionTitle: (search.isEmpty && age == nil) ? nil : (en ? "Clear the filters" : "امسح التصفية")) { search = ""; age = nil }.frame(minHeight: 260)
                } else {
                    ForEach(list) { q in
                        NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q, emergency: true) }.buttonStyle(KitPress())
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(en ? "Emergency guide" : "دليل الطوارئ")
        .tInlineTitle()
        .background(KitBackdrop().ignoresSafeArea())
    }
}

// MARK: Disclaimer (HomeView footer)

/// The web home's footer, word for word: the guidance is general and is no substitute for a specialist.
struct QawlDisclaimer: View {
    @Environment(\.tbEnglish) private var en
    var body: some View {
        VStack(spacing: 10) {
            Divider()
            Text(en ? "Tebyan is your companion in raising your children. We believe a good solution starts by understanding the situation calmly, then acting wisely."
                    : "تبيان رفيقك في تربية الأبناء. نؤمن أن الحل الجيد يبدأ بفهم الموقف بهدوء ثم التصرف بحكمة.")
                .font(.subheadline.weight(.medium)).foregroundStyle(KitTheme.textSecondary)
            Label {
                Text(en ? "Disclaimer: the guidance is general and is no substitute for a specialist's advice in particular medical or psychological cases."
                        : "إخلاء مسؤولية: الإرشادات عامة ولا تغني عن نصيحة المختصين في الحالات الطبية أو النفسية الخاصة.")
            } icon: { Image(systemName: "info.circle") }
                .font(.footnote).foregroundStyle(KitTheme.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.top, KitTheme.Space.l)
        .accessibilityElement(children: .combine)
    }
}
