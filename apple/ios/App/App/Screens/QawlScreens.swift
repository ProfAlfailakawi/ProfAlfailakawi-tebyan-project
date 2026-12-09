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
                VStack(spacing: KitTheme.Space.xl) {
                    hero
                    if isSearching { searchResults }
                    else { browse(payload.questions) }
                }
                .padding(KitTheme.Space.l)
                .tReadable()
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
            emergencyCard
            if let last = questions.first(where: { $0.id == data.lastViewedId }) { lastViewed(last) }
            trends(questions)
            daily(questions)
            categories(questions)
            statRow(questions)
        }
    }

    private var emergencyCard: some View {
        NavigationLink(value: QawlRoute.emergency) {
            HStack(spacing: 14) {
                Image(systemName: "cross.case.fill").font(.title2).foregroundStyle(Color.white)
                    .frame(width: 50, height: 50)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LinearGradient(colors: [Color(kitHex: "#C0712F"), Color(kitHex: "#8A4A1E")], startPoint: .top, endPoint: .bottom)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(en ? "Don't worry… pick the closest case" : "لا تقلق… اختر أقرب حالة").font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                    Text(en ? "Quick answers for urgent moments" : "أجوبة سريعة للحظات الطارئة").font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: en ? "chevron.right" : "chevron.left").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
            }
            .kitCard()
        }
        .buttonStyle(KitPress())
        .accessibilityElement(children: .combine)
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

    @ViewBuilder private func daily(_ questions: [QawlQuestion]) -> some View {
        let picks = TSearch.dailyPicks(questions)
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: KitTheme.Space.s) {
                TSectionHeader(title: en ? "Today's picks" : "اختيارات اليوم", symbol: "sun.max", tint: TTheme.gold)
                THScroll {
                    LazyHStack(spacing: KitTheme.Space.m) {
                        ForEach(picks) { q in
                            NavigationLink(value: QawlRoute.question(q)) { DailyCard(question: q) }.buttonStyle(KitPress())
                        }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 2)
                }
            }
        }
    }

    private func categories(_ questions: [QawlQuestion]) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.s) {
            TSectionHeader(title: en ? "Browse by topic" : "تصفح حسب الباب", symbol: "square.grid.2x2")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: KitTheme.Space.m)], spacing: KitTheme.Space.m) {
                ForEach(TCategories.all(for: questions)) { c in
                    NavigationLink(value: QawlRoute.category(c.id)) { CategoryTile(category: c, count: TCategories.count(in: c, from: questions)) }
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
    @Environment(\.tbEnglish) private var en
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.question).font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(3)
            if !question.quickSummary.isEmpty {
                Text(question.quickSummary).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(2)
            }
            TFlow(spacing: 6) {
                if !question.category.isEmpty { KitChip(text: question.category, tint: KitTheme.accent) }
                if question.isHighRisk { KitChip(text: en ? "Sensitive" : "حساسية", tint: Color.kitDynamic(light: "#A6603F", dark: "#F0A184")) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint(en ? "Opens the answer" : "يفتح الجواب")
    }
}

private struct DailyCard: View {
    let question: QawlQuestion
    @Environment(\.tbEnglish) private var en
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkle").foregroundStyle(TTheme.gold)
            Text(question.question).font(.headline).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(4)
            Spacer(minLength: 0)
            if !question.category.isEmpty { Text(question.category).font(.caption.weight(.semibold)).foregroundStyle(TTheme.gold).lineLimit(1) }
        }
        .frame(width: 230, height: 140, alignment: .topLeading)
        .kitCard()
        .overlay(alignment: .top) { Capsule().fill(TTheme.goldFill.opacity(0.9)).frame(width: 46, height: 3).padding(.top, 0) }
        .accessibilityElement(children: .combine)
    }
}

private struct CategoryTile: View {
    let category: TCategory
    let count: Int
    @Environment(\.tbEnglish) private var en
    var body: some View {
        let tone = TTheme.tone(category.tone)
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: category.symbol).font(.title3.weight(.semibold)).foregroundStyle(tone)
                .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tone.opacity(0.14)))
            Text(category.title).font(.subheadline.weight(.bold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(verbatim: count == 0 ? (en ? "Soon" : "قريبًا") : (en ? "\(count) answers" : "\(count) جوابًا")).font(.caption).foregroundStyle(KitTheme.textSecondary)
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
            VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                if let d = cat?.detail, !d.isEmpty { Text(d).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                if list.isEmpty {
                    KitEmptyView(symbol: "tray", title: en ? "No answers in this topic yet" : "لا توجد أجوبة في هذا الباب بعد",
                                 message: en ? "Try the search on the first page." : "جرّب البحث من الصفحة الرئيسية.").frame(minHeight: 260)
                } else {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, q in
                        NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q) }.buttonStyle(KitPress()).kitReveal(delay: Double(min(i, 6)) * 0.03)
                    }
                }
            }
            .padding(KitTheme.Space.l).tReadable()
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
            VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                TSearchField(text: $search, prompt: en ? "Search: bullying, fear…" : "ابحث: تنمر، خوف…")
                THScroll {
                    HStack(spacing: 8) {
                        Text(en ? "Age:" : "العمر:").font(.footnote.weight(.bold)).foregroundStyle(KitTheme.textSecondary)
                        ForEach(TSearch.ageFilters, id: \.self) { a in
                            TPill(title: a, selected: age == a) { age = age == a ? nil : a }
                        }
                    }
                }
                if list.isEmpty {
                    KitEmptyView(symbol: "magnifyingglass", title: en ? "No matching case" : "لا توجد حالة مطابقة",
                                 message: en ? "Try another word or another age." : "جرّب كلمة أخرى أو عمرًا آخر.",
                                 actionTitle: (search.isEmpty && age == nil) ? nil : (en ? "Clear the filters" : "امسح التصفية")) { search = ""; age = nil }.frame(minHeight: 260)
                } else {
                    ForEach(list) { q in
                        NavigationLink(value: QawlRoute.question(q)) { QuestionCard(question: q) }.buttonStyle(KitPress())
                    }
                }
            }
            .padding(KitTheme.Space.l).tReadable()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(en ? "Emergency guide" : "دليل الطوارئ")
        .tInlineTitle()
        .background(KitBackdrop().ignoresSafeArea())
    }
}
