import SwiftUI

struct TebyanWatchRootView: View {
    @ObservedObject private var receiver = WatchReceiver.shared
    @Environment(\.isLuminanceReduced) private var isDimmed
    private let arabic = WatchKitWords.isArabic()
    private var words: WatchKitWords { .plain(arabic: arabic, appName: TebyanWatchText.appName(arabic: arabic)) }
    private var count: Int { receiver.snapshot?.items.first(where: { $0.id == TebyanWatchText.itemID })?.count ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: 11) {
                brand
                hero
                if let snapshot = receiver.snapshot {
                    WatchKitUpdatedLine(readAt: snapshot.readAt, now: Date(), zone: TimeZone(identifier: snapshot.zone) ?? .current, words: words)
                        .frame(maxWidth: .infinity, alignment: arabic ? .trailing : .leading)
                }
                WatchOpenOnPhone(route: TebyanWatchText.route,
                                 activityType: WatchHandoff.activityType(bundleID: TebyanWatchText.phoneBundleID),
                                 words: words)
                    .font(.footnote.weight(.semibold))
                    .tint(TebyanWatchStyle.gold)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
        }
        .background(Color.black)
        .watchLanguage(arabic: arabic)
        .watchKitTheme(TebyanWatchStyle.theme)
        .onAppear {
            receiver.activate()
            receiver.ask()
        }
        .accessibilityElement(children: .contain)
    }

    private var brand: some View {
        HStack(spacing: 6) {
            Image(systemName: "book.closed.fill")
                .font(.caption2)
                .foregroundStyle(TebyanWatchStyle.gold)
                .accessibilityHidden(true)
            Text(TebyanWatchText.appName(arabic: arabic))
                .font(.caption.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.82))
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }

    private var hero: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.23), TebyanWatchStyle.ink], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(TebyanWatchStyle.gold.opacity(isDimmed ? 0.3 : 0.68), lineWidth: 1.2)
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TebyanWatchStyle.gold)
                    .offset(y: -31)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Text(receiver.snapshot == nil ? "—" : TebyanWatchText.compactCount(count))
                        .font(.system(size: 42, weight: .light, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text(TebyanWatchText.library(arabic: arabic))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
                .padding(.horizontal, 14)
            }
            .frame(width: 116, height: 116)
            .shadow(color: TebyanWatchStyle.accent.opacity(isDimmed ? 0 : 0.22), radius: 12, y: 4)

            Text(receiver.snapshot == nil ? TebyanWatchText.waiting(arabic: arabic) : TebyanWatchText.savedLabel(count, arabic: arabic))
                .font(.caption2.weight(.medium))
                .foregroundStyle(receiver.snapshot == nil ? .secondary : TebyanWatchStyle.gold)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(receiver.snapshot == nil ? TebyanWatchText.waiting(arabic: arabic) : TebyanWatchText.savedLabel(count, arabic: arabic))
    }
}
