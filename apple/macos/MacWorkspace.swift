import SwiftUI
import AppKit

// MARK: - The window: sidebar, the ask field, and the page or its native screen
//
// Colours and type are تبيان's own (KitTheme as TebyanConfig installs it: lapis, ink, the night pair, and the gold of
// Qawl Fasl), the motif is the site's eight-point star, and the motion is the kit's calm set. The home section is the
// site's own home page, untouched: a search page and nothing else.

struct MacWorkspace: View {
    @ObservedObject var model: ShellModel
    @ObservedObject var host: MacWebHost
    @ObservedObject private var native = TebyanNative.shared
    @StateObject private var ask = MacAskState()
    @AppStorage("tebyan.mac.sidebarShown") private var sidebarShown = true
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var curtain = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var en: Bool { native.english }
    /// The section the page is on; the one just asked for shows at once, before the page answers.
    private var current: String? { native.requested ?? model.active }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            MacSidebar(model: model, host: host, current: current, choose: choose)
                .navigationSplitViewColumnWidth(min: 224, ideal: 260, max: 320)
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar { toolbar }
        .tint(KitTheme.accent)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .environment(\.locale, TebyanLocale.locale(english: en))
        .background(KitTheme.background)
        .onReceive(model.$request) { r in if let r { choose(r.id) } }
        .onReceive(model.$pageReady) { ready in if ready { lift(after: 0.35) } }
        .onChange(of: host.phase) { _, p in if case .failed = p { lift(after: 0) } }
        .onAppear {
            visibility = sidebarShown ? .all : .detailOnly
            lift(after: 15)   // never hold the page hostage
        }
        .onChange(of: visibility) { _, v in sidebarShown = v != .detailOnly }
    }

    private func choose(_ id: String) {
        if id != ShellScript.accountID && id == model.active && native.requested == nil { return }
        model.openDestination(id)
    }

    private func lift(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard curtain else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.92)) { curtain = false }
        }
    }

    // MARK: Detail

    private var detail: some View {
        ZStack {
            TebyanContent(model: model, id: model.active ?? "", placement: .split, ignoredEdges: [])
            if case .failed(let offline) = host.phase {
                MacFailureView(offline: offline) { host.loadHome() }
                    .transition(.opacity)
            }
            if curtain {
                MacCurtain()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                    .zIndex(2)
            }
            MacAskPalette(state: ask, run: run)
                .zIndex(3)
        }
        .overlay(alignment: .top) { MacProgressLine(progress: host.progress, active: host.phase == .loading || (host.progress > 0 && host.progress < 1)) }
        .animation(reduceMotion ? nil : KitMotion.pageAnimation, value: host.phase)
        .tToast($host.notice)
        .navigationTitle(current.map { model.label(for: $0) } ?? KitConfig.say(ShellBrand.name, ShellBrand.nameEn))
    }

    /// What the ask field does with its text: open the chosen answer of Qawl Fasl, or hand the question to «اسأل».
    private func run(_ choice: MacAskState.Choice) {
        switch choice {
        case .question(let id):
            native.openQuestionID = id
            model.open("qawlfasl")
        case .ask(let text):
            switch TAskHandoff.route(text, settled: native.settled, supported: native.supported, webForced: native.webForced) {
            case .native:
                native.askSeed = text
                native.openAskFocused()
                // The page may still land elsewhere (a sign-in, another language): then the text goes to the web «اسأل».
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    guard native.askSeed == text, native.showsNative(for: "ask") == nil else { return }
                    prefillWebAsk(text)
                }
            case .web:
                prefillWebAsk(text)
            }
        }
        ask.reset()
    }

    /// The native «اسأل» is not on screen: clear its latches (nothing waits to surprise it later) and fill the web
    /// «اسأل» instead. Only filled, never sent: the person presses «تشغيل», and the page asks for AI consent first.
    private func prefillWebAsk(_ text: String) {
        native.askSeed = nil
        native.askFocusPending = false
        let api = native.api, context = TAskHandoff.webContext(text)
        Task { try? await api.sendIgnoringBody("POST", "/native/open", json: ["tab": "ask", "context": context]) }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { host.back() } label: { Image(systemName: "chevron.backward") }
                .disabled(!host.canGoBack || native.showsNative(for: model.active) != nil)
                .help(KitConfig.say("السابق", "Back"))
            Button { host.forward() } label: { Image(systemName: "chevron.forward") }
                .disabled(!host.canGoForward || native.showsNative(for: model.active) != nil)
                .help(KitConfig.say("التالي", "Forward"))
        }
        ToolbarItem(placement: .principal) {
            MacAskField(state: ask, model: model, run: run)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let url = host.currentPublicURL, native.showsNative(for: model.active) == nil {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                    .help(KitConfig.say("مشاركة رابط الصفحة", "Share this page"))
            }
            Button { model.openDestination(ShellScript.accountID) } label: {
                Image(systemName: native.authenticated ? "person.crop.circle.fill" : "person.crop.circle")
            }
            .help(native.authenticated ? KitConfig.say("الحساب والإعدادات", "Account & settings") : KitConfig.say("تسجيل الدخول", "Sign in"))
        }
    }
}

// MARK: - Sidebar

struct MacSidebar: View {
    @ObservedObject var model: ShellModel
    @ObservedObject var host: MacWebHost
    @ObservedObject private var native = TebyanNative.shared
    let current: String?
    let choose: (String) -> Void
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    private var en: Bool { native.english }
    private var items: [ShellNavItem] { model.signedIn ? model.destinations : ShellModel.fallback(english: en) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(model.grouped(items), id: \.title) { group in
                        VStack(alignment: .leading, spacing: 3) {
                            if !group.title.isEmpty {
                                Text(group.title)
                                    .font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                                    .padding(.horizontal, 12).padding(.bottom, 4)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(group.items) { item in
                                MacSidebarRow(item: item, shortcut: shortcut(for: item), selected: TPageData.normalize(current ?? "") == item.id, pill: pill) {
                                    // Before the page has answered, the choice waits for it (ShellModel.open).
                                    if model.signedIn { choose(item.id) } else { model.open(item.id) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 12)
                .animation(reduceMotion ? nil : KitMotion.spring, value: current)
            }
            footer
        }
        .background(alignment: .bottom) { ornament }
    }

    private func shortcut(for item: ShellNavItem) -> String? {
        guard let i = items.firstIndex(of: item), i < 9 else { return nil }
        return "⌘\(i + 1)"
    }

    private var brand: some View {
        HStack(spacing: 12) {
            // The app's own icon, shown as it is.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: 44, height: 44)
                .shadow(color: ShellBrand.deep.opacity(0.25), radius: 6, y: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(en ? ShellBrand.nameEn : ShellBrand.name)
                    .font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(TTheme.ink)
                Text(en ? ShellBrand.name : ShellBrand.nameEn)
                    .font(.caption.weight(.medium)).foregroundStyle(TTheme.gold)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !host.online {
                Label(KitConfig.say("لا يوجد اتصال بالإنترنت", "No internet connection"), systemImage: "wifi.slash")
                    .font(.caption.weight(.semibold)).foregroundStyle(KitTheme.warning)
                    .transition(.opacity)
            }
            Picker(KitConfig.say("المظهر", "Appearance"), selection: Binding(get: { model.themePref }, set: { model.setTheme($0) })) {
                Text(KitConfig.say("تلقائي", "Auto")).tag("auto")
                Text(KitConfig.say("نهاري", "Light")).tag("light")
                Text(KitConfig.say("ليلي", "Dark")).tag("dark")
            }
            .pickerStyle(.segmented).labelsHidden()
            .help(KitConfig.say("المظهر: تلقائي يتبع جهازك", "Appearance: Auto follows your Mac"))
            Button { model.openDestination(ShellScript.accountID) } label: {
                HStack(spacing: 10) {
                    MacIconTile(symbol: native.authenticated ? "person.crop.circle.fill" : "person.crop.circle", neutral: true, side: 26)
                    Text(native.authenticated ? KitConfig.say("الحساب والإعدادات", "Account & settings") : KitConfig.say("تسجيل الدخول والإعدادات", "Sign in & settings"))
                        .font(.callout.weight(.medium)).foregroundStyle(KitTheme.textPrimary)
                    Spacer(minLength: 0)
                    Text("⌘,").font(.caption.monospaced()).foregroundStyle(KitTheme.textSecondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KitTheme.surface.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(KitTheme.separator.opacity(0.8), lineWidth: 0.6))
                .contentShape(Rectangle())
            }
            .buttonStyle(KitPress())
        }
        .padding(12)
        .animation(reduceMotion ? nil : KitMotion.quick, value: host.online)
    }

    /// The site's eight-point star, faint, resting in the lower corner. It never moves and never takes a click.
    private var ornament: some View {
        Star8()
            .stroke(KitTheme.accent.opacity(0.10), lineWidth: 1)
            .frame(width: 220, height: 220)
            .offset(x: direction == .rightToLeft ? 70 : -70, y: 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct MacSidebarRow: View {
    let item: ShellNavItem
    let shortcut: String?
    let selected: Bool
    let pill: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MacIconTile(symbol: item.symbol, selected: selected)
                Text(item.label)
                    .font(.system(.body, design: .rounded).weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.white : KitTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if item.badge > 0 {
                    Text(verbatim: item.badge > 99 ? "99+" : "\(item.badge)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .foregroundStyle(selected ? ShellBrand.primary : Color.white)
                        .background(Capsule().fill(selected ? Color.white : KitTheme.brand))
                        .accessibilityLabel(KitConfig.say("\(item.badge) جديدة", "\(item.badge) new"))
                } else if let shortcut, hovering || selected {
                    Text(verbatim: shortcut)
                        .font(.caption.monospaced())
                        .foregroundStyle(selected ? Color.white.opacity(0.7) : KitTheme.textSecondary)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(kitHex: "#3F61AE"), Color(kitHex: "#2B4585")], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
                        .shadow(color: ShellBrand.primary.opacity(0.35), radius: 8, y: 4)
                        .matchedGeometryEffect(id: "selection", in: pill)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(KitTheme.accentSoft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(KitPress())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// One quiet tile per destination, as on the iPhone: the brand colour, or glass-white on the selected row.
struct MacIconTile: View {
    let symbol: String
    var selected = false
    var neutral = false
    var side: CGFloat = 26
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(selected ? ShellBrand.primary : Color.white)
            .frame(width: side, height: side)
            .background(
                RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.white) : AnyShapeStyle((neutral ? Color.gray : ShellBrand.primary).gradient))
            )
            .accessibilityHidden(true)
    }
}

// MARK: - The ask field (⌘L / ⌘F) and its palette

@MainActor
final class MacAskState: ObservableObject {
    enum Choice: Equatable { case ask(String), question(String) }

    @Published var text = ""
    @Published var focused = false
    @Published var highlighted = 0

    var cleaned: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Answers already in the Qawl Fasl library that match what is being typed (the same match the page makes).
    var matches: [QawlQuestion] {
        Array(TSearch.matches(QawlData.shared.questions, term: TText.normalizeSearchText(text)).prefix(5))
    }
    /// The first row always hands the text to «اسأل»; the library's answers follow.
    var choices: [Choice] { cleaned.isEmpty ? [] : [.ask(cleaned)] + matches.map { .question($0.id) } }
    var open: Bool { focused && !cleaned.isEmpty }

    func move(_ by: Int) {
        let n = choices.count
        guard n > 0 else { return }
        highlighted = (highlighted + by + n) % n
    }

    func reset() { text = ""; highlighted = 0; focused = false }
}

struct MacAskField: View {
    @ObservedObject var state: MacAskState
    @ObservedObject var model: ShellModel
    let run: (MacAskState.Choice) -> Void
    @FocusState private var focus: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle.magnifyingglass")
                .foregroundStyle(focus ? KitTheme.accent : KitTheme.textSecondary)
                .accessibilityHidden(true)
            TextField("", text: $state.text, prompt: Text(KitConfig.say("اسأل تبيان أو ابحث في قول فصل…", "Ask Tebyan or search Qawl Fasl…")).foregroundColor(KitTheme.textSecondary))
                .textFieldStyle(.plain)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(KitTheme.textPrimary)
                .focused($focus)
                .onSubmit(submit)
                .onKeyPress(.downArrow) { state.move(1); return .handled }
                .onKeyPress(.upArrow) { state.move(-1); return .handled }
                .onKeyPress(.escape) { state.reset(); focus = false; return .handled }
                .accessibilityLabel(KitConfig.say("اسأل تبيان", "Ask Tebyan"))
            if !state.text.isEmpty {
                Button { state.text = ""; state.highlighted = 0 } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(KitTheme.textSecondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(KitConfig.say("مسح", "Clear"))
            } else if !focus {
                Text(verbatim: "⌘L").font(.caption.monospaced()).foregroundStyle(KitTheme.textSecondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(KitTheme.separator.opacity(0.5)))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(minWidth: 260, idealWidth: 460, maxWidth: 560)
        .background(Capsule().fill(KitTheme.surface.opacity(scheme == .dark ? 0.9 : 1)))
        .overlay(Capsule().strokeBorder(focus ? KitTheme.accent : KitTheme.separator, lineWidth: focus ? 1.5 : 0.8))
        .shadow(color: KitTheme.accent.opacity(focus ? 0.28 : 0), radius: 8)
        .animation(.easeOut(duration: 0.15), value: focus)
        .onChange(of: focus) { _, now in
            state.focused = now
            // The palette's answers come from the library the page already serves; it is read once, when first needed.
            if now { Task { await QawlData.shared.load() } }
        }
        .onChange(of: state.focused) { _, now in if !now && focus { focus = false } }
        .onChange(of: state.text) { _, _ in state.highlighted = 0 }
        .onChange(of: model.focusAsk) { _, _ in focus = true }
    }

    private func submit() {
        let list = state.choices
        guard !list.isEmpty else { return }
        run(list[min(max(0, state.highlighted), list.count - 1)])
        focus = false
    }
}

/// Drops from under the toolbar while the ask field has text: «اسأل تبيان» first, then matching answers of Qawl Fasl.
/// It is part of the window (not a popover), so the caret never leaves the field.
struct MacAskPalette: View {
    @ObservedObject var state: MacAskState
    @ObservedObject private var qawl = QawlData.shared
    let run: (MacAskState.Choice) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if state.open {
                // A click anywhere else closes it.
                Color.black.opacity(0.08).contentShape(Rectangle()).onTapGesture { state.focused = false }
                    .transition(.opacity)
                panel
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : KitMotion.spring, value: state.open)
    }

    private var panel: some View {
        let choices = state.choices
        let questions = state.matches
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(choices.enumerated()), id: \.offset) { i, choice in
                if i == 1 {
                    Text(KitConfig.say("من مكتبة قول فصل", "From the Qawl Fasl library"))
                        .font(.caption.weight(.semibold)).foregroundStyle(TTheme.gold)
                        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
                }
                Button { run(choice) } label: { row(choice, questions: questions, on: i == state.highlighted) }
                    .buttonStyle(.plain)
            }
            Text(KitConfig.say("↩ للفتح · ↑↓ للتنقل · esc للإغلاق", "↩ open · ↑↓ move · esc close"))
                .font(.caption2).foregroundStyle(KitTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center).padding(.top, 6)
        }
        .padding(10)
        .frame(maxWidth: 560)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(LinearGradient(colors: [KitTheme.accent.opacity(0.35), KitTheme.separator.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.22), radius: 28, y: 14)
        .padding(.top, 10).padding(.horizontal, 20)
    }

    @ViewBuilder private func row(_ choice: MacAskState.Choice, questions: [QawlQuestion], on: Bool) -> some View {
        HStack(spacing: 10) {
            switch choice {
            case .ask(let text):
                MacIconTile(symbol: "questionmark.bubble", selected: on, side: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(KitConfig.say("اسأل تبيان", "Ask Tebyan")).font(.caption.weight(.semibold)).foregroundStyle(on ? Color.white.opacity(0.85) : KitTheme.textSecondary)
                    Text(verbatim: text).font(.body.weight(.semibold)).foregroundStyle(on ? Color.white : KitTheme.textPrimary).lineLimit(1)
                }
            case .question(let id):
                let q = questions.first { $0.id == id }
                MacIconTile(symbol: "checkmark.seal", selected: on, side: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: q?.question ?? "").font(.body.weight(.medium)).foregroundStyle(on ? Color.white : KitTheme.textPrimary).lineLimit(1)
                    if let c = q?.category, !c.isEmpty {
                        Text(verbatim: c).font(.caption).foregroundStyle(on ? Color.white.opacity(0.8) : KitTheme.textSecondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 6)
            if on { Image(systemName: "return").font(.caption.weight(.bold)).foregroundStyle(Color.white.opacity(0.8)).accessibilityHidden(true) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? AnyShapeStyle(KitTheme.brand) : AnyShapeStyle(Color.clear)))
        .contentShape(Rectangle())
    }
}

// MARK: - States: opening, loading, no connection

/// The opening moment: تبيان's deep field (lapis into night), its eight-point star turning slowly, and the name.
/// The icon is not redrawn here. With Reduce Motion nothing moves.
struct MacCurtain: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = false
    @State private var breathe = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(kitHex: "#35539A"), Color(kitHex: "#1B2A52"), Color(kitHex: "#0F1630")], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(kitHex: "#6F8BD6").opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 420)
                .scaleEffect(breathe ? 1.08 : 0.94)
            ZStack {
                Star8().stroke(Color.white.opacity(0.14), lineWidth: 1).frame(width: 420, height: 420).rotationEffect(.degrees(turn ? 45 : 0))
                Star8().stroke(Color(kitHex: "#D9B25A").opacity(0.30), lineWidth: 1).frame(width: 280, height: 280).rotationEffect(.degrees(turn ? -45 : 0))
                Star8().stroke(Color.white.opacity(0.10), lineWidth: 1).frame(width: 600, height: 600).rotationEffect(.degrees(turn ? 22 : 0))
            }
            VStack(spacing: 14) {
                Text(KitConfig.say(ShellBrand.name, ShellBrand.nameEn))
                    .font(.system(size: 64, weight: .bold, design: .serif)).foregroundStyle(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                Capsule().fill(Color(kitHex: "#D9B25A")).frame(width: 56, height: 3)
                Text(KitConfig.say("نفتح لك صفحتك…", "Opening your page…"))
                    .font(.system(.callout, design: .rounded).weight(.medium)).foregroundStyle(Color.white.opacity(0.80))
            }
        }
        .clipped()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 40).repeatForever(autoreverses: true)) { turn = true }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { breathe = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(KitConfig.say("جارٍ فتح تبيان", "Opening Tebyan"))
    }
}

/// The page could not be reached: said plainly, with the way back. It retries by itself when the connection returns.
struct MacFailureView: View {
    let offline: Bool
    let retry: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            KitBackdrop()
            Star8().stroke(KitTheme.accent.opacity(0.08), lineWidth: 1).frame(width: 520, height: 520).accessibilityHidden(true)
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [KitTheme.accent.opacity(0.18), KitTheme.accent.opacity(0.03)], center: .center, startRadius: 2, endRadius: 64))
                    Circle().strokeBorder(KitTheme.accent.opacity(0.18), lineWidth: 1)
                    Image(systemName: offline ? "wifi.slash" : "exclamationmark.icloud").font(.system(size: 42, weight: .light)).foregroundStyle(KitTheme.accent)
                }
                .frame(width: 112, height: 112)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.92).opacity(appeared || reduceMotion ? 1 : 0)
                .accessibilityHidden(true)
                Text(offline ? KitConfig.say("لا يوجد اتصال بالإنترنت", "No internet connection") : KitConfig.say("تعذّر فتح تبيان", "Tebyan could not be opened"))
                    .font(.system(.title2, design: .serif).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                Text(offline ? KitConfig.say("سنعيد المحاولة من تلقاء أنفسنا حين يعود الاتصال.", "We will try again by ourselves when the connection returns.")
                             : KitConfig.say("الخادم لم يُجب الآن. أعد المحاولة بعد لحظات.", "The server did not answer just now. Try again in a moment."))
                    .font(.callout).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
                TPrimaryButton(title: KitConfig.say("أعد المحاولة", "Try again"), symbol: "arrow.clockwise", action: retry)
                    .frame(width: 220)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(32).frame(maxWidth: 440)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { appeared = true } }
    }
}

/// A hairline of gold into lapis along the top while a page loads.
struct MacProgressLine: View {
    let progress: Double
    let active: Bool
    var body: some View {
        GeometryReader { g in
            Capsule()
                .fill(LinearGradient(colors: [Color(kitHex: "#D9B25A"), KitTheme.accent], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(0, g.size.width * min(1, max(0.06, progress))), height: 2.5)
                .shadow(color: KitTheme.accent.opacity(0.5), radius: 4)
        }
        .frame(height: 2.5)
        .opacity(active ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: progress)
        .animation(.easeOut(duration: 0.4), value: active)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
