#if os(macOS)
import XCTest
import SwiftUI
@testable import TebyanLiveCard

/// Draws the widgets' own views on the Mac (every size, day and night, plain look, empty, longest text).
/// Writes PNGs only when TEBYAN_GALLERY names a folder.
final class TebyanWidgetGalleryTests: XCTestCase {
    @MainActor func testWidgetsDraw() throws {
        let folder = ProcessInfo.processInfo.environment["TEBYAN_GALLERY"]
        let item = TebyanDaily(id: "q1", question: "طفلي يخاف من الظلام، كيف أساعده؟", summary: "خذ خوفه بجدية، وطمئنه بهدوء وتدرج حتى يطمئن.", category: "بناء الشخصية والثقة")
        let long = TebyanDaily(id: "q2", question: String(repeating: "كيف أتعامل مع نوبات الغضب الشديدة؟ ", count: 5), summary: String(repeating: "اهدأ أولاً ثم احتو الطفل. ", count: 9), category: "السلوك والتربية والتعامل مع المشاعر")
        let small = CGSize(width: 158, height: 158), medium = CGSize(width: 338, height: 158), large = CGSize(width: 338, height: 354)
        func page<V: View>(_ name: String, _ size: CGSize, dark: Bool, plain: Bool, _ content: (TebyanInk) -> V) throws {
            let ink = TebyanInk(dark: dark, plain: plain)
            let view = content(ink).padding(16).frame(width: size.width, height: size.height, alignment: .leading)
                .background { if plain { Color.black } else { TebyanPage(ink: ink) } }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .environment(\.layoutDirection, .rightToLeft).environment(\.colorScheme, dark || plain ? .dark : .light)
                .environment(\.tebyanGallery, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage, name)
            guard let folder else { return }
            let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        for (look, dark, plain) in [("day", false, false), ("night", true, false), ("tinted", true, true)] {
            for (label, q) in [("normal", Optional(item)), ("long", Optional(long)), ("empty", nil)] {
                for (s, size) in [("small", small), ("medium", medium)] {
                    try page("daily-\(s)-\(label)-\(look)", size, dark: dark, plain: plain) { ink in
                        TebyanFolio(item: q, title: "سؤال اليوم", english: false, medium: s == "medium", ink: ink) { if q != nil { TebyanNextMark(ink: ink) } }
                    }
                }
                for (s, size, kind) in [("small", small, TebyanIndexPage.Size.small), ("medium", medium, .medium), ("large", large, .large)] {
                    try page("index-\(s)-\(label)-\(look)", size, dark: dark, plain: plain) { ink in
                        TebyanIndexPage(items: q.map { [$0, TebyanDaily(id: "q3", question: long.question, summary: item.summary, category: "التقنية والإنترنت")] } ?? [], english: false, size: kind, ink: ink)
                    }
                }
            }
            try page("topic-small-gone-\(look)", small, dark: dark, plain: plain) { ink in
                TebyanFolio(item: item, title: item.category, english: false, medium: false, ink: ink, note: "تصنيفك لم يعد متاحاً: تلقائي") { EmptyView() }
            }
        }
    }
}
#endif
