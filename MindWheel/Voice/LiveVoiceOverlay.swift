import MindWheelCore
import SwiftUI

/// What the live voice overlay shows, from either kind of live voice (the phone's own, or the Mac's voice API).
struct LiveOverlayState {
    enum Mode: Equatable { case starting, listening, thinking, speaking, paused }

    var mode: Mode
    /// Heard and kept for this turn.
    var heard: String
    /// The words still being recognised, the latest.
    var latest: String
    var level: Double
    var pauseStarted: Date?
    var pauseLength: Int
    var speaking: String?
    var notice: String?
    /// The phone decides when a turn ends (its own voice): Send now and Cancel work.
    var ownsTurns: Bool
    var working: Bool
    var engine: String

    var words: String { [heard, latest].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " ") }

    /// The id the words move to the chat under: the user's bubble of the same words takes over their place.
    var turnId: String { LiveOverlayState.turnId(words) }

    static func turnId(_ text: String) -> String { "live:" + PendingMatch.normal(text) }

    @MainActor static func of(_ chat: LiveChat) -> LiveOverlayState {
        let mode: Mode = chat.phase == .paused ? .paused
            : chat.phase == .speaking && !chat.machine.checkingBargeIn ? .speaking
            : !chat.micReady ? .starting
            : chat.working && chat.draft.isEmpty && chat.partialText.isEmpty ? .thinking
            : .listening
        return LiveOverlayState(mode: mode, heard: chat.draft, latest: chat.partialText, level: chat.level, pauseStarted: chat.pauseStarted,
                                pauseLength: chat.pauseLength, speaking: chat.speakingText, notice: chat.notice, ownsTurns: true,
                                working: chat.working, engine: VoiceConfig.onPhone)
    }

    @MainActor static func of(_ voice: VoiceConversation) -> LiveOverlayState {
        let kind = PhaseDisplay.kind(voice.phase)
        let speaking = voice.starting ? nil : voice.speaking
        let mode: Mode = voice.starting ? .starting
            : voice.paused ? .paused
            : !voice.partialText.trimmingCharacters(in: .whitespaces).isEmpty ? .listening
            : kind == .speaking || speaking != nil ? .speaking
            : kind == .thinking ? .thinking
            : .listening
        return LiveOverlayState(mode: mode, heard: "", latest: voice.partialText, level: voice.level, pauseStarted: nil, pauseLength: 0,
                                speaking: speaking, notice: voice.notice, ownsTurns: false, working: kind == .thinking, engine: voice.engineLabel)
    }
}

/// The words move from the overlay into the chat in this namespace.
private struct LiveNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var liveNamespace: Namespace.ID? {
        get { self[LiveNamespaceKey.self] }
        set { self[LiveNamespaceKey.self] = newValue }
    }
}

extension View {
    /// The user's bubble of words said in live voice takes over from the overlay's words when the turn is sent.
    @ViewBuilder
    func liveTurnTarget(_ item: ChatItem, in ns: Namespace.ID?) -> some View {
        if let ns, item.spoken, item.pending {
            matchedGeometryEffect(id: LiveOverlayState.turnId(item.text), in: ns, isSource: false)
        } else {
            self
        }
    }
}

/// Live voice, over the lower part of a chat (it may float; the chat scrolls clear of it): a glow that follows the
/// voice, the words as they are recognised (the latest stronger), a ring counting down the pause before they go,
/// and Send now, Cancel and End voice. Thinking after a turn is sent, Speaking while the reply is read (tap to stop).
/// When a turn goes, its words move up into the chat as the user's bubble.
struct LiveVoiceOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.liveNamespace) private var ns
    let target: LiveChatTarget

    var body: some View {
        let live = app.live
        switch live.here(target) {
        case .phone:
            let chat = live.chat
            content(LiveOverlayState.of(chat), send: { chat.sendHeard() }, cancel: { chat.clearHeard() },
                    stopSpeaking: { chat.stopSpeaking() }, stopWork: { chat.stopWork() }, dismissNotice: { chat.dismissNotice() })
        case .api:
            let voice = app.voice!
            content(LiveOverlayState.of(voice), send: {}, cancel: {}, stopSpeaking: { voice.stopSpeaking() }, stopWork: nil,
                    dismissNotice: { voice.dismissNotice() })
        case nil:
            EmptyView()
        }
    }

    private func content(_ s: LiveOverlayState, send: @escaping () -> Void, cancel: @escaping () -> Void, stopSpeaking: @escaping () -> Void,
                         stopWork: (() -> Void)?, dismissNotice: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 36, height: 4)
            if let n = s.notice { LiveNotice(text: n, dismiss: dismissNotice) }
            HStack(alignment: .center, spacing: 14) {
                VoiceOrb(level: s.level, mode: s.mode)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(s)).font(.headline).foregroundStyle(s.mode == .speaking ? Brand.teal : .primary)
                    Text(subtitle(s)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeInOut(duration: 0.2), value: s.mode)
            }
            words(s)
            if s.mode == .speaking, let said = s.speaking {
                Button(action: stopSpeaking) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(Brand.teal)
                        Text(said).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "stop.circle").foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Brand.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop speaking")
                .accessibilityValue(said)
            }
            ButtonRow {
                if s.ownsTurns {
                    Button(action: send) {
                        HStack(spacing: 8) {
                            PauseRing(started: s.pauseStarted, length: s.pauseLength).frame(width: 18, height: 18)
                            Text("Send now")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(s.words.isEmpty)
                    Button("Cancel", action: cancel)
                        .buttonStyle(.bordered)
                        .disabled(s.words.isEmpty)
                }
                if s.mode == .speaking {
                    Button("Stop speaking", action: stopSpeaking).buttonStyle(.bordered)
                } else if s.working, let stopWork {
                    Button("Stop", action: stopWork).buttonStyle(.bordered)
                }
                Button(role: .destructive) { app.live.end() } label: { Label("End voice", systemImage: "xmark") }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.12), radius: 16, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    @ViewBuilder
    private func words(_ s: LiveOverlayState) -> some View {
        if !s.words.isEmpty {
            ScrollView {
                (Text(s.heard.isEmpty ? "" : s.heard + (s.latest.isEmpty ? "" : " ")).foregroundStyle(.primary.opacity(0.75))
                    + Text(s.latest).foregroundStyle(.primary).fontWeight(.semibold))
                    .font(.title3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .background(Brand.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    .modifier(LiveTurnSource(id: s.turnId, ns: ns))
            }
            .defaultScrollAnchor(.bottom)
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func title(_ s: LiveOverlayState) -> String {
        switch s.mode {
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        case .paused: return "Paused"
        }
    }

    private func subtitle(_ s: LiveOverlayState) -> String {
        switch s.mode {
        case .starting: return "Getting the microphone ready · \(s.engine)"
        case .listening:
            if s.pauseStarted != nil && !s.words.isEmpty { return "Sends when you stay quiet" }
            return s.working ? "Still working · what you say now waits for it" : "Talk when you're ready · \(s.engine)"
        case .thinking: return "Your words are on their way · talk to add more"
        case .speaking: return "Tap the reply to stop it · talk to interrupt"
        case .paused: return "Another app has the audio"
        }
    }
}

private struct LiveTurnSource: ViewModifier {
    let id: String
    let ns: Namespace.ID?

    func body(content: Content) -> some View {
        if let ns { content.matchedGeometryEffect(id: id, in: ns, isSource: true) } else { content }
    }
}

/// A soft brand-teal glow that grows with the voice, breathing while it waits, turning while it thinks.
struct VoiceOrb: View {
    let level: Double
    let mode: LiveOverlayState.Mode

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: mode == .paused)) { t in
            let time = t.date.timeIntervalSinceReferenceDate
            let breath = 0.5 + 0.5 * sin(time * 2)
            let voice = mode == .listening ? level : mode == .speaking ? 0.35 + 0.25 * breath : 0.15 * breath
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Brand.teal.opacity(0.55), Brand.teal.opacity(0)], center: .center, startRadius: 4, endRadius: 30))
                    .scaleEffect(1 + 0.45 * voice)
                Circle()
                    .fill(LinearGradient(colors: [Brand.teal, Brand.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 30, height: 30)
                    .scaleEffect(1 + 0.18 * voice)
                    .rotationEffect(.radians(mode == .thinking ? time * 2 : 0))
                if mode == .thinking {
                    Circle().trim(from: 0, to: 0.3).stroke(Brand.teal, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 44, height: 44)
                        .rotationEffect(.radians(time * 3))
                }
            }
            .animation(.easeOut(duration: 0.12), value: level)
        }
        .accessibilityHidden(true)
    }
}

/// Counts down the pause before the words go: full when it starts, empty when they are sent.
struct PauseRing: View {
    let started: Date?
    let length: Int

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: started == nil)) { t in
            let left: Double = started.map { s in max(0, 1 - t.date.timeIntervalSince(s) * 1000 / Double(max(1, length))) } ?? 0
            ZStack {
                Circle().stroke(Color.white.opacity(0.35), lineWidth: 2.5)
                Circle().trim(from: 0, to: left).stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if started == nil { Image(systemName: "arrow.up").font(.caption2.weight(.bold)) }
            }
        }
        .accessibilityHidden(true)
    }
}
