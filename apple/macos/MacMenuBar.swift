import AppKit
import SwiftUI

// MARK: - «تبيان اليوم» in the menu bar
//
// The day's public question from the library (the same reading the iPhone widget shows, written by this app in its
// own keychain item), with «افتح الجواب», «اسأل» and «اشرح لي». Nothing is fetched here, nothing of the person is
// shown, and nothing is sent: «اسأل» and «اشرح لي» only open the field; the person presses «تشغيل» themselves.

struct MacMenuBarStatus: View {
    @ObservedObject private var native = TebyanNative.shared
    @Environment(\.openWindow) private var openWindow
    @State private var briefing: TebyanBriefing?

    private func say(_ ar: String, _ en: String) -> String { native.english ? en : ar }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.everyMinute) { context in
                if let item = briefing?.item(on: context.date) {
                    Button { show { _ = TebyanCompanion.shared.openAnswer(item.id) } } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(say("سؤال اليوم", "Today's question")).font(.caption.weight(.semibold)).foregroundStyle(TebyanPalette.gold)
                            Text(item.question).font(.headline).multilineTextAlignment(.leading).lineLimit(3)
                            if !item.summary.isEmpty {
                                Text(item.summary).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(say("يفتح الجواب", "Opens the answer"))
                } else {
                    Text(say("افتح تبيان مرة لتظهر هنا أسئلة المكتبة.", "Open Tebyan once to see the library's questions here."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(spacing: 8) {
                Button { show(nil) } label: { Label(say("افتح تبيان", "Open Tebyan"), systemImage: "macwindow") }
                Spacer()
                Button { show { ShellModel.shared.focusAsk += 1 } } label: { Label(say("اسأل", "Ask"), systemImage: "questionmark.bubble") }
                Button { show { TebyanNative.shared.openExplain() } } label: { Label(say("اشرح لي", "Explain"), systemImage: "lightbulb") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 340)
        .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, Locale(identifier: native.english ? "en" : "ar-u-nu-latn"))
        .onAppear { briefing = TebyanShared.readBriefing() }
    }

    private func show(_ then: (() -> Void)?) {
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
        then?()
    }
}
