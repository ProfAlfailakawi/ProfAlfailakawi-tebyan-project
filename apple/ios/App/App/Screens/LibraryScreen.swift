import SwiftUI

// MARK: - مكتبتي

extension View {
    /// The same answer / topic / emergency destinations on every native stack that can open a Qawl Fasl answer.
    func qawlDestinations() -> some View {
        navigationDestination(for: QawlRoute.self) { route in
            switch route {
            case .question(let q): QuestionDetailScreen(question: q)
            case .category(let id): QawlCategoryScreen(categoryId: id)
            case .emergency: QawlEmergencyScreen()
            }
        }
    }
}

enum LibraryTone {
    static func color(_ type: String) -> Color {
        switch type {
        case "qawlfasl": return TTheme.gold
        case "oracle": return TTheme.tone(0)
        case "concept": return TTheme.tone(6)
        case "roadmap": return TTheme.tone(2)
        default: return TTheme.tone(4)
        }
    }
    static func symbol(_ type: String) -> String {
        switch type {
        case "qawlfasl": return "checkmark.seal"
        case "oracle": return "sparkles"
        case "concept": return "lightbulb"
        case "roadmap": return "map"
        case "text": return "text.alignleft"
        default: return "square.stack"
        }
    }
}

struct LibraryScreen: View {
    @ObservedObject private var library = LibraryData.shared
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.tbEnglish) private var en
    @State private var filter: String?
    @State private var toast: String?
    @State private var removing: LibraryItem?
    @State private var reading: LibraryItem?
    /// «المعرض الإدراكي» (the web's gallery of framed items) or the plain list; the gallery first, as on the web.
    @AppStorage("tebyan.library.gallery") private var gallery = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TStack {
            KitResourceView(resource: library.list, skeletonRows: 3, retry: { Task { await library.load(force: true) } }) { payload in
                let items = payload.list
                ScrollView {
                    VStack(spacing: KitTheme.Space.l) {
                        if items.isEmpty { empty } else { overview(items); if gallery { galleryView(items) } else { list(items) } }
                    }
                    .padding(KitTheme.Space.l).tReadable()
                }
                .refreshable { await library.load(force: true) }
            }
            .navigationTitle(en ? "My Library" : "مكتبتي")
            .tInlineTitle()
            .toolbar { TMenu(screen: .library) { Task { await library.load(force: true) } } }
            .qawlDestinations()
            .tToast($toast)
            .sheet(item: $reading) { item in OracleReadSheet(item: item).tMacSheetSize(minWidth: 520, idealWidth: 680, minHeight: 480, idealHeight: 720) }
            .confirmationDialog(en ? "Remove this item from your library?" : "إزالة هذا العنصر من مكتبتك؟", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button(en ? "Remove" : "إزالة", role: .destructive) {
                    if let item = removing { Task { if await library.remove(item) { toast = en ? "Removed" : "أُزيل" } } }
                    removing = nil
                }
                Button(en ? "Cancel" : "إلغاء", role: .cancel) { removing = nil }
            } message: { Text(en ? "It stays removed on this device." : "تُزال من هذا الجهاز.") }
            .alert(en ? "Could not complete" : "تعذّر الإكمال", isPresented: Binding(get: { library.actionError != nil }, set: { if !$0 { library.actionError = nil } })) {
                Button(en ? "OK" : "حسنًا", role: .cancel) {}
            } message: { Text(library.actionError ?? "") }
        }
        .task { await library.load() }
        .onChange(of: native.libraryRev) { r in Task { await library.pageChanged(rev: r) } }
        .task { await library.pageChanged(rev: native.libraryRev) }
    }

    // MARK: Overview: the ring and the filters

    private func overview(_ items: [LibraryItem]) -> some View {
        let counts = LibraryKinds.counts(items)
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            THero {
                // At the accessibility text sizes the words get the whole width and the ring sits above them.
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    LibraryRing(shares: TLibrary.shares(items), total: items.count)
                        .frame(width: 112, height: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(en ? "Your storehouse of ideas" : "مخزن الأفكار المُلهمة").font(.system(.title3, design: .serif).weight(.bold)).fixedSize(horizontal: false, vertical: true)
                        Text(en ? "Saved answers and paths, kept on this device." : "الأجوبة والمسارات التي حفظتها، محفوظة على هذا الجهاز.").font(.footnote).foregroundStyle(Color.white.opacity(0.86))
                        // The web's «استكشف تبيان» beside the ring: all the services.
                        Button { KitHaptics.select(); ShellModel.shared.openDestination("discover") } label: {
                            Label(en ? "Explore Tebyan" : "استكشف تبيان", systemImage: "square.grid.2x2")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.white)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Capsule().fill(Color.white.opacity(0.16)))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                        }
                        .buttonStyle(KitPress())
                        .padding(.top, 4)
                    }
                }
            }
            .kitReveal()
            THScroll {
                HStack(spacing: 8) {
                    TPill(title: (en ? "All " : "الكل ") + TText.latin(items.count), selected: filter == nil) { filter = nil }
                    ForEach(counts, id: \.type) { c in
                        TPill(title: LibraryKinds.label(c.type, english: en) + " " + TText.latin(c.count), symbol: LibraryTone.symbol(c.type), selected: filter == c.type, tint: LibraryTone.color(c.type)) {
                            filter = filter == c.type ? nil : c.type
                        }
                    }
                }.padding(.vertical, 2)
            }
            Picker(en ? "Display" : "طريقة العرض", selection: $gallery) {
                Label(en ? "Gallery" : "المعرض", systemImage: "photo.artframe").tag(true)
                Label(en ? "List" : "قائمة", systemImage: "list.bullet").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    // MARK: The gallery («المعرض الإدراكي»)

    private func galleryView(_ all: [LibraryItem]) -> some View {
        let shown = TLibrary.filter(all, type: filter)
        return VStack(alignment: .leading, spacing: KitTheme.Space.s) {
            TSectionHeader(title: en ? "The gallery of ideas" : "المعرض الإدراكي", detail: TText.latin(shown.count), symbol: "photo.artframe", tint: TTheme.gold)
            THScroll {
                LazyHStack(alignment: .top, spacing: KitTheme.Space.l) {
                    ForEach(shown) { item in
                        LibraryCard(item: item, number: item.index + 1, busy: library.busy.contains(item.id), framed: true,
                                    onRemove: { removing = item }, onRead: { reading = item },
                                    onWear: { toast = en ? "You have now donned the spirit of this concept." : "لقد ارتديت روح هذا المفهوم الآن." })
                            .frame(width: typeSize.isAccessibilitySize ? 330 : 290)
                    }
                }
                .padding(.vertical, 14).padding(.horizontal, 4)
            }
            .background(
                // The spotlight over the wall.
                RadialGradient(colors: [TTheme.goldFill.opacity(0.18), .clear], center: .top, startRadius: 0, endRadius: 320)
                    .accessibilityHidden(true)
            )
        }
    }

    // MARK: Cards

    private func list(_ all: [LibraryItem]) -> some View {
        let shown = TLibrary.filter(all, type: filter)
        return LazyVStack(spacing: KitTheme.Space.m) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, item in
                LibraryCard(item: item, number: item.index + 1, busy: library.busy.contains(item.id),
                            onRemove: { removing = item }, onRead: { reading = item },
                            onWear: { toast = en ? "You have now donned the spirit of this concept." : "لقد ارتديت روح هذا المفهوم الآن." })
                    .kitReveal(delay: Double(min(i, 6)) * 0.03)
            }
        }
    }

    // MARK: Nothing saved yet

    private var empty: some View {
        VStack(spacing: 18) {
            Image(systemName: "books.vertical").font(.system(size: 54, weight: .light)).foregroundStyle(TTheme.gold)
                .padding(26).background(Circle().fill(TTheme.goldFill.opacity(0.16)))
            Text(en ? "Your library has not begun yet" : "لم تبدأ مكتبتك بعد").font(.title3.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
            Text(en ? "Save an answer from Qawl Fasl, or an answer from Ask Tebyan, and it will be kept here for you."
                    : "احفظ جوابًا من «قول فصل» أو من «اسأل تبيان» وسيبقى هنا لتعود إليه.")
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
            VStack(spacing: 10) {
                TPrimaryButton(title: en ? "Browse Qawl Fasl" : "تصفّح قول فصل", symbol: "checkmark.seal") { ShellModel.shared.openDestination("qawlfasl") }
                TSecondaryButton(title: en ? "Ask Tebyan" : "اسأل تبيان", symbol: "questionmark.bubble") { ShellModel.shared.openDestination("ask") }
            }
        }
        .frame(maxWidth: 420).padding(.vertical, 40).frame(maxWidth: .infinity)
    }
}

// MARK: - The ring

struct LibraryRing: View {
    let shares: [(type: String, fraction: Double)]
    let total: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: 12)
            ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                Circle().trim(from: a.from, to: grown || reduceMotion ? a.to : a.from)
                    .stroke(ringColor(a.type), style: StrokeStyle(lineWidth: 12, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(verbatim: "\(total)").font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                Text(KitConfig.say("عنصر", "items")).font(.caption2)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // the ring is a fixed size: its words stay inside it
            .foregroundStyle(Color.white)
        }
        .padding(6)
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { grown = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shares.map { "\(LibraryKinds.label($0.type, english: KitConfig.english)) \(Int(($0.fraction * 100).rounded()))%" }.joined(separator: ", "))
    }

    /// On the dark hero every kind reads in its lighter (night) tone.
    private func ringColor(_ type: String) -> Color {
        switch type {
        case "qawlfasl": return Color(kitHex: "#E0B45C")
        case "oracle": return Color(kitHex: "#B7A6F0")
        case "concept": return Color(kitHex: "#E6C27A")
        case "roadmap": return Color(kitHex: "#F0A184")
        default: return Color(kitHex: "#AAB4C6")
        }
    }

    private var arcs: [(type: String, from: Double, to: Double)] {
        var start = 0.0
        return shares.map { s in
            let gap = shares.count > 1 ? 0.012 : 0
            defer { start += s.fraction }
            return (s.type, start + gap, max(start + gap, start + s.fraction - gap))
        }
    }
}

// MARK: - A saved item

struct LibraryCard: View {
    let item: LibraryItem
    let number: Int
    let busy: Bool
    /// A painting in the gallery: a dark frame, a cream matte, serif type and a museum label.
    var framed = false
    var onRemove: () -> Void
    var onRead: () -> Void
    var onWear: () -> Void
    @Environment(\.tbEnglish) private var en

    var body: some View {
        if framed { painting } else { card }
    }

    private var card: some View {
        let tint = LibraryTone.color(item.cardType)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: LibraryTone.symbol(item.cardType)).foregroundStyle(tint)
                Text(LibraryKinds.cardLabel(item.cardType, english: en)).font(.footnote.weight(.bold)).foregroundStyle(tint)
                Spacer(minLength: 4)
                Text(verbatim: String(format: "%03d", number)).font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
                    .accessibilityLabel((en ? "Item " : "العنصر رقم ") + "\(number)")
            }
            if !item.title.isEmpty {
                Text(item.title).font(.system(.headline, design: .serif)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading).lineLimit(3)
            }
            if !item.content.isEmpty {
                Text(preview).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(4).lineSpacing(3)
            }
            HStack(spacing: 8) {
                primary
                Spacer(minLength: 0)
                if item.type == "concept" { TSecondaryButton(title: en ? "Wear" : "ارتداء", symbol: "sparkle", tint: TTheme.tone(0), action: onWear) }
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "trash").frame(width: 44, height: 44).foregroundStyle(KitTheme.danger)
                }
                .accessibilityLabel(en ? "Remove" : "إزالة")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .overlay(alignment: .top) { Capsule().fill(tint.opacity(0.85)).frame(width: 40, height: 3) }
        .opacity(busy ? 0.5 : 1)
        .disabled(busy)
        .accessibilityElement(children: .contain)
    }

    /// The web's framed «painting»: stone frame, cream matte (light in both appearances, as a painting is), Amiri-like serif.
    private var painting: some View {
        let tint = LibraryTone.color(item.cardType)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: LibraryTone.symbol(item.cardType)).font(.title3).foregroundStyle(tint)
                if !item.title.isEmpty {
                    Text(item.title).font(.system(.title3, design: .serif).weight(.bold)).foregroundStyle(Color(kitHex: "#1C1917"))
                        .multilineTextAlignment(.leading).lineLimit(4)
                }
                if !item.content.isEmpty {
                    Text(preview).font(.system(.subheadline, design: .serif).italic()).foregroundStyle(Color(kitHex: "#44403C"))
                        .multilineTextAlignment(.leading).lineLimit(6).lineSpacing(4)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
            .padding(18)
            .background(Color(kitHex: "#F7F1E3"))
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(kitHex: "#1C1917"))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
            )
            .environment(\.colorScheme, .light)
            // The museum label under the painting.
            VStack(alignment: .leading, spacing: 2) {
                Text((en ? "Item no. " : "العنصر رقم ") + String(format: "%03d", number)).font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(KitTheme.textSecondary)
                Text(LibraryKinds.cardLabel(item.cardType, english: en)).font(.footnote.weight(.semibold)).foregroundStyle(tint)
            }
            HStack(spacing: 8) {
                primary
                Spacer(minLength: 0)
                if item.type == "concept" { TSecondaryButton(title: en ? "Wear" : "ارتداء", symbol: "sparkle", tint: TTheme.tone(0), action: onWear) }
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "trash").frame(width: 44, height: 44).foregroundStyle(KitTheme.danger)
                }
                .accessibilityLabel(en ? "Remove" : "إزالة")
            }
        }
        .opacity(busy ? 0.5 : 1)
        .disabled(busy)
        .accessibilityElement(children: .contain)
    }

    private var preview: String {
        item.cardType == "oracle" ? TMarkdown.blocks(String(item.content.prefix(400))).map { b -> String in
            switch b { case .heading(_, let t), .paragraph(let t), .bullet(let t), .quote(let t): return t; case .numbered(_, let t): return t; case .rule: return "" }
        }.joined(separator: " ") : item.content
    }

    @ViewBuilder private var primary: some View {
        if let q = item.question {
            NavigationLink(value: QawlRoute.question(q)) { openLabel(en ? "Open the answer" : "افتح الجواب", "arrow.up.left.and.arrow.down.right") }
        } else if item.cardType == "oracle" {
            Button(action: onRead) { openLabel(en ? "Read" : "اقرأ", "book") }
        } else if let tab = TLibrary.destination(for: item) {
            Button { TebyanNative.shared.openInPage(tab, context: item.title) } label: { openLabel(en ? "Return" : "العودة للمساحة", "arrow.up.forward") }
        }
    }

    private func openLabel(_ t: String, _ s: String) -> some View {
        Label(t, systemImage: s).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundStyle(Color.white).background(Capsule().fill(KitTheme.brand))
    }
}

struct OracleReadSheet: View {
    let item: LibraryItem
    @Environment(\.tbEnglish) private var en
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(item.title).font(.system(.title3, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    TBlocksView(blocks: TMarkdown.blocks(item.content), accent: TTheme.tone(0))
                }
                .padding(KitTheme.Space.l).tReadable(720)
            }
            .background(KitBackdrop().ignoresSafeArea())
            .navigationTitle(en ? "Saved answer" : "جواب محفوظ")
            .tInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(en ? "Close" : "إغلاق") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShareLink(item: item.content) }
            }
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
    }
}
