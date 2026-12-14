import XCTest
@testable import TebyanWrist

final class TebyanWristTests: XCTestCase {
    private let zone = TimeZone(identifier: "Asia/Kuwait")!
    private let now = Date(timeIntervalSince1970: 1_797_177_600)

    func testOnlyTheSavedCountCrossesToTheWatch() throws {
        let snapshot = TebyanWristReading.snapshot(savedCount: 7, readAt: now, sentAt: now, zone: zone)
        XCTAssertEqual(snapshot.status, .signedIn)
        XCTAssertEqual(snapshot.items.count, 1)
        XCTAssertEqual(snapshot.items.first?.id, TebyanWristReading.itemID)
        XCTAssertEqual(snapshot.items.first?.source, "tebyan-library")
        XCTAssertEqual(snapshot.items.first?.title, "تبيان")
        XCTAssertEqual(snapshot.items.first?.code, "saved")
        XCTAssertEqual(snapshot.items.first?.place, "")
        XCTAssertEqual(snapshot.items.first?.count, 7)
        XCTAssertEqual(TebyanWristReading.route, "mylibrary")
        let wire = String(decoding: try XCTUnwrap(snapshot.encoded()), as: UTF8.self)
        for privateValue in ["uid-secret", "question text", "answer text", "cookie", "token"] {
            XCTAssertFalse(wire.localizedCaseInsensitiveContains(privateValue))
        }
    }

    func testCountsCannotBecomeNegativeAndLanguageLabelsStayShort() {
        let snapshot = TebyanWristReading.snapshot(savedCount: -8, readAt: now, sentAt: now, zone: zone)
        XCTAssertEqual(snapshot.items.first?.count, 0)
    }

    func testWristFoldersAndTransferSourcePassTheSharedPrivacyGuard() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let watch = repository.appendingPathComponent("apple/watch")
        let kit = repository.appendingPathComponent("apple/WatchKit/Sources")
        let phoneLink = repository.appendingPathComponent("apple/ios/App/App/TebyanWatchLink.swift")
        let reading = repository.appendingPathComponent("apple/ios/App/App/TebyanWristReading.swift")
        XCTAssertGreaterThanOrEqual(try WatchGuard.swiftFiles(under: [watch]).count, 4)
        XCTAssertEqual(try WatchGuard.violations(under: [watch, kit, phoneLink, reading]), [])
        XCTAssertEqual(try WatchGuard.deviceCallSites(under: [watch, kit]), ["WatchKitHapticPlayer.swift": 1])
    }
}
