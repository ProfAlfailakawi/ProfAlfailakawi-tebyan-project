import SwiftUI
import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import TebyanLiveCard

// The screenshot gallery of Tebyan's card (charter 4.7): every state on every surface, light and dark, Arabic and English, plus the
// accessibility sizes. It writes PNGs and an index.html only when LIVE_GALLERY_DIR names a scratch folder (never committed):
//   LIVE_GALLERY_DIR=<scratch> ~/.appstoreconnect/rel/heavy.sh swift test --filter TebyanGalleryTests
// Without it only the smoke test runs: every state renders on every surface in both languages and the picture is not blank.

private let galleryNow = Date(timeIntervalSince1970: 1_800_000_000)

enum TebyanGallery {
    /// `season` is Ramadan's touch, `style` the tinted/clear look (best effort: the system may never ask a Live Activity for it).
    struct Entry { var name: String; var stale = false; var season: LiveSeasonVisual? = nil; var style: LiveRenderStyle = .fullColor; var make: (Bool) -> TebyanListenState }

    private static func state(_ phase: TebyanListenState.Phase, category: String = "السلوك", elapsed: Double = 0, duration: Double = 90,
                              chip: Bool = false, position: Double = 0) -> (Bool) -> TebyanListenState {
        { en in
            var s: TebyanListenState
            switch phase {
            case .preparingAudio, .preparingAnswer:
                s = .preparing(phase, category: category, english: en, since: galleryNow.addingTimeInterval(-elapsed))
            case .answerReady:
                s = .ready(english: en, at: galleryNow)
            default:
                s = TebyanListenState.make(category: category, highRisk: false, english: en, start: galleryNow.addingTimeInterval(-position),
                                           duration: duration, phase: phase, position: position)
            }
            if chip { s.more = 1 }
            return s
        }
    }

    static var entries: [Entry] {
        [
            Entry(name: "listen-playing", make: state(.playing, position: 20)),
            Entry(name: "listen-playing-chip", make: state(.playing, chip: true, position: 20)),
            Entry(name: "listen-paused", make: state(.paused, position: 45)),
            Entry(name: "listen-finished", make: state(.finished, position: 90)),
            Entry(name: "listen-stale", stale: true, make: state(.paused, position: 45)),
            Entry(name: "listen-no-category", make: state(.playing, category: "", position: 20)),
            Entry(name: "listen-long-category", make: state(.playing, category: String(repeating: "السلوك والتربية ", count: 4), position: 20)),
            Entry(name: "listen-over-an-hour", make: state(.playing, duration: 4000, position: 20)),
            Entry(name: "audio-preparing", make: state(.preparingAudio, elapsed: 12)),
            Entry(name: "audio-preparing-chip", make: state(.preparingAudio, elapsed: 12, chip: true)),
            Entry(name: "audio-preparing-stale", stale: true, make: state(.preparingAudio, elapsed: 12)),
            Entry(name: "answer-preparing", make: state(.preparingAnswer, elapsed: 9, duration: 30)),
            Entry(name: "answer-preparing-chip", make: state(.preparingAnswer, elapsed: 9, duration: 30, chip: true)),
            Entry(name: "answer-preparing-stale", stale: true, make: state(.preparingAnswer, elapsed: 9, duration: 30)),
            Entry(name: "answer-ready", make: state(.answerReady, duration: 30)),
            Entry(name: "answer-ready-stale", stale: true, make: state(.answerReady, duration: 30)),
            // Phase 10: Ramadan's touch (a tinted disc and one small moon; words, layout and the gold are unchanged) and the tinted look.
            Entry(name: "ramadan-listen-playing", season: LiveSeasonVisual.of(.ramadan), make: state(.playing, position: 20)),
            Entry(name: "ramadan-answer-ready", season: LiveSeasonVisual.of(.ramadan), make: state(.answerReady, duration: 30)),
            Entry(name: "tinted-listen-playing", style: .accented, make: state(.playing, chip: true, position: 20)),
            Entry(name: "tinted-answer-ready", style: .accented, make: state(.answerReady, duration: 30)),
            Entry(name: "ramadan-tinted-listen-paused", season: LiveSeasonVisual.of(.ramadan), style: .accented, make: state(.paused, position: 45)),
        ]
    }

    @MainActor static func card(_ s: TebyanListenState, surface: LiveSurface, stale: Bool, season: LiveSeasonVisual? = nil, style: LiveRenderStyle = .fullColor) -> AnyView {
        AnyView(face(s, surface: surface, stale: stale, season: season).liveRenderStyle(style))
    }

    @MainActor private static func face(_ s: TebyanListenState, surface: LiveSurface, stale: Bool, season: LiveSeasonVisual?) -> AnyView {
        let mode = s.mode(isStale: stale, now: galleryNow)
        let control: (TebyanCardAction) -> TebyanActionLabel = { TebyanActionLabel(action: $0, mode: mode, english: s.english, dimmed: surface == .alwaysOn) }
        switch surface {
        case .lockScreen, .expanded, .alwaysOn, .stand:
            return AnyView(TebyanCardBody(state: s, mode: mode, dimmed: surface == .alwaysOn, stand: surface == .stand, driven: false, now: galleryNow,
                                          spoken: s.spoken(mode, now: galleryNow), season: season, control: control).background(TebyanPalette.field))
        case .compact:
            return AnyView(HStack(spacing: 8) {
                TebyanCardCompactLeading(mode: mode).frame(width: 24, height: 24)
                Spacer(minLength: 30)
                TebyanCardCompactTrailing(state: s, mode: mode, driven: false, now: galleryNow)
            }.padding(.horizontal, 12).frame(maxHeight: .infinity).background(Capsule().fill(Color.black)).foregroundStyle(.white))
        case .minimal:
            return AnyView(TebyanCardMinimal(mode: mode).frame(width: 24, height: 24).padding(6).background(Circle().fill(Color.black)))
        case .small:
            return AnyView(TebyanCardSmall(state: s, mode: mode, driven: false, now: galleryNow).background(TebyanPalette.night))
        }
    }

    /// A banner is framed at the system's real cap (160 points): the real Lock Screen sizes the card to its content up to it.
    @MainActor static func framed(_ view: AnyView, surface: LiveSurface, english: Bool, scheme: ColorScheme, type: DynamicTypeSize) -> AnyView {
        let size = surface.designSize
        let tall = [LiveSurface.lockScreen, .expanded, .alwaysOn].contains(surface)
        let background: Color = surface == .small ? Color(white: 0.09) : (surface.forcesDark ? .black : (scheme == .dark ? Color(white: 0.13) : Color(white: 0.95)))
        return AnyView(view.frame(width: size.width, height: tall ? 160 : size.height).background(background).liveCardLanguage(english: english)
            .environment(\.colorScheme, surface.forcesDark ? .dark : scheme).environment(\.dynamicTypeSize, type))
    }

    @MainActor static func png(_ view: some View) -> Data? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static let accessibility: [(String, DynamicTypeSize)] = [("ax1", .accessibility1), ("ax3", .accessibility3)]
    static let accessibilitySurfaces: [LiveSurface] = [.lockScreen, .expanded, .small, .stand]
}

final class TebyanGalleryTests: XCTestCase {
    @MainActor
    func testWriteTheGallery() throws {
        guard let path = ProcessInfo.processInfo.environment["LIVE_GALLERY_DIR"], !path.isEmpty else { throw XCTSkip("Set LIVE_GALLERY_DIR to a scratch folder.") }
        let dir = URL(fileURLWithPath: path, isDirectory: true)
        var count = 0
        var html = "<!doctype html><meta charset=utf-8><style>body{font:13px system-ui;background:#888}img{max-width:420px}</style>"
        for entry in TebyanGallery.entries {
            let folder = dir.appendingPathComponent("tebyan-" + entry.name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            html += "<h2>\(entry.name)</h2><table>"
            func write(_ surface: LiveSurface, _ en: Bool, _ scheme: ColorScheme, _ type: DynamicTypeSize, _ name: String) throws {
                let v = TebyanGallery.framed(TebyanGallery.card(entry.make(en), surface: surface, stale: entry.stale, season: entry.season, style: entry.style), surface: surface, english: en, scheme: scheme, type: type)
                guard let data = TebyanGallery.png(v) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: folder.appendingPathComponent(name)); count += 1
                html += "<td><img src=\"tebyan-\(entry.name)/\(name)\"></td>"
            }
            for surface in LiveSurface.allCases {
                html += "<tr><th>\(surface.rawValue)</th>"
                for scheme in [ColorScheme.light, .dark] { for en in [false, true] {
                    try write(surface, en, scheme, .large, "\(surface.rawValue)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "ar").png") } }
                html += "</tr>"
            }
            for (label, size) in TebyanGallery.accessibility {
                for surface in TebyanGallery.accessibilitySurfaces {
                    html += "<tr><th>\(surface.rawValue) \(label)</th>"
                    for en in [false, true] { try write(surface, en, .light, size, "\(surface.rawValue)-light-\(en ? "en" : "ar")-\(label).png") }
                    html += "</tr>"
                }
            }
            html += "</table>"
        }
        try html.write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        XCTAssertEqual(count, TebyanGallery.entries.count * (LiveSurface.allCases.count * 4 + TebyanGallery.accessibility.count * TebyanGallery.accessibilitySurfaces.count * 2))
    }

    /// Always runs: every state renders on every surface in both languages and the picture is not blank.
    @MainActor
    func testEveryStateRendersOnEverySurfaceInBothLanguages() throws {
        for entry in TebyanGallery.entries {
            for surface in LiveSurface.allCases {
                for en in [false, true] {
                    let v = TebyanGallery.framed(TebyanGallery.card(entry.make(en), surface: surface, stale: entry.stale, season: entry.season, style: entry.style), surface: surface, english: en, scheme: .dark, type: .large)
                    let data = try XCTUnwrap(TebyanGallery.png(v), "\(entry.name) \(surface.rawValue) \(en)")
                    XCTAssertGreaterThan(data.count, 400, "\(entry.name) \(surface.rawValue) \(en) is blank")
                }
            }
        }
    }
}
