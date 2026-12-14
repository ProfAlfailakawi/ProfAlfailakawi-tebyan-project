import Foundation

/// Sends a sanitized saved-item count to the paired Watch. The Watch has no account, session, or network access.
@MainActor
final class TebyanWatchLink {
    static let shared = TebyanWatchLink()

    private var savedCount = 0
    private var readAt: Date?

    private init() {}

    func activate() {
        WatchKitPhoneLink.shared.source = { [weak self] now in self?.snapshot(at: now) }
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
        WatchKitPhoneLink.shared.schedulePush()
    }

    private func snapshot(at now: Date) -> WatchSnapshot? {
        guard let readAt else { return nil }
        return TebyanWristReading.snapshot(savedCount: savedCount, readAt: readAt, sentAt: now, zone: .current)
    }
}
