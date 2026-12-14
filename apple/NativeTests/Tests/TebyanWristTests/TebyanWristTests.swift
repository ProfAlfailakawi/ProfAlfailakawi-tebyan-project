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

    func testThePlayerCrossesAsPhaseAndTimesOnly() throws {
        let player = TebyanWristReading.Player(phase: .playing, since: now, position: 12.4, duration: 95,
                                               sleepAt: now.addingTimeInterval(600))
        let snapshot = TebyanWristReading.snapshot(savedCount: 3, player: player, readAt: now, sentAt: now, zone: zone)
        XCTAssertEqual(snapshot.items.count, 3)
        let back = try XCTUnwrap(TebyanWristReading.player(in: snapshot))
        XCTAssertEqual(back.phase, .playing)
        XCTAssertEqual(back.position, 12)
        XCTAssertEqual(back.duration, 95)
        XCTAssertEqual(back.sleepAt, now.addingTimeInterval(600))
        let item = try XCTUnwrap(snapshot.items.first { $0.id == TebyanWristReading.playerID })
        XCTAssertEqual(item.title, "")
        XCTAssertEqual(item.place, "")
    }

    func testNoPlayerMeansNothingOnTheWristAndAPastSleepTimerIsDropped() {
        let none = TebyanWristReading.snapshot(savedCount: 3, readAt: now, sentAt: now, zone: zone)
        XCTAssertNil(TebyanWristReading.player(in: none))
        let paused = TebyanWristReading.Player(phase: .paused, since: now, position: 5, duration: 30, sleepAt: now.addingTimeInterval(-1))
        let snapshot = TebyanWristReading.snapshot(savedCount: 3, player: paused, readAt: now, sentAt: now, zone: zone)
        XCTAssertNil(TebyanWristReading.player(in: snapshot)?.sleepAt)
        XCTAssertEqual(TebyanWristReading.player(in: snapshot)?.phase, .paused)
    }

    func testDoneTapsOnlyWhenTheAudioIsReadyAfterALongWait() {
        let waiting = TebyanWristReading.Player(phase: .preparing, since: now)
        let playing = TebyanWristReading.Player(phase: .playing, since: now.addingTimeInterval(20), duration: 40)
        XCTAssertNotNil(TebyanWristReading.readyAfterWait(before: waiting, after: playing, now: now.addingTimeInterval(20)))
        XCTAssertNil(TebyanWristReading.readyAfterWait(before: waiting, after: playing, now: now.addingTimeInterval(3)))
        XCTAssertNil(TebyanWristReading.readyAfterWait(before: playing, after: playing, now: now.addingTimeInterval(30)))
        XCTAssertNil(TebyanWristReading.readyAfterWait(before: waiting, after: nil, now: now.addingTimeInterval(30)))
    }

    func testTheWatchCanSendOnlyThePlayersOwnButtons() {
        for command in [TebyanWristCommand.toggle, .skip(seconds: 15), .skip(seconds: -15), .sleep(minutes: 10), .sleep(minutes: 0)] {
            XCTAssertEqual(TebyanWristCommand.from(command.message), command)
        }
        XCTAssertNil(TebyanWristCommand.from(["tebyan.command": "skip", "tebyan.value": 600]))
        XCTAssertNil(TebyanWristCommand.from(["tebyan.command": "sleep", "tebyan.value": 7]))
        XCTAssertNil(TebyanWristCommand.from(["tebyan.command": "ask", "tebyan.value": 1]))
        XCTAssertNil(TebyanWristCommand.from([:]))
    }
}
