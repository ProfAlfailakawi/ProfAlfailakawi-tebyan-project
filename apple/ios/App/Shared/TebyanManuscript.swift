import SwiftUI

// MARK: - The widgets' own pictures: a quiet manuscript page (DESIGN.md «مشكاة ومخطوطة»)
//
// A ruled page (a double gold frame with a small diamond at each corner), an eight-point rosette drawn in code as the
// section mark, and a thread with a diamond between the question and its answer. Ink on cool paper by day, on lapis night
// after dark. SwiftUI only (no WidgetKit), so the Mac renders the same views for the gallery. Public library content only.

/// The colours of the page. `plain` is the tinted, clear and background-less look: the system's own inks, nothing by colour.
struct TebyanInk {
    var dark: Bool
    var plain: Bool

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var paper: Color { Self.rgb(dark ? 0x0F1630 : 0xFBFBFD) }
    var paperEdge: Color { Self.rgb(dark ? 0x172142 : 0xF5F6F9) }
    var ink: Color { plain ? .primary : Self.rgb(dark ? 0xE8ECF7 : 0x1B2A52) }
    var soft: Color { plain ? .secondary : Self.rgb(dark ? 0xC3CCE2 : 0x465568) }
    var goldInk: Color { plain ? .primary : Self.rgb(dark ? 0xE6C27A : 0x7A5710) }
    /// Ornament only, never words.
    var gold: Color { plain ? .primary : Self.rgb(dark ? 0xD9B25A : 0xB98A2C) }
}

/// Two squares laid across each other: the eight-point mark manuscripts set between verses and at section heads.
struct TebyanRosette: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), outer = min(r.width, r.height) / 2, inner = outer * 0.766
        for i in 0..<16 {
            let a = Double(i) * .pi / 8 - .pi / 2, d = i.isMultiple(of: 2) ? outer : inner
            let q = CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a))
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: c.x - outer * 0.24, y: c.y - outer * 0.24, width: outer * 0.48, height: outer * 0.48))
        return p
    }
}

struct TebyanDiamond: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// The paper and its ruling. Behind the words only; it carries no meaning.
struct TebyanPage: View {
    let ink: TebyanInk
    var body: some View {
        ZStack {
            LinearGradient(colors: [ink.paper, ink.paperEdge], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                let outer = CGRect(origin: .zero, size: g.size).insetBy(dx: 6, dy: 6)
                ZStack {
                    RoundedRectangle(cornerRadius: 17, style: .continuous).path(in: outer).stroke(ink.gold.opacity(0.75), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 14, style: .continuous).path(in: outer.insetBy(dx: 3, dy: 3)).stroke(ink.gold.opacity(0.35), lineWidth: 0.5)
                }
            }
        }
    }
}

/// The thread between a question and its answer.
struct TebyanThread: View {
    let ink: TebyanInk
    var body: some View {
        HStack(spacing: 5) {
            Rectangle().fill(ink.gold.opacity(0.55)).frame(height: 0.75)
            TebyanDiamond().fill(ink.gold).frame(width: 5, height: 5)
            Rectangle().fill(ink.gold.opacity(0.55)).frame(height: 0.75)
        }
        .accessibilityHidden(true)
    }
}

private struct TebyanGalleryKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The Mac gallery cannot draw a link: it draws the words alone.
    var tebyanGallery: Bool {
        get { self[TebyanGalleryKey.self] }
        set { self[TebyanGalleryKey.self] = newValue }
    }
}

struct TebyanTap<Content: View>: View {
    let url: URL
    @ViewBuilder var content: Content
    @Environment(\.tebyanGallery) private var gallery
    var body: some View {
        if gallery { content } else { Link(destination: url) { content } }
    }
}

struct TebyanHead<Trailing: View>: View {
    let title: String
    let ink: TebyanInk
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 5) {
            TebyanRosette().fill(ink.gold, style: FillStyle(eoFill: true)).frame(width: 13, height: 13).accessibilityHidden(true)
            Text(verbatim: title).font(.caption.weight(.bold)).foregroundStyle(ink.goldInk).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            trailing
        }
    }
}

/// The disc (or, in the plain look, the ring) «التالي» sits on: an arrow that stays visible when the system recolours it.
struct TebyanNextMark: View {
    let ink: TebyanInk
    var body: some View {
        Image(systemName: "arrow.forward")
            .font(.caption.weight(.bold))
            .foregroundStyle(ink.plain ? Color.primary : ink.paper)
            .frame(width: 24, height: 24)
            .background(Circle().fill(ink.plain ? Color.clear : ink.goldInk))
            .overlay(Circle().strokeBorder(ink.plain ? Color.primary : Color.clear, lineWidth: 1.2))
    }
}

/// One question as the page's own matter: large, with its answer below the thread when there is room.
/// «سؤال اليوم» and the chosen-category widget share it.
struct TebyanFolio<Trailing: View>: View {
    let item: TebyanDaily?
    let title: String
    let english: Bool
    let medium: Bool
    let ink: TebyanInk
    var note: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TebyanHead(title: title, ink: ink) { trailing }
            if let item {
                // A religious answer is never cut: it shows whole, or the question stands alone (small: always alone).
                Group {
                    if medium {
                        ViewThatFits(in: .vertical) {
                            VStack(alignment: .leading, spacing: 4) {
                                question(item)
                                TebyanThread(ink: ink)
                                Text(verbatim: item.summary).font(.caption).foregroundStyle(ink.soft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            question(item)
                        }
                    } else {
                        question(item)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                if let note { Text(verbatim: note).font(.caption2).foregroundStyle(ink.goldInk).lineLimit(1).minimumScaleFactor(0.7) }
            } else {
                Spacer(minLength: 2)
                TebyanEmpty(english: english, ink: ink)
                Spacer(minLength: 0)
            }
        }
    }

    private func question(_ item: TebyanDaily) -> some View {
        Text(verbatim: item.question).font(medium ? .headline.weight(.bold) : .subheadline.weight(.bold))
            .foregroundStyle(ink.ink).lineLimit(medium ? 2 : 4).minimumScaleFactor(0.85)
    }
}

struct TebyanEmpty: View {
    let english: Bool
    let ink: TebyanInk
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: english ? "The page is still blank" : "الصفحة لم تُكتب بعد")
                .font(.subheadline.weight(.bold)).foregroundStyle(ink.ink).lineLimit(2)
            Text(verbatim: english ? "Open Tebyan and visit Qawl Fasl" : "افتح تبيان وادخل «قول فصل»")
                .font(.caption2).foregroundStyle(ink.soft).lineLimit(2)
        }
    }
}

/// «نظرة موجزة»: two questions from other categories than today's, and «اسأل تبيان».
struct TebyanIndexPage: View {
    enum Size { case small, medium, large }
    let items: [TebyanDaily]
    let english: Bool
    let size: Size
    let ink: TebyanInk
    private var title: String { english ? "Also in Qawl Fasl" : "من أبواب قول فصل" }
    private var ask: String { english ? "Ask Tebyan" : "اسأل تبيان" }

    var body: some View {
        VStack(alignment: .leading, spacing: size == .large ? 8 : 4) {
            TebyanHead(title: size == .small ? (items.first?.category ?? title) : title, ink: ink) {
                if size == .medium { askMark }
            }
            if items.isEmpty {
                Spacer(minLength: 0)
                TebyanEmpty(english: english, ink: ink)
                Spacer(minLength: 0)
            } else if size == .small {
                Spacer(minLength: 2)
                Text(verbatim: items[0].question).font(.subheadline.weight(.bold)).foregroundStyle(ink.ink)
                    .lineLimit(4).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            } else if size == .medium {
                Spacer(minLength: 0)
                list(answers: 0)
                Spacer(minLength: 0)
            } else {
                // Large: as many answers as fit whole (both, the first, or none); never a cut one.
                ViewThatFits(in: .vertical) {
                    list(answers: 2)
                    list(answers: 1)
                    list(answers: 0)
                }
                .frame(maxHeight: .infinity)
            }
            if size == .large { askMark.frame(maxWidth: .infinity) }
        }
    }

    private func list(answers: Int) -> some View {
        VStack(alignment: .leading, spacing: size == .large ? 8 : 4) {
            ForEach(Array(items.prefix(2).enumerated()), id: \.element.id) { n, item in
                if n > 0 { TebyanThread(ink: ink) }
                TebyanTap(url: TebyanLink.url(question: item.id)) { entry(item, answer: n < answers) }
            }
        }
    }

    private func entry(_ item: TebyanDaily, answer: Bool) -> some View {
        VStack(alignment: .leading, spacing: size == .large ? 5 : 1) {
            Text(verbatim: item.category).font(.caption2.weight(.semibold)).foregroundStyle(ink.goldInk).lineLimit(1)
            Text(verbatim: item.question).font(size == .large ? .headline : .footnote.weight(.bold)).foregroundStyle(ink.ink)
                .lineLimit(size == .large ? 2 : 1).minimumScaleFactor(0.85)
            if answer {
                Text(verbatim: item.summary).font(.caption).foregroundStyle(ink.soft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var askMark: some View {
        TebyanTap(url: TebyanLink.url(destination: "ask")) {
            Label { Text(verbatim: ask) } icon: { Image(systemName: "questionmark.bubble") }
                .font(.caption.weight(.bold)).foregroundStyle(ink.goldInk).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, size == .large ? 7 : 3)
                .frame(maxWidth: size == .large ? .infinity : nil)
                .overlay(Capsule().strokeBorder(ink.gold, lineWidth: 1))
        }
    }
}
