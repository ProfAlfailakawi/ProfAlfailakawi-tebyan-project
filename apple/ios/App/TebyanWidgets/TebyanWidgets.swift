import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

@main
struct TebyanWidgetsBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 17.0, *) { TebyanQuickAccessWidget() }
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

// MARK: - Live Activity: an answer being prepared, read aloud and ready

#if canImport(ActivityKit) && os(iOS)
/// The pictures are SwiftUI shared with the gallery (Shared/TebyanCardViews.swift); this file only puts them in the regions and makes
/// the buttons. The card is always on its own dark ground, so it is the same in light and dark. Digits are Latin in both languages and
/// the direction follows the words (LiveActivityKit's `liveDirection`), on the Island's regions too.
/// What it shows: the state in words, the time (counted by the system), the question's public category (privacy-sensitive; none for a
/// high-risk question and none while an answer is being made). Never the question or the answer, never anything of the person.

private extension View {
    /// Phase 10: passes the system's tinted or clear rendering mode to the card's pictures (`LiveRenderStyle`). Best effort: on a Live
    /// Activity it stays full colour unless the system sets the mode (not confirmed by Apple's documentation; unverified on a device).
    func tebyanStyled() -> some View { LiveRenderStyleReader { self } }
}

/// Where a tap on the card goes: the Ask screen for everything about an answer being made or finished, the Qawl Fasl list otherwise.
private func tebyanHome(_ state: TebyanListenState, _ mode: TebyanListenState.Mode) -> URL {
    switch state.phase {
    case .preparingAnswer, .answerReady, .finished: return TebyanLink.url(destination: "ask")
    default: return TebyanLink.url(destination: "qawlfasl")
    }
}

@available(iOS 16.2, *)
struct TebyanListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TebyanLiveAttributes.self) { context in
            let mode = context.state.mode(isStale: context.isStale)
            LiveFamily {
                TebyanLiveSmallView(state: context.state, mode: mode)
            } full: {
                TebyanLiveCardView(state: context.state, mode: mode)
            }
            .tebyanStyled()
            .widgetURL(tebyanHome(context.state, mode))
        } dynamicIsland: { context in
            let s = context.state
            let mode = s.mode(isStale: context.isStale)
            let home = tebyanHome(s, mode)
            // Ramadan's touch (nil the rest of the year): the expanded island only; the compact and minimal islands stay icon and one value.
            let season = TebyanSeason.visual(now: Date())
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: home) { TebyanCardGlyph(mode: mode, season: season).frame(width: 34, height: 34) }
                        .tebyanStyled()
                        .accessibilityLabel(Text(verbatim: s.english ? "Open Tebyan" : "افتح تبيان"))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: home) {
                        TebyanCardClock(state: s, mode: mode).font(.title3.weight(.bold)).frame(maxWidth: 84, alignment: .trailing)
                    }
                    .tebyanStyled()
                    .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: home) {
                        Text(verbatim: s.line(mode)).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .tebyanStyled()
                    .liveSpoken(s.spoken(mode))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        TebyanCardBar(state: s, mode: mode).frame(height: 6)
                        HStack(spacing: 8) {
                            TebyanCardDetail(state: s, mode: mode)
                            if let chip = s.chip() { TebyanCardChip(text: chip) }
                            if let season { TebyanSeasonMark(season: season) }
                        }
                        TebyanLiveButtons(state: s, mode: mode)
                    }
                    .tebyanStyled()
                    .liveTypeCap()
                    .liveDirection(english: s.english)
                }
            } compactLeading: {
                TebyanCardCompactLeading(mode: mode).tebyanStyled().accessibilityLabel(Text(verbatim: s.spoken(mode)))
            } compactTrailing: {
                TebyanCardCompactTrailing(state: s, mode: mode)
                    .tebyanStyled()
                    .liveDirection(english: s.english)
            } minimal: {
                TebyanCardMinimal(mode: mode).tebyanStyled().accessibilityLabel(Text(verbatim: s.spoken(mode)))
            }
            .keylineTint(TebyanPalette.gold)
            .widgetURL(home)
        }
        .liveSmallFamily()
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveCardView: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        TebyanCardBody(state: state, mode: mode, dimmed: dimmed, spoken: state.spoken(mode), season: TebyanSeason.visual(now: Date())) { action in
            TebyanLiveControl(action: action, state: state, mode: mode)
        }
        .liveTypeCap()
        .liveDirection(english: state.english)
        .background(dimmed ? AnyShapeStyle(Color.black) : AnyShapeStyle(TebyanPalette.field))
        .activityBackgroundTint(LiveDim.background(TebyanPalette.night, dimmed))
        .activitySystemActionForegroundColor(TebyanPalette.gold)
    }
}

/// Apple Watch Smart Stack and CarPlay: the time (when there is one) and the line.
@available(iOS 16.2, *)
private struct TebyanLiveSmallView: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        TebyanCardSmall(state: state, mode: mode)
            .liveTypeCap()
            .liveDirection(english: state.english)
            .liveSpoken(state.spoken(mode))
            .activityBackgroundTint(LiveDim.background(TebyanPalette.night, dimmed))
            .activitySystemActionForegroundColor(TebyanPalette.gold)
    }
}

/// iOS 17+. While a clip is loaded: «إيقاف مؤقت / تشغيل», «+15» and «إخفاء». They steer a clip the person already started and
/// never start one. While something is being made, after the clip, once the answer is ready, or when the card is old: «افتح» or
/// «اسأل», and «إخفاء».
@available(iOS 16.2, *)
private struct TebyanLiveButtons: View {
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(TebyanCardAction.actions(for: mode).enumerated()), id: \.offset) { _, action in
                TebyanLiveControl(action: action, state: state, mode: mode)
            }
        }
    }
}

/// One button: the person's own tap. The label is the shared picture; the behaviour is an intent (the app runs it) or a link.
@available(iOS 16.2, *)
private struct TebyanLiveControl: View {
    let action: TebyanCardAction
    let state: TebyanListenState
    let mode: TebyanListenState.Mode
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        if #available(iOS 17.0, *) {
            let label = TebyanActionLabel(action: action, mode: mode, english: state.english, dimmed: dimmed)
            switch action {
            case .toggle:
                Button(intent: ToggleTebyanLiveActivityIntent()) { label }.buttonStyle(.plain)
            case .skip:
                Button(intent: SkipTebyanLiveActivityIntent()) { label }.buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: state.english ? "Forward 15 seconds" : "تقديم 15 ثانية"))
            case .hide:
                Button(intent: HideTebyanLiveActivityIntent()) { label }.buttonStyle(.plain)
            case .ask, .open:
                Link(destination: tebyanHome(state, mode)) { label }
            }
        }
    }
}
#endif


// Home Screen shortcuts to existing, authenticated app destinations.
@available(iOS 17.0, *)
struct TebyanQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TebyanQuickAccess", provider: TebyanQuickAccessProvider()) { _ in
            TebyanQuickAccessPanel(title: "تبيان", tint: Color(red: 0.2000, green: 0.2980, blue: 0.2667),
                first: ("قول فصل", "book", TebyanLink.url(destination: "qawlfasl")),
                second: ("اسأل تبيان", "text.bubble", TebyanLink.url(destination: "ask")))
        }
        .configurationDisplayName("تبيان · وصول سريع")
        .description("اختصارات للوجهات الموجودة في التطبيق.")
        .supportedFamilies([.systemMedium])
    }
}

@available(iOS 17.0, *)
private struct TebyanQuickAccessProvider: TimelineProvider {
    func placeholder(in context: Context) -> DateEntry { DateEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (DateEntry) -> Void) { completion(DateEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DateEntry>) -> Void) {
        completion(Timeline(entries: [DateEntry(date: .now)], policy: .never))
    }
    struct DateEntry: TimelineEntry { let date: Date }
}

@available(iOS 17.0, *)
private struct TebyanQuickAccessPanel: View {
    let title: String
    let tint: Color
    let first: (String, String, URL)
    let second: (String, String, URL)
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Image(systemName: "square.grid.2x2").font(.caption.weight(.semibold))
            }
            HStack(spacing: 10) {
                shortcut(first)
                shortcut(second)
            }
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [tint, tint.opacity(0.78), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
    private func shortcut(_ item: (String, String, URL)) -> some View {
        Link(destination: item.2) {
            HStack(spacing: 8) {
                Image(systemName: item.1).font(.title3.weight(.semibold))
                Text(item.0).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 15))
        }
    }
}
