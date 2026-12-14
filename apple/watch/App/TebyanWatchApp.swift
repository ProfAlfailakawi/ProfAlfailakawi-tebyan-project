import SwiftUI

@main
struct TebyanWatchApp: App {
    init() {
        WatchKitConfig.relevanceKinds = [TebyanWatchText.stackKind]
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
