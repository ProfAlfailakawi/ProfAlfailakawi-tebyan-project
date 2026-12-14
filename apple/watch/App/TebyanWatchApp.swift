import SwiftUI

@main
struct TebyanWatchApp: App {
    init() {
        WatchKitConfig.relevanceKinds = [TebyanWatchText.stackKind]
        // Its one tap is «تم» after a long wait, fired by the view; a new count alone never taps.
        WatchKitConfig.tapOnArrival = false
        WatchReceiver.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            TebyanWatchRootView()
        }
        .backgroundTask(.watchConnectivity) {
            await WatchReceiver.shared.drain()
        }
    }
}
