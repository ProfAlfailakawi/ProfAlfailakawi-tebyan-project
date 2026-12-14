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
                if let player = TebyanWristReading.player(in: receiver.snapshot) {
                    TebyanWatchPlayerCard(player: player, arabic: arabic)
                }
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
                WatchKitQuietHoursButton(arabic: arabic)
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
        .onChange(of: receiver.snapshot) { before, after in
            // One quiet «تم» when the answer's audio is ready after a long wait (the only tap this app makes).
            let zone = after.flatMap { TimeZone(identifier: $0.zone) } ?? .current
            if let id = TebyanWristReading.readyAfterWait(before: TebyanWristReading.player(in: before),
                                                           after: TebyanWristReading.player(in: after), now: Date()) {
                WatchKitHaptic.fire(.done, eventID: id, zone: zone)
            }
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

/// The player on the wrist. It plays nothing: each button asks the iPhone, which reads the answer aloud.
struct TebyanWatchPlayerCard: View {
    let player: TebyanWristReading.Player
    let arabic: Bool
    @ObservedObject private var receiver = WatchReceiver.shared
    @State private var choosingSleep = false

    private var canPress: Bool { receiver.reachable && (player.phase == .playing || player.phase == .paused) }

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(TebyanWatchStyle.gold)
                .frame(maxWidth: .infinity, alignment: arabic ? .trailing : .leading)
            if player.phase == .playing || player.phase == .paused {
                TimelineView(.periodic(from: player.since, by: 1)) { context in
                    let at = position(at: context.date)
                    VStack(spacing: 2) {
                        ProgressView(value: player.duration > 0 ? min(at / player.duration, 1) : 0)
                            .tint(TebyanWatchStyle.gold)
                        HStack {
                            Text(TebyanWatchText.clock(at))
                            Spacer()
                            Text(TebyanWatchText.clock(player.duration))
                        }
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                controls
                sleepRow
                if !receiver.reachable {
                    Text(TebyanWatchText.needsPhone(arabic: arabic))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if player.phase == .preparing {
                ProgressView().tint(TebyanWatchStyle.gold)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(TebyanWatchStyle.ink))
        .sheet(isPresented: $choosingSleep) { sleepChoices }
    }

    private var title: String {
        switch player.phase {
        case .preparing: return TebyanWatchText.preparing(arabic: arabic)
        case .finished: return TebyanWatchText.finished(arabic: arabic)
        case .playing, .paused: return TebyanWatchText.playerTitle(arabic: arabic)
        }
    }

    /// While it plays, the position moves on from the last report; paused, it stays.
    private func position(at now: Date) -> TimeInterval {
        guard player.phase == .playing else { return player.position }
        return min(player.position + max(now.timeIntervalSince(player.since), 0), player.duration)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            button("gobackward.15", TebyanWatchText.back(arabic: arabic)) { .skip(seconds: -15) }
            button(player.phase == .playing ? "pause.fill" : "play.fill",
                   player.phase == .playing ? TebyanWatchText.pause(arabic: arabic) : TebyanWatchText.play(arabic: arabic),
                   large: true) { .toggle }
            button("goforward.15", TebyanWatchText.forward(arabic: arabic)) { .skip(seconds: 15) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func button(_ symbol: String, _ label: String, large: Bool = false,
                        _ command: @escaping () -> TebyanWristCommand) -> some View {
        Button { receiver.send(command().message) } label: {
            Image(systemName: symbol)
                .font(.system(size: large ? 20 : 15, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: large ? 40 : 34)
        }
        .buttonStyle(.bordered)
        .tint(large ? TebyanWatchStyle.gold : .white)
        .disabled(!canPress)
        .accessibilityLabel(label)
    }

    private var sleepRow: some View {
        Button { choosingSleep = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz").accessibilityHidden(true)
                Text(TebyanWatchText.sleepTitle(arabic: arabic))
                Spacer(minLength: 4)
                if let at = player.sleepAt {
                    Text(at, style: .timer).monospacedDigit().foregroundStyle(TebyanWatchStyle.gold)
                } else {
                    Text(TebyanWatchText.sleepOff(arabic: arabic)).foregroundStyle(.secondary)
                }
            }
            .font(.caption2)
        }
        .buttonStyle(.plain)
        .disabled(!canPress)
    }

    private var sleepChoices: some View {
        List(TebyanWristCommand.sleepChoices, id: \.self) { minutes in
            Button(TebyanWatchText.sleepChoice(minutes, arabic: arabic)) {
                receiver.send(TebyanWristCommand.sleep(minutes: minutes).message)
                choosingSleep = false
            }
        }
        .navigationTitle(TebyanWatchText.sleepTitle(arabic: arabic))
    }
}
