import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Language, direction, numbers

private struct TBEnglishKey: EnvironmentKey { static let defaultValue = false }
private struct TBEmbeddedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The page's language is English: the native screens follow it word for word (the kit's own words too).
    var tbEnglish: Bool { get { self[TBEnglishKey.self] } set { self[TBEnglishKey.self] = newValue } }
    /// «المزيد» already pushes the screen inside its own stack, so the screen must not open another one.
    var tbEmbedded: Bool { get { self[TBEmbeddedKey.self] } set { self[TBEmbeddedKey.self] = newValue } }
}

enum TebyanLocale {
    /// Western digits and the Gregorian calendar in both languages (the page's own «latn» numbering).
    static func locale(english: Bool) -> Locale { Locale(identifier: english ? "en_US_POSIX" : "ar-u-nu-latn-ca-gregory") }
}

// MARK: - Colours the site already has (beauty.css, serviceIdentity.ts)

enum TTheme {
    /// Gold for Qawl Fasl: the dark pair is lighter so it reads on the night surface (≥ 4.5:1 on both).
    static var gold: Color { .kitDynamic(light: "#7A5710", dark: "#E0B45C") }
    static var goldFill: Color { .kitDynamic(light: "#B98A2C", dark: "#D9B25A") }
    static var ink: Color { .kitDynamic(light: "#1B2A52", dark: "#E8ECF7") }
    static var mist: Color { .kitDynamic(light: "#E9EEF8", dark: "#1C284E") }

    /// The nine category tiles' hues (HomeView's QAWL_CATEGORY_TILES tones), as a light/dark pair each.
    static func tone(_ i: Int) -> Color {
        let pairs: [(String, String)] = [
            ("#6E5F8E", "#B7A6F0"), ("#3F6E94", "#8FC1E6"), ("#A6603F", "#F0A184"), ("#35539A", "#8FA8E0"),
            ("#4F5B70", "#AAB4C6"), ("#2A7450", "#7CCBA0"), ("#7A5710", "#E6C27A"), ("#7A6A3C", "#D9C58A")]
        let p = pairs[((i % pairs.count) + pairs.count) % pairs.count]
        return .kitDynamic(light: p.0, dark: p.1)
    }

    static func service(_ s: TService) -> Color { .kitDynamic(light: s.accent, dark: s.accentDark) }
}

// MARK: - What a destination shows: the native screen, or the page as before

/// The web view is never taken out of the window (sign-in, payment, print, downloads and every web destination live in it).
/// The native screen is drawn above the very slot the page would have filled, and only while the page itself sits on that
/// destination's root. Another language, another destination: the page, exactly as before.
struct TebyanContent: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = TebyanNative.shared
    let id: String
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]
    var embedded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let screen = native.showsNative(for: id)
        ZStack {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .ignoresSafeArea(edges: ignoredEdges)
                .modifier(TWebLoading())
                .accessibilityHidden(screen != nil)
                .allowsHitTesting(screen == nil)
                .tWebCovered(screen != nil)
                // A destination that stays web has no navigation bar of its own in the split view (the sidebar button is the shell's);
                // a native screen brings its own, so the bar is hidden only while the page is the one on screen.
                .modifier(HideSplitBar(hidden: placement == .split && screen == nil))
            if let screen {
                TScreens.view(screen)
                    .environment(\.tbEnglish, native.english)
                    .environment(\.tbEmbedded, embedded)
                    .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
                    .environment(\.locale, TebyanLocale.locale(english: native.english))
                    .id(native.english)
                    .background(KitBackdrop().ignoresSafeArea())
                    .transition(KitMotion.page(reduce: reduceMotion))
            }
        }
        .animation(reduceMotion ? nil : KitMotion.pageAnimation, value: screen)
        .overlay(alignment: .bottomLeading) {
            if screen == nil, native.offersReturn(to: id) {
                TReturnButton(id: id).padding(14).transition(.scale.combined(with: .opacity))
            }
        }
    }
}

struct HideSplitBar: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        #if os(iOS)
        if hidden { content.toolbar(.hidden, for: .navigationBar) } else { content }
        #else
        content   // the Mac window keeps its one toolbar
        #endif
    }
}

/// From a web screen opened out of a native one: back to the native screen.
struct TReturnButton: View {
    let id: String
    @ObservedObject private var native = TebyanNative.shared
    var body: some View {
        let en = native.english
        Button { native.returnToNative(id) } label: {
            Label(en ? "Native screen" : "الشاشة الأصلية", systemImage: "rectangle.on.rectangle.angled")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        }
        .buttonStyle(KitPress())
        .foregroundStyle(KitTheme.accent)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .accessibilityHint(en ? "Returns to the native screen" : "يعود إلى الشاشة الأصلية")
    }
}

@MainActor
enum TScreens {
    @ViewBuilder
    static func view(_ screen: TScreen) -> some View {
        switch screen {
        case .qawl: QawlScreen()
        case .library: LibraryScreen()
        case .ask: AskScreen()
        case .services: ServicesScreen()
        }
    }
}

// MARK: - Navigation: own stack, or the parent's

struct TStack<Content: View>: View {
    @Environment(\.tbEmbedded) private var embedded
    @ViewBuilder var content: () -> Content
    var body: some View {
        if embedded { content() } else { NavigationStack { content() } }
    }
}

/// The reading width on a wide screen (iPad, Mac, Duo open): content never stretches edge to edge.
struct TReadable: ViewModifier {
    var maxWidth: CGFloat = 860
    func body(content: Content) -> some View { content.frame(maxWidth: maxWidth).frame(maxWidth: .infinity) }
}
extension View { func tReadable(_ width: CGFloat = 860) -> some View { modifier(TReadable(maxWidth: width)) } }

/// The loading mark for web tab switches (Duo rules q16); the Mac window has its own progress.
struct TWebLoading: ViewModifier {
    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content.duoTabLoading()
        #else
        content
        #endif
    }
}

/// iPhone Duo open flat and sideways: one wide column would be cut by the fold, so the screen becomes two pages that
/// meet at it. `first` comes first in reading order (the right page in Arabic). Everywhere else, and on the Mac, it is
/// the single reading column it always was. One layout, switched: folding keeps typed text and the scroll position.
struct TDuoPanes<First: View, Second: View>: View {
    var maxWidth: CGFloat = 860
    var spacing: CGFloat = KitTheme.Space.l
    @ViewBuilder var first: () -> First
    @ViewBuilder var second: () -> Second
    @Environment(\.tbEnglish) var en
    @State var pages: DuoPanes.Widths?

    var body: some View {
        let split = pages != nil
        let layout = split ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: spacing))
        layout {
            VStack(alignment: .leading, spacing: spacing) { first() }
                .padding(.horizontal, split ? KitTheme.Space.l : 0)
                .frame(width: pages.map { en ? $0.left : $0.right })
                .frame(maxWidth: split ? nil : .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: spacing) { second() }
                .padding(.horizontal, split ? KitTheme.Space.l : 0)
                .frame(width: pages.map { en ? $0.right : $0.left })
                .frame(maxWidth: split ? nil : .infinity, alignment: .leading)
        }
        .padding(.horizontal, split ? 0 : KitTheme.Space.l)
        .padding(.vertical, KitTheme.Space.l)
        .frame(maxWidth: split ? .infinity : maxWidth)
        .frame(maxWidth: .infinity)
        #if canImport(UIKit)
        .background(DuoPaneProbe { pages = $0 })
        #endif
    }
}

#if canImport(UIKit)
/// Where the column sits in the window (physical coordinates, whatever the reading direction) and where the fold is.
private struct DuoPaneProbe: UIViewRepresentable {
    let report: (DuoPanes.Widths?) -> Void
    func makeUIView(context: Context) -> Probe { Probe(report) }
    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        private let report: (DuoPanes.Widths?) -> Void
        private var last: DuoPanes.Widths??
        init(_ report: @escaping (DuoPanes.Widths?) -> Void) {
            self.report = report
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }
        override func didMoveToWindow() { super.didMoveToWindow(); setNeedsLayout() }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            let frame = convert(bounds, to: window)
            var divisionX: CGFloat?
            if #available(iOS 27.1, *) {
                divisionX = window.reservedRegions(kind: .division).map(\.frame).first { $0.height > $0.width }?.midX
            }
            let next = DuoPanes.widths(window: window.bounds.size, phone: traitCollection.userInterfaceIdiom == .phone,
                                       contentMinX: frame.minX, contentWidth: frame.width, divisionX: divisionX)
            if case .some(let previous) = last, previous == next { return }
            last = .some(next)
            DispatchQueue.main.async { [report] in report(next) }
        }
    }
}
#endif

/// Refresh (⌘R on a keyboard) and «open on the web» in every native screen's bar.
struct TMenu: ToolbarContent {
    @Environment(\.tbEnglish) private var en
    var screen: TScreen
    var refresh: () -> Void
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button { refresh() } label: { Label(en ? "Refresh" : "تحديث", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
                Button { TebyanNative.shared.forceWeb(screen.destination) } label: { Label(en ? "Open this screen on the web" : "افتح هذه الشاشة في الويب", systemImage: "safari") }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(en ? "More options" : "المزيد من الخيارات")
#if canImport(UIKit) // Duo rail: the shell that defines these buttons is iPhone/iPad only
            // One group, in الجدول's order (⋯, search, «؟», bell): one glass capsule atop the side bar on Duo closed.
            ShellRailButtons(guide: {
                TebyanNative.shared.forceWeb(screen.destination)
                ShellRailButtons.openGuide()
            })
#endif
        }
    }
}

// MARK: - Depth: the brand hero, calm motion

/// The site's deep surface (lapis into ink, deeper at night) with a soft glow and a slowly turning eight-point star,
/// the site's own `star8` motif, drawn faintly. With Reduce Motion nothing moves.
struct THero<Content: View>: View {
    var gold = false
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @State private var turn = false

    private var top: Color { .kitDynamic(light: "#35539A", dark: "#1F2E5C") }
    private var bottom: Color { .kitDynamic(light: "#1B2A52", dark: "#0F1630") }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KitTheme.Radius.l + 4, style: .continuous)
        content
            .foregroundStyle(Color.white)
            .padding(KitTheme.Space.l + 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [(gold ? Color(kitHex: "#D9B25A").opacity(0.30) : Color(kitHex: "#6F8BD6").opacity(0.38)), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
                }
                // The ornament is an overlay of the surface, so it can never make the surface bigger than its text.
                .overlay(alignment: direction == .rightToLeft ? .topLeading : .topTrailing) {
                    ZStack {
                        Star8()
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                            .frame(width: 190, height: 190)
                            .rotationEffect(.degrees(turn ? 45 : 0))
                            .offset(x: direction == .rightToLeft ? 30 : -30, y: 10)
                        Star8()
                            .stroke((gold ? Color(kitHex: "#D9B25A") : Color.white).opacity(0.18), lineWidth: 1)
                            .frame(width: 120, height: 120)
                            .rotationEffect(.degrees(turn ? -30 : 0))
                            .offset(x: direction == .rightToLeft ? 78 : -78, y: 70)
                    }
                    .frame(width: 0, height: 0)
                }
                .clipShape(shape)
                .accessibilityHidden(true)
            )
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
            .shadow(color: Color(kitHex: "#1B2A52").opacity(0.30), radius: 18, y: 10)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 60).repeatForever(autoreverses: true)) { turn = true }
            }
    }
}

/// Two squares laid across each other: an eight-point star.
struct Star8: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for k in 0..<2 {
            let off = Double(k) * .pi / 4
            for i in 0..<4 {
                let a = off + Double(i) * .pi / 2 + .pi / 4
                let pt = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - Small parts

struct TSectionHeader: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var tint: Color = KitTheme.accent
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(tint).imageScale(.medium) }
            Text(title).font(KitTheme.headline()).foregroundStyle(KitTheme.textPrimary)
            Spacer(minLength: 6)
            if let detail { Text(verbatim: detail).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// A search field with a clear button; the kit's own colours so it reads in both appearances.
struct TSearchField: View {
    @Binding var text: String
    let prompt: String
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.tbEnglish) private var en

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(focused ? KitTheme.accent : KitTheme.textSecondary)
            TextField("", text: $text, prompt: Text(prompt).foregroundColor(KitTheme.textSecondary))
                .focused($focused)
                .multilineTextAlignment(.leading)
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .foregroundStyle(KitTheme.textPrimary)
                .font(.body.weight(.medium))
                .autocorrectionDisabled(false)
            if !text.isEmpty {
                Button { text = ""; KitHaptics.tap() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(KitTheme.textSecondary)
                }
                .accessibilityLabel(en ? "Clear" : "مسح")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(KitTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(focused ? KitTheme.accent : KitTheme.separator, lineWidth: focused ? 1.6 : 1))
        .shadow(color: .black.opacity(focused ? 0.10 : 0.04), radius: focused ? 10 : 4, y: 3)
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// A selectable pill (a category, an age, a persona).
struct TPill: View {
    let title: String
    var symbol: String? = nil
    var selected: Bool
    var tint: Color = KitTheme.accent
    var action: () -> Void
    var body: some View {
        Button { KitHaptics.select(); action() } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
            .foregroundStyle(selected ? Color.white : KitTheme.textPrimary)
            .background(Capsule().fill(selected ? AnyShapeStyle(tint == KitTheme.accent ? KitTheme.brand : tint) : AnyShapeStyle(KitTheme.surface)))
            .overlay(Capsule().strokeBorder(selected ? Color.clear : KitTheme.separator, lineWidth: 1))
        }
        .buttonStyle(KitPress())
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// The main action: lapis fill and white text (7.9:1) in both appearances.
struct TPrimaryButton: View {
    let title: String
    var symbol: String? = nil
    var busy = false
    var enabled = true
    var action: () -> Void
    var body: some View {
        Button { KitHaptics.tap(); action() } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) } else if let symbol { Image(systemName: symbol) }
                Text(title).font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .foregroundStyle(Color.white)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(
                LinearGradient(colors: [Color(kitHex: "#3F61AE"), Color(kitHex: "#35539A")], startPoint: .top, endPoint: .bottom)))
            .opacity(enabled ? 1 : 0.4)
            .shadow(color: Color(kitHex: "#35539A").opacity(enabled ? 0.30 : 0), radius: 10, y: 5)
        }
        .buttonStyle(KitPress())
        .disabled(!enabled || busy)
    }
}

/// A quieter action next to the main one.
struct TSecondaryButton: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = KitTheme.accent
    var action: () -> Void
    var body: some View {
        Button { KitHaptics.tap(); action() } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundStyle(tint)
            .background(Capsule().fill(tint.opacity(0.12)))
            .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(KitPress())
    }
}

/// Chips and pills wrap onto new lines (and follow the reading direction).
/// A horizontal row that always opens at its leading end. In a pushed screen, in right-to-left, a plain horizontal
/// ScrollView can open already scrolled by a few items (the first pill, even the selected tab, off the edge).
struct THScroll<Content: View>: View {
    static var firstID: String { "tebyan.hscroll.first" }
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { content.id(Self.firstID) }
                .onAppear { DispatchQueue.main.async { proxy.scrollTo(Self.firstID, anchor: .leading) } }
        }
    }
}

struct TFlow: Layout {
    var spacing: CGFloat = 8
    @Environment(\.layoutDirection) private var direction

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        let rows = rows(in: w, subviews)
        let h = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(in: bounds.width, subviews) {
            var x = direction == .rightToLeft ? bounds.maxX : bounds.minX
            for i in row.indices {
                let s = subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                let px = direction == .rightToLeft ? x - s.width : x
                subviews[i].place(at: CGPoint(x: px, y: y), proposal: ProposedViewSize(s))
                x += (direction == .rightToLeft ? -1 : 1) * (s.width + spacing)
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }
    private func rows(in width: CGFloat, _ subviews: Subviews) -> [Row] {
        var out: [Row] = [Row()]
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            let add = (out[out.count - 1].indices.isEmpty ? 0 : spacing) + s.width
            if out[out.count - 1].width + add > width, !out[out.count - 1].indices.isEmpty { out.append(Row()) }
            let r = out.count - 1
            out[r].width += (out[r].indices.isEmpty ? 0 : spacing) + s.width
            out[r].height = max(out[r].height, s.height)
            out[r].indices.append(i)
        }
        return out
    }
}

/// Stat tiles sit side by side, and stack when the text is too large for that.
struct TStatRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: KitTheme.Space.m) { content }
            VStack(spacing: KitTheme.Space.m) { content }
        }
    }
}

struct TStat: View {
    let value: String
    let label: String
    var tint: Color = KitTheme.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: value).font(KitTheme.number(.title2)).foregroundStyle(tint)
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A confirmation that appears for a moment

struct TToastModifier: ViewModifier {
    @Binding var message: String?
    var symbol = "checkmark.circle.fill"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                HStack(spacing: 8) {
                    Image(systemName: symbol).foregroundStyle(Color(kitHex: "#7CCBA0"))
                    Text(message).font(.subheadline.weight(.semibold)).foregroundStyle(Color.white)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Capsule().fill(Color(kitHex: "#1B2A52")))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                .padding(.bottom, 20)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: message) {
                    try? await Task.sleep(nanoseconds: 2_300_000_000)
                    withAnimation(reduceMotion ? nil : KitMotion.spring) { self.message = nil }
                }
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(reduceMotion ? nil : KitMotion.spring, value: message)
    }
}
extension View { func tToast(_ message: Binding<String?>) -> some View { modifier(TToastModifier(message: message)) } }

// MARK: - Answer text (the Oracle's markdown)

struct TBlocksView: View {
    let blocks: [TBlock]
    var accent: Color = KitTheme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let level, let t):
                    inline(t).font(level == 1 ? .title3.weight(.bold) : level == 2 ? .headline : .subheadline.weight(.bold))
                        .foregroundStyle(level == 3 ? KitTheme.textSecondary : accent)
                        .padding(.top, level == 1 ? 6 : 2)
                        .accessibilityAddTraits(.isHeader)
                case .paragraph(let t): inline(t).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(5)
                case .bullet(let t):
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(accent).frame(width: 6, height: 6).offset(y: -2).accessibilityHidden(true)
                        inline(t).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(4)
                    }
                case .numbered(let n, let t):
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: n).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Color.white)
                            .frame(minWidth: 22, minHeight: 22).background(Circle().fill(KitTheme.brand)).accessibilityHidden(true)
                        inline(t).font(.body).foregroundStyle(KitTheme.textPrimary).lineSpacing(4)
                    }
                case .quote(let t):
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.6)).frame(width: 3)
                        inline(t).font(.body.italic()).foregroundStyle(KitTheme.textSecondary).lineSpacing(4)
                    }
                case .rule: Divider()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func inline(_ s: String) -> Text {
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) { return Text(a) }
        return Text(verbatim: s)
    }
}

/// Opens a link only if it is a plain web address.
func tOpen(_ url: URL?) {
    guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
    #if canImport(UIKit)
    UIApplication.shared.open(url)
    #else
    NSWorkspace.shared.open(url)
    #endif
}

// MARK: - The few modifiers that exist on iOS only (the same screens are compiled into the Mac app)

extension View {
    /// A compact title in the navigation bar; the Mac window's title bar is already that.
    @ViewBuilder func tInlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// A sheet on the Mac has no size of its own (it shrinks to its content, or a scroll view collapses it), so each
    /// one is given a real window size there. iOS sheets are untouched.
    @ViewBuilder func tMacSheetSize(minWidth: CGFloat = 460, idealWidth: CGFloat = 560, minHeight: CGFloat = 420, idealHeight: CGFloat = 620) -> some View {
        #if os(macOS)
        frame(minWidth: minWidth, idealWidth: idealWidth, minHeight: minHeight, idealHeight: idealHeight)
        #else
        self
        #endif
    }

    /// The page while a native screen is drawn above it. On the Mac the web view is an AppKit view inside the SwiftUI
    /// window, so it is also made fully transparent there: it stays in the window (the page keeps serving the native
    /// screens) but can never show through or take a click. iOS keeps its layering exactly as it was.
    @ViewBuilder func tWebCovered(_ covered: Bool) -> some View {
        #if os(macOS)
        opacity(covered ? 0 : 1)
        #else
        self
        #endif
    }

    /// An email-or-phone field: the email keyboard and no capitals where there is an on-screen keyboard.
    @ViewBuilder func tContactField() -> some View {
        #if os(iOS)
        textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
