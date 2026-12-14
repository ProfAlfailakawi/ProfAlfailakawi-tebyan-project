import SwiftUI
import AVFoundation

// MARK: - The AI consent, asked from any screen (Apple 5.1.1(i)); the words are the page's own

/// What the consent sheet needs from whoever asks: the page's text and the two answers.
@MainActor
protocol ConsentHost: ObservableObject {
    var consent: TConsent? { get }
    func accept() async
    func decline() async
}

extension AskModel: ConsentHost {}

/// Asks once, before anything of the answer leaves the device for the AI. Nothing is sent when the person says no.
@MainActor
final class ConsentGate: ObservableObject, ConsentHost {
    @Published private(set) var consent: TConsent?
    @Published var showConsent = false
    private var waiting: CheckedContinuation<Bool, Never>?
    private var native: TebyanNative { TebyanNative.shared }

    /// True when the person has agreed (now or before). Throws the kit's own error when the page could not be asked.
    func ensure() async throws -> Bool {
        if native.aiConsent || native.demo { return true }
        // Read the page's answer afresh: an agreement withdrawn on the web since the last read must not be taken as given.
        let c = try await native.api.get("/native/ai-consent", as: TConsent.self)
        consent = c
        // Never an empty agreement: the words must have arrived.
        guard !c.text.title.isEmpty else { throw KitError.offline }
        if c.granted { return true }
        showConsent = true
        return await withCheckedContinuation { waiting = $0 }
    }

    func accept() async {
        showConsent = false
        _ = try? await native.api.send("POST", "/native/ai-consent", json: ["granted": true], as: TConsent.self)
        waiting?.resume(returning: true); waiting = nil
    }

    func decline() async {
        showConsent = false
        _ = try? await native.api.send("POST", "/native/ai-consent", json: ["granted": false], as: TConsent.self)
        waiting?.resume(returning: false); waiting = nil
    }
}

// MARK: - «استمع للجواب»: a button the person presses. Nothing is ever spoken by itself.

struct TAudioAnswer: Decodable {
    var audioData: String
    var mimeType: String
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        audioData = (try? c.decode(String.self, forKey: .audioData)) ?? ""
        mimeType = (try? c.decode(String.self, forKey: .mimeType)) ?? "audio/wav"
    }
    enum K: String, CodingKey { case audioData, mimeType }
}

/// What the Live Activity's buttons ask of the player (the person's own taps; nothing starts by itself).
@MainActor
protocol TebyanLiveTransport: AnyObject {
    func liveTogglePause()
    func liveSkip(_ seconds: TimeInterval)
    /// The watch's sleep timer ran out: the clip stops as if «إيقاف» were pressed.
    func liveStop()
}

@MainActor
final class AnswerVoice: NSObject, ObservableObject, AVAudioPlayerDelegate, TebyanLiveTransport {
    enum Phase: Equatable { case idle, preparing, playing, paused, failed(String) }
    @Published private(set) var phase = Phase.idle
    private var player: AVAudioPlayer?
    private var prepared: Data?
    private var task: Task<Void, Never>?
    private var pressedAt = Date.distantPast
    private var interruptionTokens: [NSObjectProtocol] = []
    /// What the card may say about the clip being read (its public category; nothing for a high-risk question).
    private var cardInfo = (category: "", highRisk: false)
    private var native: TebyanNative { TebyanNative.shared }

    /// The one press: prepare the audio (the page asks the same service the web's button does), then play it. A second press stops it.
    func toggle(questionID: String, gate: ConsentGate, category: String = "", highRisk: Bool = false) {
        switch phase {
        case .playing: stop(); return
        case .paused: resume(); return
        case .preparing:
            // A double tap must not cancel what the first tap just started.
            if Date().timeIntervalSince(pressedAt) > 0.8 { stop() }
            return
        default: break
        }
        pressedAt = Date()
        guard QawlData.validID(questionID) else { return }
        KitHaptics.tap()
        if let data = prepared { play(data, category: category, highRisk: highRisk); return }
        phase = .preparing
        watch()
        task = Task {
            do {
                guard try await gate.ensure() else {
                    defer { watch() }
                    phase = .failed(KitConfig.say("لم يُرسَل شيء. القراءة بصوت تحتاج موافقتك على مشاركة نص الجواب مع الذكاء الاصطناعي.",
                                                  "Nothing was sent. Reading aloud needs your agreement to share the answer text with the AI."))
                    return
                }
                // The wait of up to 90 s begins here (not while the consent sheet is open): a card shows only if it lasts or the person leaves.
                TebyanLive.shared.prepareAudio(category: category, highRisk: highRisk)
                let a = try await native.api.send("POST", "/native/qawl/audio", json: ["id": questionID], timeout: 90, as: TAudioAnswer.self)
                guard !Task.isCancelled else { TebyanLive.shared.endPreparation(); return }
                guard let data = Data(base64Encoded: a.audioData), !data.isEmpty else { throw KitError.server(502, nil) }
                prepared = data
                play(data, category: category, highRisk: highRisk)
            } catch let e as KitError {
                TebyanLive.shared.endPreparation()
                guard e != .cancelled, !Task.isCancelled else { return }
                phase = .failed(e.message); KitHaptics.error(); watch()
            } catch { TebyanLive.shared.endPreparation(); phase = .failed(KitError.server(0, nil).message); watch() }
        }
    }

    private func play(_ data: Data, category: String, highRisk: Bool) {
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
            try session.setActive(true)
            #endif
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            guard p.play() else { throw KitError.server(0, nil) }
            player = p
            phase = .playing
            cardInfo = (category, highRisk)
            watchInterruptions()
            TebyanLive.shared.transport = self
            TebyanLive.shared.begin()
            publish(.playing)
            watch()
        } catch {
            prepared = nil   // a clip the device cannot play is not kept
            phase = .failed(KitConfig.say("تعذّر تشغيل الصوت على هذا الجهاز. أعد المحاولة.", "The audio could not be played on this device. Try again."))
            KitHaptics.error()
            watch()
        }
    }

    /// A call, another app, or unplugged headphones stops the clip: the button and the Live Activity must not go on saying it plays.
    private func watchInterruptions() {
        #if os(iOS)   // the Mac has no audio session to interrupt: the clip simply plays until it ends or is stopped
        guard interruptionTokens.isEmpty else { return }
        let nc = NotificationCenter.default
        interruptionTokens.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in if began { self?.stop() } }
        })
        interruptionTokens.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let reason = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            Task { @MainActor in if reason { self?.stop() } }
        })
        #endif
    }

    /// The card for the clip as it is now (nil when nothing is loaded).
    private func card(_ phase: TebyanListenState.Phase) -> TebyanListenState? {
        guard let p = player else { return nil }
        let position = phase == .finished ? p.duration : p.currentTime
        return TebyanListenState.make(category: cardInfo.category, highRisk: cardInfo.highRisk, english: KitConfig.english,
                                      start: Date().addingTimeInterval(-p.currentTime), duration: p.duration,
                                      phase: phase, position: position)
    }

    private func publish(_ phase: TebyanListenState.Phase) {
        if let state = card(phase) { TebyanLive.shared.show(state) }
    }

    /// The Live Activity's «إيقاف مؤقت» and «تشغيل», and the in-app «استئناف».
    func liveTogglePause() {
        switch phase {
        case .playing: pause()
        case .paused: resume()
        default: TebyanLive.shared.end()   // no clip is loaded any more: a card that cannot be obeyed goes
        }
    }

    func pause() {
        guard phase == .playing, let p = player else { return }
        p.pause()
        phase = .paused
        publish(.paused)
        watch()
    }

    func resume() {
        guard phase == .paused, let p = player else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard p.play() else { stop(); return }
        phase = .playing
        publish(.playing)
        watch()
    }

    /// «تقديم 15 ثانية». Past the end it is the end.
    func liveSkip(_ seconds: TimeInterval) {
        guard let p = player, phase == .playing || phase == .paused else { return }
        let target = p.currentTime + seconds
        if target >= p.duration - 0.05 { finished(); return }
        p.currentTime = max(0, target)
        publish(phase == .paused ? .paused : .playing)
        watch()
    }

    func liveStop() { stop() }

    /// The watch shows what this button is doing: only the phase, position and length, never the question or the answer.
    private func watch() {
        #if os(iOS)
        let link = TebyanWatchLink.shared
        switch phase {
        case .preparing: link.playerPreparing()
        case .playing, .paused:
            guard let p = player else { link.endPlayer(); return }
            link.playerState(playing: phase == .playing, position: p.currentTime, duration: p.duration)
        case .idle, .failed: link.endPlayer()
        }
        #endif
    }

    func stop() {
        task?.cancel(); task = nil
        interruptionTokens.forEach { NotificationCenter.default.removeObserver($0) }; interruptionTokens = []
        let hadClip = player != nil
        if phase == .preparing { TebyanLive.shared.endPreparation() }
        player?.stop(); player = nil
        // Only a clip that was loaded owns a card: an idle button (leaving a screen) must not end the finished card still
        // waiting for the person's next question, nor another screen's.
        if hadClip { TebyanLive.shared.end() }
        if TebyanLive.shared.transport === self { TebyanLive.shared.transport = nil }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        phase = .idle
        watch()
    }

    /// The clip ran to its end: the card says so and stays a few minutes (it asks for the next question) instead of «0:00».
    private func finished() {
        let done = card(.finished)
        let length = player?.duration ?? 0
        task?.cancel(); task = nil
        interruptionTokens.forEach { NotificationCenter.default.removeObserver($0) }; interruptionTokens = []
        player?.stop(); player = nil
        if let done { TebyanLive.shared.finish(done) } else { TebyanLive.shared.end() }
        if TebyanLive.shared.transport === self { TebyanLive.shared.transport = nil }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        phase = .idle
        #if os(iOS)
        TebyanWatchLink.shared.playerFinished(duration: length)
        #else
        _ = length
        #endif
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            if flag { self.finished() } else { self.stop() }
        }
    }
}

// MARK: - Live Activity (Lock Screen and Dynamic Island) while an answer is read aloud

/// The one place the read-aloud button talks to its Live Activity. The card is local (no push, no server, no App Group) and
/// exists only for a clip that is loaded: stopping, leaving the answer or a failure ends it at once; running to the end turns
/// it into a few minutes of «انتهى، اسأل سؤالاً جديداً». The iOS work is in TebyanLiveController.swift; the Mac has no card.
@MainActor
final class TebyanLive {
    static let shared = TebyanLive()
    /// The player the card's buttons drive. Weak: a card whose player is gone has nothing to obey.
    weak var transport: TebyanLiveTransport?

    #if canImport(ActivityKit) && os(iOS)
    /// Once, from didFinishLaunching: a card left by a run that was killed while an answer was read aloud goes (nothing plays
    /// after a launch), and the observers start. Not later: a clip started by a link or Spotlight must keep its card.
    func launch() { if #available(iOS 16.2, *) { TebyanLiveController.shared.launch() } }
    /// A new clip: the person's earlier «إخفاء» does not apply to it.
    func begin() { if #available(iOS 16.2, *) { TebyanLiveController.shared.begin() } }
    /// The audio of an answer is being made (up to 90 s), or the answer itself (up to 30 s): a card shows only if the wait lasts or the person leaves.
    func prepareAudio(category: String, highRisk: Bool) { if #available(iOS 16.2, *) { TebyanLiveController.shared.prepareAudio(category: category, highRisk: highRisk) } }
    func endPreparation() { if #available(iOS 16.2, *) { TebyanLiveController.shared.endPreparation() } }
    func answerStarted() { if #available(iOS 16.2, *) { TebyanLiveController.shared.answerStarted() } }
    func answerEnded(success: Bool) { if #available(iOS 16.2, *) { TebyanLiveController.shared.answerEnded(success: success) } }
    func show(_ state: TebyanListenState) { if #available(iOS 16.2, *) { TebyanLiveController.shared.show(state) } }
    func finish(_ state: TebyanListenState) { if #available(iOS 16.2, *) { TebyanLiveController.shared.finish(state) } }
    func end() { if #available(iOS 16.2, *) { TebyanLiveController.shared.end() } }
    /// «إخفاء»: the card only; the clip goes on.
    func hide() { if #available(iOS 16.2, *) { TebyanLiveController.shared.hide() } }
    #else
    func launch() {}
    func begin() {}
    func prepareAudio(category: String, highRisk: Bool) {}
    func endPreparation() {}
    func answerStarted() {}
    func answerEnded(success: Bool) {}
    func show(_ state: TebyanListenState) {}
    func finish(_ state: TebyanListenState) {}
    func end() {}
    func hide() {}
    #endif

    #if DEBUG && canImport(ActivityKit) && os(iOS)
    /// Debug builds only: a made-up clip (90 s, «السلوك») in the named state, for looking at the card. Nothing plays.
    func debugShow(_ name: String, english: Bool) {
        let phase: TebyanListenState.Phase = name == "paused" ? .paused : (name == "finished" ? .finished : .playing)
        let now = Date()
        let position: Double = phase == .playing ? 20 : (phase == .paused ? 45 : 90)
        let state = TebyanListenState.make(category: "السلوك", highRisk: false, english: english, start: now.addingTimeInterval(-position),
                                           duration: 90, phase: phase, position: position)
        begin()
        if phase == .finished { show(TebyanListenState.make(category: "السلوك", highRisk: false, english: english, start: now.addingTimeInterval(-20), duration: 90)); finish(state) }
        else { show(state) }
    }
    #endif

    func togglePause() { if let transport { transport.liveTogglePause() } else { end() } }
    func skip(_ seconds: TimeInterval = TebyanListenState.skip) { if let transport { transport.liveSkip(seconds) } else { end() } }
}

// MARK: - «اسمع الرأي المخالف» (القرين الفلسفي)

@MainActor
final class ShadowModel: ObservableObject {
    enum Phase: Equatable { case idle, running, done(String), failed(String) }
    @Published private(set) var phase = Phase.idle
    private var task: Task<Void, Never>?
    private var native: TebyanNative { TebyanNative.shared }

    func summon(questionID: String, gate: ConsentGate) {
        guard QawlData.validID(questionID), phase != .running else { return }
        KitHaptics.tap()
        phase = .running
        task = Task {
            do {
                guard try await gate.ensure() else {
                    phase = .failed(KitConfig.say("لم يُرسَل شيء. الرأي المخالف يحتاج موافقتك على مشاركة نص السؤال مع الذكاء الاصطناعي.",
                                                  "Nothing was sent. The opposing view needs your agreement to share the question with the AI."))
                    return
                }
                let a = try await native.api.send("POST", "/native/qawl/shadow", json: ["id": questionID], timeout: 60, as: TOracleAnswer.self)
                guard !Task.isCancelled else { return }
                if a.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw KitError.server(502, nil) }
                phase = .done(a.text); KitHaptics.success()
            } catch let e as KitError {
                guard e != .cancelled, !Task.isCancelled else { return }
                phase = .failed(e.message); KitHaptics.error()
            } catch { phase = .failed(KitError.server(0, nil).message) }
        }
    }

    func reset() { task?.cancel(); task = nil; phase = .idle }
}

struct ShadowSection: View {
    let questionID: String
    @ObservedObject var model: ShadowModel
    @ObservedObject var gate: ConsentGate
    @Environment(\.tbEnglish) private var en
    private var tint: Color { Color.kitDynamic(light: "#A6603F", dark: "#F0A184") }

    var body: some View {
        VStack(spacing: KitTheme.Space.m) {
            switch model.phase {
            case .idle:
                TSecondaryButton(title: en ? "Hear the opposing view" : "اسمع الرأي المخالف", symbol: "scalemass", tint: tint) { model.summon(questionID: questionID, gate: gate) }
                    .frame(maxWidth: .infinity)
            case .running:
                HStack(spacing: 10) {
                    ProgressView()
                    Text(en ? "Preparing the opposing view…" : "جاري تجهيز الرأي المخالف...").font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                }
                .frame(maxWidth: .infinity).kitCard()
                .accessibilityElement(children: .combine)
            case .done(let text):
                VStack(alignment: .leading, spacing: 10) {
                    Label(en ? "The opposing view" : "الرأي المخالف", systemImage: "scalemass").font(.headline).foregroundStyle(tint)
                    TBlocksView(blocks: TMarkdown.blocks(text), accent: tint)
                    TSecondaryButton(title: en ? "Hide" : "إخفاء", symbol: "xmark", tint: KitTheme.textSecondary) { model.reset() }
                }
                .frame(maxWidth: .infinity, alignment: .leading).kitCard()
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(tint.opacity(0.8)).frame(width: 3).padding(.vertical, 14) }
                .textSelection(.enabled)
            case .failed(let message):
                VStack(spacing: 10) {
                    Label(message, systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.danger).multilineTextAlignment(.leading)
                    TSecondaryButton(title: en ? "Try again" : "أعد المحاولة", symbol: "arrow.clockwise") { model.summon(questionID: questionID, gate: gate) }
                }
                .frame(maxWidth: .infinity).kitCard()
            }
        }
    }
}
