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

struct TebyanEntry: TimelineEntry {
    let date: Date
    let item: TebyanDaily?
    let english: Bool
}

struct TebyanProvider: TimelineProvider {
    func placeholder(in context: Context) -> TebyanEntry { TebyanEntry(date: Date(), item: Self.sample, english: false) }
    func getSnapshot(in context: Context, completion: @escaping (TebyanEntry) -> Void) {
        let b = TebyanShared.readBriefing()
        completion(TebyanEntry(date: Date(), item: b?.item(on: Date()) ?? (context.isPreview ? Self.sample : nil), english: b?.english ?? false))
    }
    /// One entry per coming midnight: the question changes by itself even if the app is not opened.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TebyanEntry>) -> Void) {
        let b = TebyanShared.readBriefing()
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let entries = (0..<7).compactMap { d -> TebyanEntry? in
            guard let day = cal.date(byAdding: .day, value: d, to: start) else { return nil }
            return TebyanEntry(date: d == 0 ? now : day, item: b?.item(on: day), english: b?.english ?? false)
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

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(en ? "Question of the day" : "سؤال اليوم", systemImage: "questionmark.bubble").font(.caption.weight(.semibold)).foregroundStyle(TebyanPalette.gold)
            Spacer(minLength: 0)
            if let i = entry.item {
                Text(i.question).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(5)
            } else { Text(openText).font(.headline).foregroundStyle(.white) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(en ? "Question of the day" : "سؤال اليوم", systemImage: "questionmark.bubble").font(.caption.weight(.semibold)).foregroundStyle(TebyanPalette.gold)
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
/// on that ground. The card is always on its own dark ground, so it is the same in light and dark. Digits are Latin.
private enum LiveInk {
    static let secondary = Color.white.opacity(0.80)
    static let track = Color.white.opacity(0.22)
}

private extension View {
    /// The system's clock follows the device's numerals; the site uses Latin digits everywhere, so the card does too.
    func latinDigits() -> some View { environment(\.locale, Locale(identifier: "en_US_POSIX")) }
}

private enum TebyanLiveText {
    static func title(_ s: TebyanListenState) -> String { s.english ? "Qawl Fasl" : "قول فصل" }
    static func line(_ s: TebyanListenState) -> String { s.english ? "The answer is being read" : "يُقرأ الجواب" }
    static func detail(_ s: TebyanListenState) -> String {
        [s.category, s.english ? "Tebyan" : "تبيان"].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

@available(iOS 16.2, *)
struct TebyanListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TebyanLiveAttributes.self) { context in
            TebyanLiveCard(state: context.state)
                .padding(16)
                .background(TebyanPalette.field)
                .activityBackgroundTint(TebyanPalette.night)
                .activitySystemActionForegroundColor(TebyanPalette.gold)
                .widgetURL(TebyanLink.url(destination: "qawlfasl"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { TebyanLiveGlyph().frame(width: 34, height: 34) }
                DynamicIslandExpandedRegion(.trailing) {
                    TebyanLiveClock(state: s).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(TebyanLiveText.line(s)).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        TebyanLiveBar(state: s).frame(height: 6)
                        Text(TebyanLiveText.detail(s)).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: "waveform").foregroundStyle(TebyanPalette.gold)
            } compactTrailing: {
                TebyanLiveClock(state: s).font(.caption.weight(.semibold).monospacedDigit()).frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(TebyanPalette.gold)
            }
            .keylineTint(TebyanPalette.gold)
            .widgetURL(TebyanLink.url(destination: "qawlfasl"))
        }
    }
}

/// Counts down by itself to the end of the clip; shows nothing odd if the moment has just passed.
@available(iOS 16.2, *)
private struct TebyanLiveClock: View {
    let state: TebyanListenState
    var body: some View {
        let now = Date()   // one reading of the clock: a range whose start has passed its end would trap
        if state.end > now {
            Text(timerInterval: now...state.end, pauseTime: nil, countsDown: true, showsHours: state.duration >= 3600)
                .monospacedDigit().multilineTextAlignment(.trailing).latinDigits()
        } else {
            Text("0:00").monospacedDigit()
        }
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveBar: View {
    let state: TebyanListenState
    var body: some View {
        let now = Date()
        return Group {
            if state.end > state.start, state.end > now {
                ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: 1)
            }
        }
        .progressViewStyle(.linear)
        .tint(TebyanPalette.gold)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveGlyph: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.14))
            Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundStyle(TebyanPalette.gold)
        }
    }
}

@available(iOS 16.2, *)
private struct TebyanLiveCard: View {
    let state: TebyanListenState
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                TebyanLiveGlyph().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(TebyanLiveText.title(state)).font(.caption.weight(.semibold)).foregroundStyle(TebyanPalette.gold)
                    Text(TebyanLiveText.line(state)).font(.headline).foregroundStyle(.white)
                        .lineLimit(type.isAccessibilitySize ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TebyanLiveClock(state: state).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                    .frame(minWidth: 52, alignment: .trailing)
            }
            TebyanLiveBar(state: state).frame(height: 6)
            Text(TebyanLiveText.detail(state)).font(.caption).foregroundStyle(LiveInk.secondary).lineLimit(1)
        }
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }
}
#endif
