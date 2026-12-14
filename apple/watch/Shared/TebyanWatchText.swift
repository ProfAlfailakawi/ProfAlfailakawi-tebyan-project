import Foundation

enum TebyanWatchText {
    static let faceKind = "TebyanWatchFace"
    static let stackKind = "TebyanWatchStack"
    static let itemID = "tebyan-library"
    static let route = "mylibrary"
    static let phoneBundleID = "com.dralfailakawi.tebyan.ios"

    static func appName(arabic: Bool) -> String { arabic ? "تبيان" : "Tebyan" }
    static func library(arabic: Bool) -> String { arabic ? "في مكتبتك" : "in your library" }
    static func updated(arabic: Bool) -> String { arabic ? "آخر تحديث" : "Updated" }
    static func empty(arabic: Bool) -> String {
        arabic ? "احفظ إجابة من التطبيق لتجدها هنا." : "Save an answer in the app to see it here."
    }
    static func waiting(arabic: Bool) -> String {
        arabic ? "افتح تبيان على الآيفون لمزامنة مكتبتك." : "Open Tebyan on iPhone to sync your library."
    }
    static func savedLabel(_ count: Int, arabic: Bool) -> String {
        let n = max(count, 0)
        if arabic {
            switch n {
            case 0: return "لا إجابات محفوظة"
            case 1: return "إجابة محفوظة"
            case 2: return "إجابتان محفوظتان"
            case 3...10: return "\(n) إجابات محفوظة"
            default: return "\(n) إجابة محفوظة"
            }
        }
        return n == 1 ? "1 saved answer" : "\(n) saved answers"
    }
    static func compactCount(_ count: Int) -> String { count > 99 ? "99+" : String(max(count, 0)) }
    static func widgetName(arabic: Bool) -> String { arabic ? "مكتبتي" : "My Library" }
    static func faceDescription(arabic: Bool) -> String {
        arabic ? "لمحة هادئة عن إجاباتك المحفوظة." : "A calm glance at saved answers."
    }
    static func stackDescription(arabic: Bool) -> String {
        arabic ? "عدد إجاباتك المحفوظة على الساعة." : "Your saved answer count on your wrist."
    }

    // The player: the iPhone reads the answer aloud, the watch only sends its buttons.
    static func playerTitle(arabic: Bool) -> String { arabic ? "يُقرأ على الآيفون" : "Playing on iPhone" }
    static func preparing(arabic: Bool) -> String { arabic ? "يُجهَّز الصوت…" : "Preparing audio…" }
    static func finished(arabic: Bool) -> String { arabic ? "انتهت القراءة" : "Finished" }
    static func play(arabic: Bool) -> String { arabic ? "تشغيل" : "Play" }
    static func pause(arabic: Bool) -> String { arabic ? "إيقاف مؤقت" : "Pause" }
    static func back(arabic: Bool) -> String { arabic ? "رجوع 15 ثانية" : "Back 15 seconds" }
    static func forward(arabic: Bool) -> String { arabic ? "تقديم 15 ثانية" : "Forward 15 seconds" }
    static func sleepTitle(arabic: Bool) -> String { arabic ? "مؤقت الإيقاف" : "Sleep timer" }
    static func sleepOff(arabic: Bool) -> String { arabic ? "بلا مؤقت" : "Off" }
    static func sleepChoice(_ minutes: Int, arabic: Bool) -> String {
        if minutes <= 0 { return sleepOff(arabic: arabic) }
        return arabic ? "بعد \(minutes) دقيقة" : "After \(minutes) min"
    }
    static func sleepUntil(arabic: Bool) -> String { arabic ? "يتوقف" : "Stops" }
    static func needsPhone(arabic: Bool) -> String {
        arabic ? "قرّب الآيفون وافتح تبيان لتعمل الأزرار." : "Keep iPhone near with Tebyan open to use the buttons."
    }
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(Int(seconds.rounded(.down)), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
