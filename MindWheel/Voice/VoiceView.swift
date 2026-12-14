import AVFoundation
import MindWheelCore
import SwiftUI

/// Talk to the brain, which reaches every action; action cards show what was done and its data. Risky actions ask
/// first: answer out loud or on the card. The start panel and the conversation fade into each other; the state line
/// keeps its place, and so do Stop and Resume.
struct VoiceView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var route = AudioSessionManager.routeName

    var body: some View {
        let v: VoiceConversation = app.voice
        let talking = v.active
        let timeline = v.timeline
        VStack(spacing: 0) {
            LiveNotice(text: v.notice) { v.dismissNotice() }
                .padding(.horizontal, 16)
                .padding(.vertical, v.notice == nil ? 0 : 6)
            if talking {
                VoiceStatus(voice: v, route: route, type: { navigate(.assistant) })
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .transition(.opacity)
            }
            ScrollViewReader { proxy in
                List {
                    if !talking {
                        Section {
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    if app.live.chat.active {
                                        v.notice = "End live chat first: both need the microphone."
                                        return
                                    }
                                    Task { await app.startVoice() }
                                } label: {
                                    Label(v.starting ? "Starting…" : "Talk to \(app.connection.lastHello?.brain ?? "your Mac")", systemImage: "mic.fill")
                                        .font(.title3.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .contentTransition(.opacity)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(v.starting)
                                VoiceEngineLine()
                                Text("Talk as you would to a colleague: it can do anything MindWheel on the Mac can. Start speaking while it answers to interrupt. It keeps going with the screen off.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                ButtonRow {
                                    Button("Type instead") { navigate(.assistant) }
                                    Button("All actions") { navigate(.allActions(area: nil)) }.buttonStyle(.borderless)
                                }
                            }
                        }
                        .transition(.opacity)
                    }
                    Section {
                        if timeline.isEmpty && v.partialText.isEmpty {
                            ListEmptyState(text: talking ? "Listening. Say something." : "No conversation yet.", systemImage: "waveform")
                                .contentTransition(.opacity)
                        }
                        ForEach(timeline) { entry in
                            Group {
                                switch entry {
                                case .said(let b): SaidRow(bubble: b)
                                case .done(let c): VoiceCardView(card: c)
                                }
                            }
                            .id(entry.id)
                            .listRowSeparator(.hidden)
                        }
                        if !v.partialText.isEmpty {
                            SaidBubble(role: "user", text: v.partialText, label: "Listening…")
                                .id("partial")
                                .listRowSeparator(.hidden)
                        }
                    }
                    if !talking {
                        Section("Voice") {
                            Toggle("Always use the phone's own voice", isOn: Binding(get: { app.settings.keylessOnly }, set: { x in app.updateSettings { $0.keylessOnly = x } }))
                            Toggle("Loudspeaker when nothing is connected", isOn: Binding(get: { app.settings.speaker }, set: { x in
                                app.updateSettings { $0.speaker = x }
                                AudioSessionManager.shared.speaker = x
                            }))
                            NavigationLink("Speaking voice") { VoicePickerView() }
                            Button { navigate(.voiceSettings) } label: { Label("Voice API on the Mac", systemImage: "key") }
                        }
                        .transition(.opacity)
                    }
                }
                .onChange(of: timeline.count) { _, _ in if let last = timeline.last { withAnimation { proxy.scrollTo(last.id) } } }
                .onChange(of: v.partialText.isEmpty) { _, empty in if !empty { withAnimation { proxy.scrollTo("partial") } } }
            }
        }
        .animation(.easeInOut(duration: 0.24), value: talking)
        .animation(.easeInOut(duration: 0.2), value: v.notice)
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            AudioSessionManager.shared.onRouteChange = { name in route = name }
            route = AudioSessionManager.routeName
        }
    }
}

/// Where the conversation is, in a place of fixed shape: the state crossfades (a state that lasts only a moment
/// doesn't show), the voice and where it plays sit under it, and Stop and Resume share one slot that keeps its room.
struct VoiceStatus: View {
    let voice: VoiceConversation
    let route: String
    let type: () -> Void

    var body: some View {
        let kind = PhaseDisplay.kind(voice.phase)
        VStack(alignment: .leading, spacing: 4) {
            Steady(value: kind, atOnce: { PhaseDisplay.showsAtOnce(shown: $0, next: $1) }) { k in
                Label(PhaseDisplay.title(k, phase: voice.phase), systemImage: Self.icon(k))
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
            }
            Text([voice.engineLabel, route].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Steady(value: kind, atOnce: { PhaseDisplay.showsAtOnce(shown: $0, next: $1) }) { k in
                let stoppable = k == .speaking || k == .thinking
                ButtonRow {
                    Button("End") { voice.end() }.buttonStyle(.borderedProminent)
                    Button("Type instead", action: type).buttonStyle(.borderless)
                    ZStack {
                        Button("Stop") { voice.stopSpeaking() }
                            .opacity(stoppable ? 1 : 0)
                            .disabled(!stoppable)
                        Button("Resume") { voice.resume() }
                            .opacity(!stoppable && voice.paused ? 1 : 0)
                            .disabled(stoppable || !voice.paused)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func icon(_ k: PhaseDisplay.Kind) -> String {
        switch k {
        case .listening: return "mic.fill"
        case .thinking: return "hourglass"
        case .speaking: return "person.wave.2.fill"
        case .paused: return "pause.fill"
        default: return "waveform"
        }
    }
}

/// One thing said: the user's on the right, the reply on the left, the phone's own notes quietly.
struct SaidRow: View {
    let bubble: VoiceBubble

    var body: some View {
        if bubble.role == "user" {
            SaidBubble(role: "user", text: bubble.text)
        } else if bubble.isAssistant {
            SaidBubble(role: "assistant", text: bubble.text, label: bubble.role == "assistant" && !bubble.final ? "Speaking…" : nil)
        } else if bubble.role == "error" {
            Label(bubble.text, systemImage: "exclamationmark.circle").foregroundStyle(Brand.needsYou).font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(bubble.text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What an action did, or a question before a risky one: answer out loud, or here.
struct VoiceCardView: View {
    @Environment(AppModel.self) private var app
    let card: VoiceActionCard
    @State private var open = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(humanize(card.name.replacingOccurrences(of: ".", with: " "))).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(card.speech)
            if card.needsConfirmation, let token = card.token {
                Text("Answer out loud, or here:").font(.caption).foregroundStyle(.secondary)
                ButtonRow {
                    Button("Yes") { answer(token, yes: true) }.buttonStyle(.borderedProminent)
                    Button("No") { answer(token, yes: false) }
                }
                .disabled(busy)
            } else if card.data != nil {
                DisclosureGroup("Details", isExpanded: $open) {
                    ForEach(Array(DataView.blocks(card.data).enumerated()), id: \.offset) { _, b in
                        switch b {
                        case let .text(_, t): Text(t).font(.caption)
                        case let .fields(_, f): ForEach(f, id: \.self) { Text("\($0.key): \($0.value)").font(.caption) }
                        case let .rows(_, rows): ForEach(rows) { Text("• \($0.title)").font(.caption) }
                        }
                    }
                }
            }
        }
    }

    private func answer(_ token: String, yes: Bool) {
        busy = true
        Task {
            defer { busy = false }
            let r = try? await app.call(yes ? "action.confirm" : "action.cancel", jsonOf(("token", token)))
            app.voice.answered(card, speech: yes ? r?.string("speech") ?? "Done." : "")
        }
    }
}
