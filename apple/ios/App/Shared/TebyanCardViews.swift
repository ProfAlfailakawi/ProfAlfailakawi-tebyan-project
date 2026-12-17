import SwiftUI

// MARK: - The card's pictures (SwiftUI only: no ActivityKit, no WidgetKit, so the Mac renders them for the gallery)
//
// The widget extension puts these inside its Lock Screen and Dynamic Island regions; the screenshot gallery draws the same views
// on the Mac. They follow the kit's rules: one hero (the time, which the SYSTEM counts: a Live Activity cannot redraw itself, so a
// number baked into text would be old a second later), the compact island is an icon and one value with no words, Latin digits,
// one mark per state (a finished card is one check, never two), nothing here makes a sound, and no logo is drawn: SF Symbols only.
// The card is always on its own dark ground, so it reads the same in light and dark.

enum TebyanCardStyle {
    /// White (and white at 80 %) on the lapis-to-night ground is >= 5.6:1; the gold is the site's own and reads at >= 7:1 on it.
    static let secondary = Color.white.opacity(0.80)
    static let track = Color.white.opacity(0.22)

    /// The accent. In the system's tinted or clear look (`LiveRenderStyle` accented / vibrant, best effort and unverified on a Live Activity)
    /// the gold gives way to plain white, because the system recolours everything and a saturated fill would not survive it. The card's
    /// ground is always dark, so white is the legible choice there.
    static func tint(dimmed: Bool, stale: Bool = false, style: LiveRenderStyle = .fullColor) -> Color {
        let base = style.isFullColor ? TebyanPalette.gold : Color.white
        return dimmed || stale ? base.opacity(0.65) : base
    }

    /// The one mark that says what the card is doing.
    static func symbol(_ mode: TebyanListenState.Mode) -> String {
        switch mode {
        case .playing: return "waveform"
        case .paused: return "pause.fill"
        case .finished: return "checkmark.circle.fill"
        case .stale: return "clock.badge.exclamationmark"
        case .preparingAudio: return "hourglass"
        case .preparingAnswer: return "sparkles"
        case .answerReady: return "checkmark.seal.fill"
        }
    }
}

// MARK: - Season (Phase 10, charter 4.6): Ramadan only, a tint and one small symbol, never a new structure

/// Which season's touch the card carries. Ramadan comes from the kit's embedded Umm al-Qura table, computed on the device with no
/// network and no server field. Exam and competition days are not known to this app, so none is injected and they never happen.
/// There is NO per-person switch: a widget extension has no shared settings channel (no App Groups), so the only switch is this
/// compile-time kill flag; reverting it to `false` (one line) removes the touch everywhere.
enum TebyanSeason {
    static let enabled = true

    static func visual(now: Date, enabled: Bool = TebyanSeason.enabled, timeZone: TimeZone = .current) -> LiveSeasonVisual? {
        guard enabled else { return nil }
        return LiveSeasonVisual.of(LiveSeasonCalendar.current(now: now, timeZone: timeZone))
    }
}

/// The one small season symbol (a system moon; never an image or a logo). Hidden from VoiceOver: it adds no words.
struct TebyanSeasonMark: View {
    let season: LiveSeasonVisual
    var dimmed = false
    var size: CGFloat = 12
    @Environment(\.liveRenderStyle) private var style
    @Environment(\.isLuminanceReduced) private var alwaysOn
    var body: some View {
        // The always-on screen keeps only what the card says: no seasonal moon there.
        if !dimmed && !alwaysOn { mark }
    }
    private var mark: some View {
        Image(systemName: season.symbol).font(.system(size: size, weight: .semibold))
            .foregroundStyle(style.isFullColor ? season.dark.color : TebyanCardStyle.tint(dimmed: false, style: style))
            .accessibilityHidden(true)
    }
}

/// What a button on the card does. The widget makes each button (its own intent or link); the views only draw the label.
enum TebyanCardAction: Equatable {
    case toggle, skip, ask, open, hide

    /// The buttons a mode offers, left to right. A playing or paused card steers a clip that is already loaded; nothing here starts one.
    static func actions(for mode: TebyanListenState.Mode) -> [TebyanCardAction] {
        switch mode {
        case .playing, .paused: return [.toggle, .skip, .hide]
        case .finished, .answerReady: return [.ask, .hide]
        case .stale, .preparingAudio, .preparingAnswer: return [.open, .hide]
        }
    }

    func title(_ mode: TebyanListenState.Mode, english en: Bool) -> String {
        switch self {
        case .toggle: return mode == .playing ? (en ? "Pause" : "إيقاف مؤقت") : (en ? "Play" : "تشغيل")
        case .skip: return en ? "+15 s" : "+15 ث"
        case .ask: return mode == .answerReady ? (en ? "Open" : "افتح") : (en ? "Ask" : "اسأل")
        case .open: return en ? "Open" : "افتح"
        case .hide: return en ? "Hide" : "إخفاء"
        }
    }

    func symbol(_ mode: TebyanListenState.Mode) -> String {
        switch self {
        case .toggle: return mode == .playing ? "pause.fill" : "play.fill"
        case .skip: return "goforward.15"
        case .ask: return mode == .answerReady ? "arrow.up.forward.app" : "questionmark.bubble.fill"
        case .open: return "arrow.up.forward.app"
        case .hide: return "eye.slash"
        }
    }

    var isMain: Bool { self != .hide && self != .skip }
}

/// One button's picture. At the largest text sizes the words give way to the icon (still spoken).
struct TebyanActionLabel: View {
    let action: TebyanCardAction
    let mode: TebyanListenState.Mode
    let english: Bool
    var dimmed = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        let title = action.title(mode, english: english)
        Group {
            if type.isAccessibilitySize {
                Image(systemName: action.symbol(mode)).accessibilityLabel(Text(verbatim: title))
            } else {
                Label(title, systemImage: action.symbol(mode)).labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .foregroundStyle(action.isMain && !dimmed && style.isFullColor ? TebyanPalette.night : Color.white)
        .background(fill, in: Capsule())
        // Tinted look: the main button is told apart by a ring, so its fill can stay faint enough for the words (>= 4.5:1).
        .overlay(Capsule().strokeBorder(Color.white.opacity(action.isMain && !dimmed && !style.isFullColor ? 0.85 : 0), lineWidth: 1))
    }
}

private extension TebyanActionLabel {
    /// Gold for the main button; a light fill (by opacity, not colour) in the tinted look, so nothing leans on a saturated fill.
    var fill: AnyShapeStyle {
        guard action.isMain && !dimmed else { return AnyShapeStyle(Color.white.opacity(0.16)) }
        return style.isFullColor ? AnyShapeStyle(TebyanPalette.gold) : AnyShapeStyle(Color.white.opacity(0.18))
    }
}

/// The round mark at the card's leading edge.
struct TebyanCardGlyph: View {
    let mode: TebyanListenState.Mode
    var plain = false
    var dimmed = false
    var size: CGFloat = 15
    /// A season tints the disc only (the symbol and its gold stay); nil everywhere the island is compact or minimal.
    var season: LiveSeasonVisual? = nil
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        ZStack {
            if !plain { Circle().fill(disc) }
            Image(systemName: TebyanCardStyle.symbol(mode)).font(.system(size: size, weight: .bold))
                .foregroundStyle(TebyanCardStyle.tint(dimmed: dimmed, stale: mode == .stale, style: style))
        }
    }

    private var disc: Color {
        if let season, style.isFullColor { return season.dark.color.opacity(dimmed ? 0.10 : 0.24) }
        return Color.white.opacity(dimmed ? 0.08 : 0.14)
    }
}

/// The hero number: the time left while it plays (counted by the system), frozen on pause, the time spent while a wait goes on.
/// A finished, ready or old card has no number (its mark and its words say it): never a frozen «0:00», never a second check.
/// `driven` is true inside a real Live Activity (the system counts), false in the gallery (a still frame).
struct TebyanCardClock: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var driven = true
    var now = Date()
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        Group {
            switch mode {
            case .playing:
                if driven, state.end > now {
                    Text(timerInterval: now...state.end, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                        .multilineTextAlignment(.trailing)
                } else {
                    Text(verbatim: TebyanListenState.clock(max(0, state.end.timeIntervalSince(now))))
                }
            case .paused:
                Text(verbatim: TebyanListenState.clock(state.remaining()))
            case .preparingAudio, .preparingAnswer:
                // The time the person has waited: it counts up by itself and stops at the longest wait, when the card goes old.
                if driven, state.start < state.end, now < state.end {
                    Text(timerInterval: state.start...state.end, pauseTime: nil, countsDown: false, showsHours: false)
                        .multilineTextAlignment(.trailing)
                } else {
                    Text(verbatim: TebyanListenState.clock(min(max(0, now.timeIntervalSince(state.start)), state.duration)))
                }
            case .finished, .stale, .answerReady:
                EmptyView()
            }
        }
        .monospacedDigit().contentTransition(.numericText())
        .foregroundStyle(luminanceReduced ? Color.white.opacity(0.65) : Color.white)
        .lineLimit(1).minimumScaleFactor(0.5)
        // Latin digits in both languages, laid out left to right.
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.locale, Locale(identifier: "en_US_POSIX"))
    }

    /// True when the card has a number to draw.
    static func hasNumber(_ mode: TebyanListenState.Mode) -> Bool {
        switch mode {
        case .playing, .paused, .preparingAudio, .preparingAnswer: return true
        case .finished, .stale, .answerReady: return false
        }
    }
}

/// The progress bar: the system moves it while the clip plays; a paused card shows where it stopped. A wait has no bar
/// (nobody knows how far it is, and a bar that looks live and is not would lie).
struct TebyanCardBar: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var driven = true
    var now = Date()
    var dimmed = false
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        Group {
            switch mode {
            case .playing where driven && state.end > state.start && state.end > now:
                ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear).tint(TebyanCardStyle.tint(dimmed: dimmed, style: style))
            case .playing, .paused:
                Capsule().fill(TebyanCardStyle.track)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(TebyanCardStyle.tint(dimmed: dimmed, style: style)).frame(width: g.size.width * state.fraction(at: now))
                        }
                    }
                    .frame(height: 6)
            default:
                EmptyView()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)   // the time left is in the card's one spoken sentence
    }
}

/// «و1 غيرها»: the chip of the priority engine (one card per person; the others are only this number).
struct TebyanCardChip: View {
    let text: String
    var dimmed = false
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Text(verbatim: text).font(.caption2.weight(.semibold)).foregroundStyle(TebyanCardStyle.tint(dimmed: dimmed, style: style)).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(TebyanCardStyle.tint(dimmed: dimmed, style: style).opacity(0.16)))
    }
}

/// The public category and the app's name; the category is hidden while the phone is locked.
struct TebyanCardDetail: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var body: some View {
        Text(verbatim: state.detail(mode)).font(.caption).foregroundStyle(TebyanCardStyle.secondary).lineLimit(1).privacySensitive()
    }
}

private struct TebyanStandSize: ViewModifier {
    let stand: Bool
    func body(content: Content) -> some View {
        if stand { content.environment(\.dynamicTypeSize, .xxxLarge) } else { content }
    }
}

// MARK: - The Lock Screen, the expanded island, the Always-On display and (scaled) a stand

struct TebyanCardBody<Control: View>: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var dimmed = false
    var stand = false
    var driven = true
    var now = Date()
    /// The sentence a screen reader says for the information part of the card (the buttons keep their own words).
    var spoken: String? = nil
    /// The season's touch (Ramadan), already decided by the caller (`TebyanSeason.visual`); nil draws the card exactly as before.
    var season: LiveSeasonVisual? = nil
    let control: (TebyanCardAction) -> Control

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.liveRenderStyle) private var style
    @ScaledMetric(relativeTo: .title) private var hero: CGFloat = 22

    private var scale: CGFloat { stand ? 1.5 : 1 }
    /// A phone-sized region at a large text size shows only the essentials; a stand has room for everything.
    private var essentialsOnly: Bool { type.isAccessibilitySize && !stand }

    var body: some View {
        let big = essentialsOnly
        let info = VStack(alignment: .leading, spacing: 10 * scale) {
            HStack(alignment: .center, spacing: 12 * scale) {
                TebyanCardGlyph(mode: mode, dimmed: dimmed, size: 15 * scale, season: season).frame(width: 40 * scale, height: 40 * scale)
                VStack(alignment: .leading, spacing: 3 * scale) {
                    HStack(spacing: 5 * scale) {
                        Text(verbatim: state.title(mode)).font(.caption.weight(.semibold)).foregroundStyle(TebyanCardStyle.tint(dimmed: dimmed, style: style))
                        if let season { TebyanSeasonMark(season: season, dimmed: dimmed, size: 11 * scale) }
                    }
                    Text(verbatim: state.line(mode)).font(.headline).foregroundStyle(.white)
                        .lineLimit(big ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if TebyanCardClock.hasNumber(mode) {
                    TebyanCardClock(state: state, mode: mode, driven: driven, now: now)
                        .font(.system(size: hero, weight: .bold, design: .rounded)).frame(minWidth: 52 * scale, alignment: .trailing)
                }
            }
            TebyanCardBar(state: state, mode: mode, driven: driven, now: now, dimmed: dimmed).frame(height: 6)
            if !big {
                HStack(spacing: 8) {
                    TebyanCardDetail(state: state, mode: mode)
                    if let chip = state.chip() { TebyanCardChip(text: chip, dimmed: dimmed) }
                    Spacer(minLength: 0)
                }
            }
        }
        VStack(alignment: .leading, spacing: 10 * scale) {
            if let spoken { info.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: spoken)) } else { info }
            HStack(spacing: 8 * scale) {
                ForEach(Array(TebyanCardAction.actions(for: mode).enumerated()), id: \.offset) { _, action in control(action) }
            }
        }
        .padding(16 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(mode == .stale ? 0.85 : 1)
        // On a stand the card is read from a distance: the same words one text size up (an environment size, never a fixed point size).
        .modifier(TebyanStandSize(stand: stand))
    }
}

// MARK: - The small family (Apple Watch Smart Stack, CarPlay): the number (if any) and one line

struct TebyanCardSmall: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var driven = true
    var now = Date()
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TebyanCardGlyph(mode: mode, plain: true, dimmed: luminanceReduced)
                Spacer(minLength: 4)
                TebyanCardClock(state: state, mode: mode, driven: driven, now: now).font(.headline.weight(.bold))
            }
            Text(verbatim: state.line(mode)).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The island: compact (an icon and one value, no words) and minimal

struct TebyanCardCompactLeading: View {
    let mode: TebyanListenState.Mode
    var body: some View { TebyanCardGlyph(mode: mode, plain: true) }
}

struct TebyanCardCompactTrailing: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var driven = true
    var now = Date()
    var body: some View {
        // An icon and one value, never a word: a card with no number (finished, ready, old) is the leading mark and an empty side.
        if TebyanCardClock.hasNumber(mode) {
            TebyanCardClock(state: state, mode: mode, driven: driven, now: now).font(.caption.weight(.semibold)).frame(maxWidth: 48)
        } else {
            EmptyView()
        }
    }
}

struct TebyanCardMinimal: View {
    let mode: TebyanListenState.Mode
    var body: some View { TebyanCardGlyph(mode: mode, plain: true) }
}
