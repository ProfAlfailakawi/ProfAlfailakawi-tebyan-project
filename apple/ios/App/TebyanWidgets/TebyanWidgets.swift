import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

@main
struct TebyanWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TebyanDailyWidget()
        if #available(iOSApplicationExtension 18.0, *) { AskTebyanControl() }
        if #available(iOSApplicationExtension 18.0, *) { ExplainTebyanControl() }
        if #available(iOS 16.2, *) { TebyanListenLiveActivity() }
    }
}

/// Opens the app on the Ask screen with the question field focused (OpenAskTebyanIntent, Shared/TebyanAskIntent.swift);
/// the person still chooses whether to send a question.
@available(iOSApplicationExtension 18.0, *)
struct AskTebyanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "TebyanAsk") {
            ControlWidgetButton(action: OpenAskTebyanIntent()) {
                Label("اسأل تبيان", systemImage: "questionmark.bubble")
            }
        }
        .displayName("اسأل تبيان")
        .description("افتح شاشة السؤال في تبيان.")
    }
}

/// «اشرح لي»: the Ask screen with «اشرح لي ببساطة:» in the field (OpenExplainTebyanIntent); nothing is sent by itself.
@available(iOSApplicationExtension 18.0, *)
struct ExplainTebyanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "TebyanExplain") {
            ControlWidgetButton(action: OpenExplainTebyanIntent()) {
                Label("اشرح لي", systemImage: "lightbulb")
            }
        }
        .displayName("اشرح لي")
        .description("افتح «اسأل تبيان» على «اشرح لي ببساطة:» لتكمل سؤالك.")
    }
}

struct TebyanEntry: TimelineEntry {
    let date: Date
    let item: TebyanDaily?
    let english: Bool
    /// More than one question to step through: the «التالي» button shows (iOS 17, Home Screen sizes).
    var canStep = false
    /// The person stepped past today's question: the header no longer calls it «سؤال اليوم».
    var stepped = false
}

// MARK: - «التالي»: another question from the same list, right in the widget (iOS 17)
//
// Runs in the widget extension itself: it moves a small cursor kept in the extension's own defaults (no App Group, nothing
// of the person, only "how many steps past today's question"), and WidgetKit redraws. A new day starts on the day's question.

enum TebyanDailyStore {
    private static let key = "tebyan.widget.cursor"
    static func cursor() -> TebyanDailyCursor? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(TebyanDailyCursor.self, from: d)
    }
    static func save(_ c: TebyanDailyCursor) {
        if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func offset(on date: Date) -> Int { cursor()?.offset(on: date) ?? 0 }
}

@available(iOS 17.0, *)
struct NextDailyQuestionIntent: AppIntent {
    static var title: LocalizedStringResource = "السؤال التالي"
    static var description = IntentDescription("يعرض سؤالاً آخر من قول فصل في الودجت.")
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        let count = TebyanShared.readBriefing()?.items.count ?? 0
        guard count > 1 else { return .result() }
        let now = Date()
        TebyanDailyStore.save((TebyanDailyStore.cursor() ?? TebyanDailyCursor(day: 0, offset: 0)).advanced(now: now, count: count))
        return .result()
    }
}

struct TebyanProvider: TimelineProvider {
    func placeholder(in context: Context) -> TebyanEntry { TebyanEntry(date: Date(), item: Self.sample, english: false) }
    func getSnapshot(in context: Context, completion: @escaping (TebyanEntry) -> Void) {
        let b = TebyanShared.readBriefing()
        let now = Date()
        let step = TebyanDailyStore.offset(on: now)
        completion(TebyanEntry(date: now, item: b?.item(on: now, offset: step) ?? (context.isPreview ? Self.sample : nil),
                               english: b?.english ?? false, canStep: (b?.items.count ?? 0) > 1, stepped: step != 0))
    }
    /// One entry per coming midnight: the question changes by itself even if the app is not opened.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TebyanEntry>) -> Void) {
        let b = TebyanShared.readBriefing()
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let step = TebyanDailyStore.offset(on: now)
        let entries = (0..<7).compactMap { d -> TebyanEntry? in
            guard let day = cal.date(byAdding: .day, value: d, to: start) else { return nil }
            // Today keeps the step the person took with «التالي»; the coming days start on their own question.
            return TebyanEntry(date: d == 0 ? now : day, item: b?.item(on: day, offset: d == 0 ? step : 0),
                               english: b?.english ?? false, canStep: (b?.items.count ?? 0) > 1, stepped: d == 0 && step != 0)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    static let sample = TebyanDaily(id: "q1", question: "لماذا يكذب طفلي أحياناً؟", summary: "الكذب في الصغر غالباً خوف من العقاب أو رغبة في إرضائك، لا فساد في الخلق.", category: "السلوك")
}

struct TebyanDailyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TebyanDaily", provider: TebyanProvider()) { entry in
            TebyanDailyView(entry: entry).widgetURL(entry.item.map { TebyanLink.url(question: $0.id) } ?? TebyanLink.url(destination: "qawlfasl"))
        }
        .configurationDisplayName("قول فصل")
        .description("سؤال اليوم من مكتبة قول فصل وجوابه المختصر.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private extension View {
    /// iOS 17+: containerBackground لكل الأحجام (شفاف لشاشة القفل). iOS 16: خلفية مع حشوة للأحجام الرئيسية فقط.
    @ViewBuilder func fieldBackground(_ family: WidgetFamily) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            if isAccessory { self.containerBackground(for: .widget) { Color.clear } }
            else { self.containerBackground(for: .widget) { TebyanPalette.field } }
        } else {
            if isAccessory { self } else { self.padding(14).background(TebyanPalette.field) }
        }
    }
}

struct TebyanDailyView: View {
    let entry: TebyanEntry
    @Environment(\.widgetFamily) private var family
    private var en: Bool { entry.english }
    private var title: String { en ? "Qawl Fasl" : "قول فصل" }
    private var openText: String { en ? "Open Tebyan" : "افتح تبيان" }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            case .systemMedium: medium
            default: small
            }
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .fieldBackground(family)
    }

    private var inline: some View {
        if let i = entry.item { Text(i.question) } else { Text(title) }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let i = entry.item {
                Text(en ? "Question of the day" : "سؤال اليوم").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(i.question).font(.headline).lineLimit(2)
            } else { Text(openText).font(.headline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The header with «التالي» on its far side (only where the system makes widgets interactive).
    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Label(entry.stepped ? (en ? "Qawl Fasl" : "قول فصل") : (en ? "Question of the day" : "سؤال اليوم"), systemImage: "questionmark.bubble")
                .font(.caption.weight(.semibold)).foregroundStyle(TebyanPalette.gold)
                .lineLimit(1)
            Spacer(minLength: 4)
            if #available(iOS 17.0, *), entry.canStep, entry.item != nil {
                Button(intent: NextDailyQuestionIntent()) {
                    Image(systemName: "arrow.forward")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(TebyanPalette.night)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(TebyanPalette.gold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(en ? "Next question" : "السؤال التالي")
            }
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if let i = entry.item {
                Text(i.question).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(5)
            } else { Text(openText).font(.headline).foregroundStyle(.white) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if let i = entry.item {
                Text(i.question).font(.headline).foregroundStyle(.white).lineLimit(2)
                Text(i.summary).font(.caption).foregroundStyle(.white.opacity(0.82)).lineLimit(3)
            } else { Text(openText).font(.title3.weight(.bold)).foregroundStyle(.white) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Live Activity: an answer being read aloud

#if canImport(ActivityKit) && os(iOS)
/// Contrast: white (and white at 80 %) on the lapis-to-night ground is >= 5.6:1; the gold is the site's own and reads at >= 7:1
/// on that ground. The card is always on its own dark ground, so it is the same in light and dark. Digits are Latin in both
/// languages and the direction follows the words (LiveActivityKit's `liveDirection`), on the Island's regions too.
/// What it shows: «يُقرأ الجواب», the time left, the question's public category (privacy-sensitive; none for a high-risk
/// question). Never the question or the answer, never anything of the person.
private enum LiveInk {
    static let secondary = Color.white.opacity(0.80)
    static let track = Color.white.opacity(0.22)
}

private func tebyanHome(_ mode: TebyanListenState.Mode) -> URL {
    TebyanLink.url(destination: mode == .finished ? "ask" : "qawlfasl")
}

@available(iOS 16.2, *)
struct TebyanListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TebyanLiveAttributes.self) { context in
            let mode = context.state.mode(isStale: context.isStale)
            LiveFamily {
                TebyanLiveSmall(state: context.state, mode: mode)
            } full: {
                TebyanLiveCard(state: context.state, mode: mode)
            }
            .widgetURL(tebyanHome(mode))
        } dynamicIsland: { context in
            let s = context.state
            let mode = s.mode(isStale: context.isStale)
            let home = tebyanHome(mode)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: home) { TebyanLiveGlyph(mode: mode).frame(width: 34, height: 34) }
                        .accessibilityLabel(Text(verbatim: s.english ? "Open Qawl Fasl" : "افتح قول فصل"))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: home) {
                        TebyanLiveClock(state: s, mode: mode).font(.title3.weight(.bold)).foregroundStyle(.white)
                            .frame(maxWidth: 84, alignment: .trailing)
                    }
                    .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: home) {
                        Text(verbatim: s.line(mode)).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .liveSpoken(s.spoken(mode))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        TebyanLiveBar(state: s, mode: mode).frame(height: 6)
                        TebyanLiveDetail(state: s, mode: mode)
                        TebyanLiveButtons(state: s, mode: mode)
                    }
                    .liveTypeCap()
                    .liveDirection(english: s.english)
                }
            } compactLeading: {
                TebyanLiveGlyph(mode: mode, plain: true).accessibilityLabel(Text(verbatim: s.spoken(mode)))
            } compactTrailing: {
                TebyanLiveClock(state: s, mode: mode).font(.caption.weight(.semibold)).frame(maxWidth: 48)
                    .liveDirection(english: s.english)
            } minimal: {
                TebyanLiveGlyph(mode: mode, plain: true).accessibilityLabel(Text(verbatim: s.spoken(mode)))
            }
            .keylineTint(TebyanPalette.gold)
            .widgetURL(home)
        }
        .liveSmallFamily()
    }
}

/// Counts down by itself while it plays; stands still on pause; says so when the clip is over or the card is old.
@available(iOS 16.2, *)
private struct TebyanLiveClock: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        Group {
            switch mode {
            case .playing:
                let now = Date()   // one reading of the clock: a range whose start has passed its end would trap
                if state.end > now {
                    Text(timerInterval: now...state.end, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                        .monospacedDigit().multilineTextAlignment(.trailing)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                }
            case .paused:
                Text(verbatim: TebyanListenState.clock(state.remaining())).liveNumeric().multilineTextAlignment(.trailing)
            case .finished:
                Image(systemName: "checkmark.circle.fill")
            case .stale:
                Image(systemName: "clock.badge.exclamationmark")
            }
        }
        .foregroundStyle(LiveDim.color(.white, dimmed))
        .liveTypeCap()
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.locale, Locale(identifier: "en_US_POSIX"))
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveBar: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let now = Date()
        Group {
            switch mode {
            case .playing where state.end > state.start && state.end > now:
                ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            case .paused:
                ProgressView(value: state.fraction())
            default:
                EmptyView()
            }
        }
        .progressViewStyle(.linear)
        .tint(LiveDim.color(TebyanPalette.gold, dimmed))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)   // the time left is in the card's one spoken sentence
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveGlyph: View {
    let mode: TebyanListenState.Mode
    var plain = false
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        ZStack {
            if !plain { Circle().fill(Color.white.opacity(dimmed ? 0.08 : 0.14)) }
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(LiveDim.color(TebyanPalette.gold, dimmed))
        }
    }
    private var symbol: String {
        switch mode {
        case .playing: return "waveform"
        case .paused: return "pause.fill"
        case .finished: return "checkmark.circle.fill"
        case .stale: return "clock.badge.exclamationmark"
        }
    }
}

/// The public category and the app's name; the category is hidden while the phone is locked.
@available(iOS 16.2, *)
private struct TebyanLiveDetail: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var body: some View {
        Text(verbatim: state.detail(mode)).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1).privacySensitive()
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveCard: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    TebyanLiveGlyph(mode: mode).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: state.title()).font(.caption.weight(.semibold)).foregroundStyle(LiveDim.color(TebyanPalette.gold, dimmed))
                        Text(verbatim: state.line(mode)).font(.headline).foregroundStyle(.white)
                            .lineLimit(type.isAccessibilitySize ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    TebyanLiveClock(state: state, mode: mode).font(.title3.weight(.bold)).frame(minWidth: 52, alignment: .trailing)
                }
                TebyanLiveBar(state: state, mode: mode).frame(height: 6)
                if !type.isAccessibilitySize { TebyanLiveDetail(state: state, mode: mode) }
            }
            .liveSpoken(state.spoken(mode))
            TebyanLiveButtons(state: state, mode: mode)
        }
        .padding(16)
        .liveTypeCap()
        .liveDirection(english: state.english)
        .background(dimmed ? AnyShapeStyle(Color.black) : AnyShapeStyle(TebyanPalette.field))
        .activityBackgroundTint(LiveDim.background(TebyanPalette.night, dimmed))
        .activitySystemActionForegroundColor(TebyanPalette.gold)
    }
}

/// Apple Watch Smart Stack and CarPlay: the time left (or that it is over) and nothing else.
@available(iOS 16.2, *)
private struct TebyanLiveSmall: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TebyanLiveGlyph(mode: mode, plain: true)
                Spacer(minLength: 4)
                TebyanLiveClock(state: state, mode: mode).font(.headline.weight(.bold))
            }
            Text(verbatim: state.line(mode)).font(.footnote.weight(.semibold)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(10)
        .liveTypeCap()
        .liveDirection(english: state.english)
        .liveSpoken(state.spoken(mode))
        .activityBackgroundTint(LiveDim.background(TebyanPalette.night, dimmed))
        .activitySystemActionForegroundColor(TebyanPalette.gold)
    }
}

/// iOS 17+. While a clip is loaded: «إيقاف مؤقت / تشغيل», «+15» and «إخفاء». They steer a clip the person already started and
/// never start one. After the clip: «اسأل» (the Ask screen) and «إخفاء». An old card: «افتح» and «إخفاء».
@available(iOS 16.2, *)
private struct TebyanLiveButtons: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        if #available(iOS 17.0, *) {
            HStack(spacing: 8) {
                switch mode {
                case .playing, .paused:
                    Button(intent: ToggleTebyanLiveActivityIntent()) {
                        label(mode == .playing ? (state.english ? "Pause" : "إيقاف مؤقت") : (state.english ? "Play" : "تشغيل"),
                              mode == .playing ? "pause.fill" : "play.fill")
                            .foregroundStyle(dimmed ? Color.white : TebyanPalette.night)
                            .background(dimmed ? Color.white.opacity(0.16) : TebyanPalette.gold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button(intent: SkipTebyanLiveActivityIntent()) {
                        label(state.english ? "+15 s" : "+15 ث", "goforward.15").foregroundStyle(.white).background(Color.white.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: state.english ? "Forward 15 seconds" : "تقديم 15 ثانية"))
                case .finished:
                    Link(destination: TebyanLink.url(destination: "ask")) {
                        label(state.english ? "Ask" : "اسأل", "questionmark.bubble.fill")
                            .foregroundStyle(dimmed ? Color.white : TebyanPalette.night)
                            .background(dimmed ? Color.white.opacity(0.16) : TebyanPalette.gold, in: Capsule())
                    }
                case .stale:
                    Link(destination: TebyanLink.url(destination: "qawlfasl")) {
                        label(state.english ? "Open" : "افتح", "arrow.up.forward.app")
                            .foregroundStyle(dimmed ? Color.white : TebyanPalette.night)
                            .background(dimmed ? Color.white.opacity(0.16) : TebyanPalette.gold, in: Capsule())
                    }
                }
                Button(intent: HideTebyanLiveActivityIntent()) {
                    label(state.english ? "Hide" : "إخفاء", "eye.slash").foregroundStyle(.white).background(Color.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .font(.caption.weight(.semibold))
        }
    }

    /// At the largest text sizes the words give way to the icons (still spoken).
    @ViewBuilder private func label(_ title: String, _ symbol: String) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                Image(systemName: symbol).accessibilityLabel(Text(verbatim: title))
            } else {
                Label(title, systemImage: symbol).labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }
}
#endif
