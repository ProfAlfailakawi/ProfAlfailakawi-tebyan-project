import SwiftUI
import WidgetKit

@main
struct TebyanWatchWidgets: WidgetBundle {
    var body: some Widget {
        TebyanFaceWidget()
        TebyanStackWidget()
    }
}

struct TebyanWatchEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
}

struct TebyanWatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> TebyanWatchEntry {
        TebyanWatchEntry(date: Date(), snapshot: TebyanWristReading.snapshot(savedCount: 6, readAt: Date(), sentAt: Date(), zone: .current))
    }

    func getSnapshot(in context: Context, completion: @escaping (TebyanWatchEntry) -> Void) {
        let now = Date()
        let stored = WatchVault.read()
        let shown = context.isPreview && stored == nil
            ? TebyanWristReading.snapshot(savedCount: 6, readAt: now, sentAt: now, zone: .current)
            : stored
        completion(TebyanWatchEntry(date: now, snapshot: shown))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TebyanWatchEntry>) -> Void) {
        let now = Date()
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(30 * 60)
        completion(Timeline(entries: [TebyanWatchEntry(date: now, snapshot: WatchVault.read())], policy: .after(next)))
    }
}

private struct TebyanCountView: View {
    let entry: TebyanWatchEntry
    let family: WidgetFamily
    private let arabic = WatchKitWords.isArabic()
    private var count: Int? { entry.snapshot?.items.first(where: { $0.id == TebyanWatchText.itemID })?.count }
    private var number: String { count.map(TebyanWatchText.compactCount) ?? "—" }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 3)
                    VStack(spacing: 1) {
                        Image(systemName: "bookmark.fill").font(.system(size: 9, weight: .medium)).foregroundStyle(TebyanWatchStyle.gold)
                        Text(number).font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit()).minimumScaleFactor(0.6)
                    }
                    .foregroundStyle(.white)
                }
            case .accessoryInline:
                Label(count.map { TebyanWatchText.savedLabel($0, arabic: arabic) } ?? TebyanWatchText.waiting(arabic: arabic), systemImage: "bookmark.fill")
            default:
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(TebyanWatchStyle.accent.opacity(0.30))
                        Image(systemName: "bookmark.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(TebyanWatchStyle.gold)
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(number).font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                        Text(count.map { TebyanWatchText.savedLabel($0, arabic: arabic) } ?? TebyanWatchText.waiting(arabic: arabic))
                            .font(.caption2).foregroundStyle(.white.opacity(0.76)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption2.weight(.semibold)).foregroundStyle(TebyanWatchStyle.gold.opacity(0.85))
                }
            }
        }
        .watchLanguage(arabic: arabic)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.055, green: 0.067, blue: 0.118), Color(red: 0.10, green: 0.13, blue: 0.23)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { TebyanWatchText.savedLabel($0, arabic: arabic) } ?? TebyanWatchText.waiting(arabic: arabic))
    }
}

struct TebyanFaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TebyanWatchText.faceKind, provider: TebyanWatchProvider()) { entry in
            TebyanCountView(entry: entry, family: .accessoryCircular)
        }
        .configurationDisplayName(TebyanWatchText.widgetName(arabic: WatchKitWords.isArabic()))
        .description(TebyanWatchText.faceDescription(arabic: WatchKitWords.isArabic()))
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TebyanStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TebyanWatchText.stackKind, provider: TebyanWatchProvider()) { entry in
            TebyanCountView(entry: entry, family: .accessoryRectangular)
        }
        .configurationDisplayName(TebyanWatchText.widgetName(arabic: WatchKitWords.isArabic()))
        .description(TebyanWatchText.stackDescription(arabic: WatchKitWords.isArabic()))
        .supportedFamilies([.accessoryRectangular])
    }
}
