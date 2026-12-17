import MindWheelCore
import SwiftUI

/// What live chat talks to: an open session, or a new one made from the first thing said (`params` as for
/// `session.new` / `voice.start` `newSession`).
enum LiveChatTarget: Equatable {
    case session(String)
    case newSession(params: JSONObject)
}

/// The message box's button while it is empty: starts live chat, and ends it while it runs here. `started` gets a new
/// session's id once the Mac has made it.
struct LiveChatButton: View {
    @Environment(AppModel.self) private var app
    let target: LiveChatTarget
    var enabled = true
    var started: (String) -> Void = { _ in }

    var body: some View {
        let live = app.live
        let here = live.here(target) != nil
        ZStack {
            if here {
                Button { live.end() } label: {
                    Image(systemName: "stop.circle.fill").font(.title2).foregroundStyle(Brand.needsYou)
                }
                .accessibilityLabel("End live chat")
                .transition(.opacity)
            } else {
                Button { live.start(target, started: started) } label: {
                    Image(systemName: "waveform.circle.fill").font(.title2)
                }
                .disabled(!enabled)
                .accessibilityLabel("Talk live")
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: here)
    }
}

/// Above the message box while live chat runs: what it hears, thinks and says, with Stop. Ending it is the message
/// box's button.
struct LiveChatPanel: View {
    @Environment(AppModel.self) private var app
    let target: LiveChatTarget

    var body: some View {
        let live = app.live
        let kind = live.here(target)
        VStack(alignment: .leading, spacing: 0) {
            switch kind {
            case .phone: PhoneLiveTurn(chat: live.chat, showSent: !isSession)
            case .api: ApiLiveTurn(voice: app.voice, showSaid: showSaid)
            case nil: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.24), value: kind)
    }

    private var isSession: Bool { if case .session = target { return true }; return false }

    /// The Mac writes what live voice says into the session's transcript; otherwise, or with no session yet, it shows here.
    private var showSaid: Bool {
        if case .session = target { return app.connection.lastHello?.writesLiveVoice != true }
        return true
    }
}

enum LiveShow: Hashable { case starting, heard, listening, thinking, working, speaking, paused }

/// What the user must see at once: their own words, a reply being read, and listening once it has started.
func liveAtOnce(_ shown: LiveShow, _ next: LiveShow) -> Bool {
    next == .heard || next == .speaking || (next == .listening && shown == .starting)
}

/// Live chat on the phone: what is heard so far shows as the next message of yours, with "Listening…"; once sent it
/// shows on its way until the Mac has it. While the session works or a reply is read out, a quiet line says how to
/// stop it. Each state fades into the next in a place of its own, and one that lasts only a moment doesn't show.
struct PhoneLiveTurn: View {
    let chat: LiveChat
    /// What was said and is on its way shows here; in a session its chat shows it instead, like a typed message.
    var showSent = true

    var body: some View {
        let heard = [chat.draft, chat.partialText].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " ")
        let now: LiveShow = !heard.isEmpty ? .heard
            : chat.phase == .speaking ? .speaking
            : chat.phase == .paused ? .paused
            : chat.working ? .working
            : chat.phase == .listening ? .listening
            : .starting
        let unconfirmed = chat.unconfirmed.filter { showSent || $0.role != "user" }
        VStack(alignment: .leading, spacing: 6) {
            LiveNotice(text: chat.notice) { chat.dismissNotice() }
            ForEach(unconfirmed) { item in
                UnconfirmedRow(item: item, resend: { chat.resend($0) }, discard: { chat.discard($0) })
            }
            Steady(value: now, atOnce: liveAtOnce) { show in
                switch show {
                case .heard:
                    HeardBubble(text: heard) {
                        FlowLayout {
                            LiveLabel(text: chat.partialText.isEmpty ? "Sends when you pause" : "Listening…", color: Brand.accent)
                            Button("Send now") { chat.sendHeard() }.buttonStyle(.borderless)
                            Button("Clear") { chat.clearHeard() }
                                .buttonStyle(.borderless)
                                .opacity(chat.draft.isEmpty ? 0 : 1)
                                .disabled(chat.draft.isEmpty)
                        }
                    }
                case .speaking:
                    LiveLine(text: "Reading the reply. Talk to interrupt.", action: "Stop reading") { chat.stopSpeaking() }
                case .paused:
                    LiveLine(text: "Paused while another app has the audio.", action: "Resume") { chat.resume() }
                case .working, .thinking:
                    LiveLine(text: "It's working. Say “stop” to stop it; what else you say waits until it's done.", action: "Stop") { chat.stopWork() }
                case .listening:
                    LiveLabel(text: "Listening… · \(VoiceConfig.onPhone)", color: Brand.accent)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                case .starting:
                    LiveLine(text: "Starting…")
                }
            }
        }
        .animation(.easeInOut(duration: 0.24), value: unconfirmed.count)
    }
}

/// Live voice in the session through the Mac's voice API: only what is being said right now, since the Mac writes
/// what was said into the session's transcript. With `showSaid` (no session yet, or a Mac that doesn't write live
/// voice into the transcript) what was said shows here too.
struct ApiLiveTurn: View {
    let voice: VoiceConversation
    var showSaid = true

    var body: some View {
        let kind = PhaseDisplay.kind(voice.phase)
        let speaking = voice.starting ? nil : voice.speaking
        let now: LiveShow = voice.starting ? .starting
            : !voice.partialText.trimmingCharacters(in: .whitespaces).isEmpty ? .heard
            : voice.paused ? .paused
            : kind == .speaking || speaking != nil ? .speaking
            : kind == .thinking ? .thinking
            : .listening
        VStack(alignment: .leading, spacing: 6) {
            LiveNotice(text: voice.notice) { voice.dismissNotice() }
            if showSaid {
                ForEach(voice.bubbles.filter { $0.final && ($0.role == "user" || $0.isAssistant) }) { b in
                    SaidBubble(role: b.role == "user" ? "user" : "assistant", text: b.text)
                }
            }
            if let speaking {
                SaidBubble(role: "assistant", text: speaking, label: "Speaking…").transition(.opacity)
            }
            Steady(value: now, atOnce: liveAtOnce) { show in
                switch show {
                case .starting:
                    LiveLine(text: "Starting \(voice.engineLabel.isEmpty ? "the voice" : voice.engineLabel)…")
                case .heard:
                    HeardBubble(text: voice.partialText) { LiveLabel(text: "Listening…", color: Brand.accent) }
                case .speaking:
                    LiveLine(text: "Speaking. Talk to interrupt.", action: "Stop") { voice.stopSpeaking() }
                case .thinking, .working:
                    LiveLine(text: "Thinking…")
                case .paused:
                    LiveLine(text: "Paused while another app has the audio.")
                case .listening:
                    LiveLabel(text: "Listening… · \(voice.engineLabel)", color: Brand.accent)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .animation(.easeInOut(duration: 0.24), value: speaking != nil)
    }
}

/// Shows `value` once it has lasted `PhaseDisplay.holdMs`, unless `atOnce` lets it through straight away, each value
/// fading into the next in a place at least one line high.
struct Steady<T: Hashable, Content: View>: View {
    let value: T
    let atOnce: (T, T) -> Bool
    @ViewBuilder let content: (T) -> Content
    @State private var steady: SteadyValue<T>?

    var body: some View {
        let shown = steady?.shown ?? value
        ZStack(alignment: .leading) {
            content(shown)
                .id(shown)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .animation(.easeInOut(duration: 0.22), value: shown)
        .task(id: value) {
            var s = steady ?? SteadyValue(value, atOnce: atOnce)
            s.update(value, now: Self.now())
            steady = s
            while let due = steady?.due(now: Self.now()) {
                try? await Task.sleep(nanoseconds: UInt64(due + 5) * 1_000_000)
                if Task.isCancelled { return }
                var t = steady ?? s
                t.tick(now: Self.now())
                steady = t
            }
        }
    }

    static func now() -> Int64 { Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000) }
}

/// What is heard so far, drawn as the message it becomes, so nothing jumps when it is sent.
struct HeardBubble<Below: View>: View {
    let text: String
    @ViewBuilder let below: Below

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            below
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Brand.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .padding(.leading, 40)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Something said in live voice: the user's on the right, the reply on the left.
struct SaidBubble: View {
    let role: String
    let text: String
    var label: String?

    var body: some View {
        let user = role == "user"
        VStack(alignment: .leading, spacing: 2) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            if let label { Text(label).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(user ? Brand.accent.opacity(0.14) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        .padding(user ? .leading : .trailing, 40)
        .frame(maxWidth: .infinity, alignment: user ? .trailing : .leading)
    }
}

/// A message live chat sent that the Mac doesn't show yet (on its way, or failed), or a note of the phone's own.
struct UnconfirmedRow: View {
    let item: ChatItem
    let resend: (Int) -> Void
    let discard: (Int) -> Void

    var body: some View {
        if item.role == "user" {
            VStack(alignment: .trailing, spacing: 4) {
                SaidBubble(role: "user", text: item.text, label: item.failed ? "Not sent" : "Sending…")
                if item.failed, let key = item.key {
                    FlowLayout {
                        Button("Try again") { resend(key) }.buttonStyle(.bordered)
                        Button("Discard", role: .destructive) { discard(key) }.buttonStyle(.borderless)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            Text(item.text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct LiveLabel: View {
    let text: String
    let color: Color

    var body: some View {
        Label(text, systemImage: "waveform")
            .font(.footnote.weight(.medium))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 36)
    }
}

struct LiveLine: View {
    let text: String
    var action: String?
    var onAction: () -> Void = {}

    var body: some View {
        FlowLayout {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 36)
            if let action { Button(action, action: onAction).buttonStyle(.borderless) }
        }
    }
}

/// A problem with live voice, in the layout above it, until dismissed.
struct LiveNotice: View {
    let text: String?
    let dismiss: () -> Void

    var body: some View {
        if let text {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Brand.needsYou)
                Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Dismiss")
            }
            .transition(.opacity)
        }
    }
}
