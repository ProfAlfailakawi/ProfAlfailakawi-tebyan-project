import Foundation

/// Sends the wrist a sanitized saved-item count and, while an answer is read aloud here, the player's state. The watch has no
/// account, session or network access, and plays nothing itself: its buttons come back as commands and drive the clip that
/// is already loaded on this iPhone, through the same transport the Live Activity's buttons use.
@MainActor
final class TebyanWatchLink {
    static let shared = TebyanWatchLink()

    private var savedCount = 0
    private var readAt: Date?
    private var player: TebyanWristReading.Player?
    private var sleepTask: Task<Void, Never>?

    private init() {}

    func activate() {
        WatchKitPhoneLink.shared.source = { [weak self] now in self?.snapshot(at: now) }
        WatchKitPhoneLink.shared.onCommand = { [weak self] message in
            guard let command = TebyanWristCommand.from(message) else { return }
            self?.perform(command)
        }
        WatchKitPhoneLink.shared.activate()
    }

    func updateSavedCount(_ count: Int, at now: Date = Date()) {
        savedCount = max(count, 0)
        readAt = now
        WatchKitPhoneLink.shared.schedulePush()
    }

    /// A different identity must never inherit the previous person's library count on the Watch.
    func clearPersonalReading(at now: Date = Date()) {
        savedCount = 0
        readAt = now
        endPlayer(at: now)
        WatchKitPhoneLink.shared.schedulePush()
    }

    // MARK: The player, as the read-aloud button reports it

    /// The wait for an answer's audio began.
    func playerPreparing(at now: Date = Date()) {
        player = TebyanWristReading.Player(phase: .preparing, since: now, sleepAt: player?.sleepAt)
        touch(now)
    }

    func playerState(playing: Bool, position: TimeInterval, duration: TimeInterval, at now: Date = Date()) {
        player = TebyanWristReading.Player(phase: playing ? .playing : .paused, since: now, position: position, duration: duration,
                                           sleepAt: player?.sleepAt)
        touch(now)
    }

    func playerFinished(duration: TimeInterval, at now: Date = Date()) {
        player = TebyanWristReading.Player(phase: .finished, since: now, position: duration, duration: duration)
        cancelSleep()
        touch(now)
    }

    /// Nothing is loaded any more (stopped, failed, left the answer).
    func endPlayer(at now: Date = Date()) {
        guard player != nil else { return }
        player = nil
        cancelSleep()
        touch(now)
    }

    private func touch(_ now: Date) {
        if readAt == nil { readAt = now }
        WatchKitPhoneLink.shared.schedulePush()
    }

    // MARK: The watch's buttons

    private func perform(_ command: TebyanWristCommand) {
        guard let transport = TebyanLive.shared.transport else { return }   // no clip loaded: nothing to obey
        switch command {
        case .toggle: transport.liveTogglePause()
        case .skip(let seconds): transport.liveSkip(TimeInterval(seconds))
        case .sleep(let minutes):
            cancelSleep()
            guard minutes > 0, var p = player, p.phase == .playing || p.phase == .paused else { touch(Date()); return }
            let at = Date().addingTimeInterval(TimeInterval(minutes * 60))
            p.sleepAt = at
            player = p
            sleepTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                TebyanLive.shared.transport?.liveStop()
                self?.sleepTask = nil
            }
            touch(Date())
        }
    }

    private func cancelSleep() {
        sleepTask?.cancel()
        sleepTask = nil
        player?.sleepAt = nil
    }

    private func snapshot(at now: Date) -> WatchSnapshot? {
        guard let readAt else { return nil }
        return TebyanWristReading.snapshot(savedCount: savedCount, player: player, readAt: max(readAt, player?.since ?? readAt),
                                           sentAt: now, zone: .current)
    }
}
