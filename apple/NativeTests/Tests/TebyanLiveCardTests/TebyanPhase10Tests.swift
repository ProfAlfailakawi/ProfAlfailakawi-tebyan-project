import SwiftUI
import XCTest
@testable import TebyanLiveCard

/// Phase 10 for Tebyan (charter 4.4 to 4.6): this app has NO happy ending that celebrates (it is an audio and answer app: a finished clip
/// and a ready answer are one still check), so nothing celebrates. Its only seasonal touch is Ramadan, a tint and one small moon,
/// computed on the device. The tinted/clear look is best effort. These tests scan the WHOLE shipped directories, not one file.
final class TebyanPhase10Tests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = utc
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    // MARK: Seasons: Ramadan only, off the rest of the year, off with the kill flag

    func testRamadanShowsTheMoonAndNothingElseDoes() {
        XCTAssertEqual(TebyanSeason.visual(now: date(2027, 2, 10), enabled: true, timeZone: utc)?.symbol, "moon.stars.fill")
        XCTAssertEqual(TebyanSeason.visual(now: date(2026, 3, 1), enabled: true, timeZone: utc)?.symbol, "moon.stars.fill")   // 1447 AH
        XCTAssertNil(TebyanSeason.visual(now: date(2027, 1, 20), enabled: true, timeZone: utc))
        XCTAssertNil(TebyanSeason.visual(now: date(2027, 3, 20), enabled: true, timeZone: utc))   // after 1448 ended (8 Feb + 29 days)
        XCTAssertNil(TebyanSeason.visual(now: date(2050, 3, 1), enabled: true, timeZone: utc), "outside the table: never a guess")
    }

    func testTheKillFlagRemovesTheTouchAndNoExamOrCompetitionSeasonIsInjected() {
        XCTAssertNil(TebyanSeason.visual(now: date(2027, 2, 10), enabled: false, timeZone: utc))
        XCTAssertTrue(TebyanSeason.enabled, "shipped on; the one-line revert is this flag")
        // Only Ramadan: whatever the date, no other season symbol can come out.
        var day = date(2026, 1, 1)
        for _ in 0..<800 {
            if let v = TebyanSeason.visual(now: day, enabled: true, timeZone: utc) { XCTAssertEqual(v.symbol, "moon.stars.fill") }
            day = day.addingTimeInterval(86_400)
        }
    }

    func testTheSeasonTintReadsOnTheCardsDarkGround() {
        let night = LiveSeasonVisual.RGB(r: 15 / 255, g: 22 / 255, b: 48 / 255)
        let v = LiveSeasonVisual.of(.ramadan)!
        XCTAssertGreaterThanOrEqual(LiveSeasonVisual.contrast(v.dark, night), 3.0)
    }

    // MARK: The tinted look: nothing leans on a saturated colour

    func testTheTintedStyleDropsTheGoldForWhite() {
        XCTAssertEqual(TebyanCardStyle.tint(dimmed: false, style: .accented), .white)
        XCTAssertEqual(TebyanCardStyle.tint(dimmed: false, style: .vibrant), .white)
        XCTAssertEqual(TebyanCardStyle.tint(dimmed: false), TebyanPalette.gold)
        XCTAssertEqual(TebyanCardStyle.tint(dimmed: true, style: .accented), Color.white.opacity(0.65))
    }

    // MARK: No celebration, no sound, no speech, no per-person toggle in the extension: scanned over the whole shipped directories

    private var appRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func swiftFiles(under relative: String) -> [(String, String)] {
        let root = appRoot.appendingPathComponent(relative)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.compactMap { u in
            (try? String(contentsOf: u, encoding: .utf8)).map { (u.lastPathComponent, $0) }
        }
    }

    func testNothingInTheShippedAppOrWidgetCelebrates() {
        let files = swiftFiles(under: "ios/App/App") + swiftFiles(under: "ios/App/Shared") + swiftFiles(under: "ios/App/TebyanWidgets") + swiftFiles(under: "ios/App/TebyanShare")
        XCTAssertGreaterThan(files.count, 30, "the scan found the shipped directories")
        for (name, text) in files {
            for word in ["liveCelebration", "LiveCelebrationRequest", "LiveCelebrationGate", "symbolEffect", "confetti", "phaseAnimator", "keyframeAnimator"] {
                XCTAssertFalse(text.contains(word), "\(name) must not use \(word): Tebyan has no celebrating ending")
            }
        }
    }

    func testTheSeasonHasNoUserDefaultsSwitchInTheExtensionAndNothingSpeaks() {
        for (name, text) in swiftFiles(under: "ios/App/TebyanWidgets") + swiftFiles(under: "ios/App/Shared") {
            XCTAssertFalse(text.contains("seasonsEnabled"), "\(name): no per-person season toggle (no App Groups, so the extension cannot read one)")
            for word in ["AVSpeechSynthesizer", "AudioServicesPlaySystemSound", "AVAudioPlayer"] {
                XCTAssertFalse(text.contains(word), "\(name) must make no sound of its own")
            }
        }
    }

    func testTheKitFilesAreInEveryTargetThatCompilesTheKitViews() throws {
        let project = try String(contentsOf: appRoot.appendingPathComponent("ios/App/App.xcodeproj/project.pbxproj"), encoding: .utf8)
        func phase(_ id: String) -> String {
            guard let r = project.range(of: id + " /* Sources */ = {") else { return "" }
            let tail = project[r.upperBound...]
            return String(tail[..<(tail.range(of: "runOnlyForDeploymentPostprocessing")?.lowerBound ?? tail.endIndex)])
        }
        let needed = ["LiveKitViews", "LiveKitSeasons", "LiveKitCelebration", "LiveKitCelebrationViews", "LiveKitPatterns", "LiveKitPatternViews", "LiveKitCalm", "LiveKitCalmState"]
        for (target, id) in [("App", "504EC3001FED79650016851F"), ("TebyanWidgets", "83E81EB57D753719BD20CC83")] {
            let body = phase(id)
            XCTAssertFalse(body.isEmpty, target)
            for n in needed { XCTAssertTrue(body.contains("/* \(n).swift in Sources */"), "\(target) must compile \(n).swift") }
        }
    }

    func testTheMacAppDoesNotCompileTheKit() throws {
        let mac = try String(contentsOf: appRoot.appendingPathComponent("macos/TebyanMac.xcodeproj/project.pbxproj"), encoding: .utf8)
        XCTAssertFalse(mac.contains("LiveKit"))
        XCTAssertFalse(mac.contains("TebyanCardViews"))
    }
}
