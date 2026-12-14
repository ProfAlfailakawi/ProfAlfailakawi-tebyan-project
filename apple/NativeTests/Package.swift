// swift-tools-version:5.9
// Unit tests for the native screens' logic (cookies/session, JSON decoding, cache, text matching, categories, trust, services, markdown).
// The sources are symlinks to the app's own files, so the tests run the code that ships.
// Run: cd apple/NativeTests && swift test
import PackageDescription

let package = Package(
    name: "NativeCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "NativeKit", path: "Sources/NativeKit"),
        .target(name: "TebyanLogic", path: "Sources/TebyanLogic"),
        // The Watch's count-only snapshot builder is tested from the same sources that ship.
        .target(name: "TebyanWrist", path: "Sources/TebyanWrist"),
        .testTarget(name: "TebyanWristTests", dependencies: ["TebyanWrist"], path: "Tests/TebyanWristTests"),
        // The Mac app's navigation rule (apple/macos/MacNavigationPolicy.swift), Foundation only.
        .target(name: "TebyanMac", path: "Sources/TebyanMac"),
        // The Lock Screen card (waiting, reading, ready): the kit's files, the state, the card's pictures and its calm rules as ONE module
        // (the kit's types are internal), so the tests and the gallery run the code that ships.
        .target(name: "TebyanLiveCard", path: "Sources/TebyanLiveCard"),
        .testTarget(name: "TebyanLiveCardTests", dependencies: ["TebyanLiveCard"], path: "Tests/TebyanLiveCardTests"),
        .testTarget(name: "NativeCoreTests", dependencies: ["NativeKit", "TebyanLogic", "TebyanMac"], path: "Tests/NativeCoreTests", exclude: ["tebyan-live-contract.json"]),
    ]
)
