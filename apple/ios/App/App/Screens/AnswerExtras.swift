import SwiftUI
import AVFoundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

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

@MainActor
final class AnswerVoice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Phase: Equatable { case idle, preparing, playing, failed(String) }
    @Published private(set) var phase = Phase.idle
    private var player: AVAudioPlayer?
    private var prepared: Data?
    private var task: Task<Void, Never>?
    private var pressedAt = Date.distantPast
    private var interruptionTokens: [NSObjectProtocol] = []
    private var native: TebyanNative { TebyanNative.shared }

    /// The one press: prepare the audio (the page asks the same service the web's button does), then play it. A second press stops it.
    func toggle(questionID: String, gate: ConsentGate, category: String = "", highRisk: Bool = false) {
        switch phase {
        case .playing: stop(); return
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
        task = Task {
            do {
                guard try await gate.ensure() else {
                    phase = .failed(KitConfig.say("لم يُرسَل شيء. القراءة بصوت تحتاج موافقتك على مشاركة نص الجواب مع الذكاء الاصطناعي.",
                                                  "Nothing was sent. Reading aloud needs your agreement to share the answer text with the AI."))
                    return
                }
                let a = try await native.api.send("POST", "/native/qawl/audio", json: ["id": questionID], timeout: 90, as: TAudioAnswer.self)
                guard !Task.isCancelled else { return }
                guard let data = Data(base64Encoded: a.audioData), !data.isEmpty else { throw KitError.server(502, nil) }
                prepared = data
                play(data, category: category, highRisk: highRisk)
            } catch let e as KitError {
                guard e != .cancelled, !Task.isCancelled else { return }
                phase = .failed(e.message); KitHaptics.error()
            } catch { phase = .failed(KitError.server(0, nil).message) }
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
            watchInterruptions()
            TebyanLive.shared.start(TebyanListenState.make(category: category, highRisk: highRisk, english: KitConfig.english,
                                                           start: Date().addingTimeInterval(-p.currentTime), duration: p.duration))
        } catch {
            prepared = nil   // a clip the device cannot play is not kept
            phase = .failed(KitConfig.say("تعذّر تشغيل الصوت على هذا الجهاز. أعد المحاولة.", "The audio could not be played on this device. Try again."))
            KitHaptics.error()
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

    func stop() {
        task?.cancel(); task = nil
        interruptionTokens.forEach { NotificationCenter.default.removeObserver($0) }; interruptionTokens = []
        player?.stop(); player = nil
        TebyanLive.shared.end()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        phase = .idle
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}

// MARK: - Live Activity (Lock Screen and Dynamic Island) while an answer is read aloud

/// Starts and ends the one Live Activity of the read-aloud button, locally (no push, no server, no App Group). It exists only
/// while the audio plays: stopping, finishing, leaving the answer or a failure ends it at once.
@MainActor
final class TebyanLive {
    static let shared = TebyanLive()

    #if canImport(ActivityKit) && os(iOS)
    func start(_ state: TebyanListenState) {
        guard #available(iOS 16.2, *) else { return }
        guard state.isLive(), ActivityAuthorizationInfo().areActivitiesEnabled else { end(); return }
        let content = ActivityContent(state: state, staleDate: state.staleDate)
        let running = Activity<TebyanLiveAttributes>.activities
        if let current = running.first(where: { $0.activityState == .active }) {
            for extra in running where extra.id != current.id { Task { await extra.end(nil, dismissalPolicy: .immediate) } }
            Task { await current.update(content) }
        } else {
            _ = try? Activity.request(attributes: TebyanLiveAttributes(), content: content, pushType: nil)
        }
    }

    func end() {
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<TebyanLiveAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }
    #else
    func start(_ state: TebyanListenState) {}
    func end() {}
    #endif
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
