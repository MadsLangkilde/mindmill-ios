import MindWheelCore
import SwiftUI

/// A Claude reply: its Markdown, and its options as buttons when it can be answered now (else as a plain list). The
/// cross dismisses the question the session waits on. Pages a ```capture block asks for get a button each that opens
/// them to share.
struct AssistantMessage: View {
    let session: String
    let index: Int
    let item: ChatItem
    var answer: ((String) -> Void)?
    var dismiss: (() -> Void)?

    var body: some View {
        let parts = ReplyParts.parse(item.text)
        let trailing = ReplyParts.trailing(item.text)
        let lastChoices = parts.lastIndex { if case .choices = $0 { return true }; return false }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                switch part {
                case .text(let t):
                    HStack(alignment: .top, spacing: 8) {
                        MarkdownWithDiagrams(markdown: t, title: "Diagram")
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opensLinks(session: session, reply: index, text: item.text)
                        if i == 0, let dismiss { DismissButton(action: dismiss) }
                    }
                case .choices(let c):
                    if let answer, trailing != nil, i == lastChoices {
                        ChoiceButtons(choices: c, answer: answer)
                    } else {
                        ChoiceList(choices: c)
                    }
                case .capture(let urls):
                    if session.isEmpty {
                        CaptureLinks(urls: urls)
                    } else {
                        ForEach(urls, id: \.self) { CaptureButton(session: session, url: $0) }
                    }
                case .meters(let meters):
                    MetersCard(meters: meters)
                }
            }
            if parts.isEmpty, let dismiss { HStack { Spacer(); DismissButton(action: dismiss) } }
            if let d = item.date { MessageTime(date: d) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DismissButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(icon: "xmark").font(.footnote.weight(.semibold)) }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Dismiss the question")
    }
}

/// Options that can no longer be answered, as a quiet list.
struct ChoiceList: View {
    let choices: ReplyChoices

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(choices.options.enumerated()), id: \.offset) { _, o in
                Text(verbatim: "• " + o.label + (o.recommended ? " (recommended)" : ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The options of the reply the session waits on: one tap answers (the recommended one filled); with `multi`, pick
/// several and send them together. A strategy choice has "No strategy" too.
struct ChoiceButtons: View {
    let choices: ReplyChoices
    let answer: (String) -> Void
    @State private var picked: [ChoiceOption] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if choices.multi {
                Text("Pick one or more").font(.caption).foregroundStyle(.secondary)
                FlowLayout {
                    ForEach(Array(choices.buttons.enumerated()), id: \.offset) { _, o in
                        let on = picked.contains(o)
                        Button {
                            if on { picked.removeAll { $0 == o } } else { picked.append(o) }
                        } label: {
                            Label { optionText(o) } icon: { Image(icon: on ? "checkmark.square.fill" : "square") }
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? Brand.accent : nil)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                Button(picked.isEmpty ? "Send" : "Send \(picked.count) picked") {
                    answer(ReplyParts.answer(choices, picked: choices.buttons.filter(picked.contains)))
                }
                .buttonStyle(.borderedProminent)
                .disabled(picked.isEmpty)
            } else {
                FlowLayout {
                    ForEach(Array(choices.buttons.enumerated()), id: \.offset) { _, o in
                        let send = { answer(ReplyParts.answer(choices, picked: [o])) }
                        if o.recommended {
                            Button(action: send) { optionText(o) }.buttonStyle(.borderedProminent)
                        } else {
                            Button(action: send) { optionText(o) }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            Text("Or write your own answer below.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func optionText(_ o: ChoiceOption) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: o.label).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            if o.recommended { Text("Recommended").font(.caption2) }
        }
    }
}

/// What the user sent: on the right, never wider than `UserBubbleWidth` lets it, so the space on its left tells it
/// from Claude's replies at a glance; with a mic when it was said out loud. "Sending…" until the Mac takes it,
/// "Waiting" until its transcript shows it, and "Not sent" with Try again and Remove when it didn't get there. One
/// written in the terminal or Claude desktop of a session carried on together says where it came from.
struct UserMessage: View {
    @Environment(\.liveNamespace) private var liveNS
    let item: ChatItem
    var resend: (Int) -> Void = { _ in }
    var discard: (Int) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            UserBubbleWidth {
                UserText(text: item.fromOutside ? item.body : item.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Brand.accent.opacity(item.pending ? 0.09 : 0.18), in: RoundedRectangle(cornerRadius: 16))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .liveTurnTarget(item, in: liveNS)
            }
            if let from = item.from, item.fromOutside {
                Label("From \(from.name)", icon: OutsideSender.icon(from.name))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Brand.teal)
            }
            HStack(spacing: 6) {
                if item.spoken { Image(icon: "mic").accessibilityLabel("Said out loud") }
                if item.failed {
                    Text("Not sent").foregroundStyle(Brand.error)
                } else if item.waiting {
                    Text("Waiting")
                } else if item.pending {
                    Text("Sending…")
                } else if let d = item.date {
                    Text(MessageTimes.label(d))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if item.failed, let key = item.key {
                ButtonRow {
                    Button("Try again") { resend(key) }.buttonStyle(.bordered)
                    Button("Remove") { discard(key) }.buttonStyle(.borderless)
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A user's words with what they pasted kept where they pasted it: each pasted block a collapsed pill that opens in
/// place.
struct UserText: View {
    let text: String

    var body: some View {
        let parts = PastedText.segments(of: text)
        if parts.contains(where: { if case .paste = $0 { true } else { false } }) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    switch part {
                    case .text(let t): Text(CommandMark.text(t)).fixedSize(horizontal: false, vertical: true)
                    case .paste(let t, let lines): PastedBlock(text: t, lines: lines)
                    }
                }
            }
        } else {
            Text(CommandMark.text(text))
        }
    }
}

/// One pasted block in a message: the paste icon, "Pasted text · 23 lines" and its first line faded; tapped, the
/// whole text in a quiet inset that wraps, scrolls on its own past about 20 lines, and offers Collapse and Copy.
struct PastedBlock: View {
    let text: String
    let lines: Int
    #if DEBUG
    @State private var open = ProcessInfo.processInfo.environment["MINDWHEEL_PASTE_OPEN"] == "1"
    #else
    @State private var open = false
    #endif
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if open {
                expanded
            } else {
                Button { withAnimation(.motion(reduceMotion)) { open = true } } label: { pill }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PastedText.label(lines: lines))
                    .accessibilityHint("Shows the pasted text")
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    private var first: String {
        String(text.split(separator: "\n", omittingEmptySubsequences: true).first ?? "").trimmingCharacters(in: .whitespaces)
    }

    private var pill: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(icon: "doc.on.clipboard").font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(PastedText.label(lines: lines)).font(.subheadline.weight(.semibold))
                Text(verbatim: first).font(.caption).foregroundStyle(.secondary)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
            }
            Image(glyph: .chevronDown).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(icon: "doc.on.clipboard").foregroundStyle(.secondary)
                Text(PastedText.label(lines: lines)).font(.subheadline.weight(.semibold))
            }
            let body = Text(verbatim: text).font(.callout).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if lines > 20 {
                ScrollView { body }.frame(height: 380)
            } else {
                body
            }
            ButtonRow {
                Button { withAnimation(.motion(reduceMotion)) { open = false } } label: { Label("Collapse", glyph: .chevronUp) }
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                } label: { Label(copied ? "Copied" : "Copy", glyph: copied ? .check : .copy) }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }
}

/// Where a message written outside MindWheel came from, as an icon: the terminal, or a desktop app's window.
enum OutsideSender {
    static func icon(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("terminal") || n.contains("iterm") || n.contains("warp") || n.contains("ghostty") || n.contains("command line") {
            return "terminal"
        }
        return "macwindow"
    }
}

/// Lays out a user's bubble at most `fraction` of the chat's width, against the right edge.
struct UserBubbleWidth: Layout {
    var fraction: CGFloat = 0.78

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let width = proposal.width ?? 320
        let size = first.sizeThatFits(ProposedViewSize(width: max(0, width * fraction), height: nil))
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let size = first.sizeThatFits(ProposedViewSize(width: max(0, bounds.width * fraction), height: nil))
        first.place(at: CGPoint(x: bounds.maxX - size.width, y: bounds.minY), proposal: ProposedViewSize(size))
    }
}

/// The day the messages below it were sent, between days.
struct DaySeparator: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
            Text(text).font(.caption.weight(.medium)).foregroundStyle(.secondary).fixedSize()
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
        }
        .padding(.vertical, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A message someone or something else sent into the session (the overview, a factory, voice, another session): on
/// the left, with its own look and icon and the sender's name above. A long one folds.
struct SenderMessage: View {
    let item: ChatItem
    @State private var all = false

    private var long: Bool { item.body.count > 700 || item.body.components(separatedBy: "\n").count > 14 }

    var body: some View {
        let from = item.from ?? Sender(name: "", kind: "")
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(icon: Self.icon(from.kind))
                Text(verbatim: from.name).fontWeight(.semibold)
                if item.spoken { Image(icon: "mic").accessibilityLabel("Said out loud") }
            }
            .font(.caption)
            .foregroundStyle(Brand.teal)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.body)
                    .lineLimit(long && !all ? 14 : nil)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if long {
                    Button(all ? "Show less" : "Show all") { all.toggle() }.buttonStyle(.borderless).font(.caption)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.teal.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            if let d = item.date { MessageTime(date: d) }
        }
        .padding(.trailing, 32)
    }

    static func icon(_ kind: String) -> String {
        switch kind {
        case "overview": return "binoculars"
        case "app": return "app.badge"
        case "factory": return "gearshape.2"
        case "voice": return "waveform"
        case "cli": return "terminal"
        case "person": return "person"
        default: return "bubble.left.and.bubble.right"
        }
    }
}

struct MessageTime: View {
    let date: Date

    var body: some View {
        Text(MessageTimes.label(date)).font(.caption2).foregroundStyle(.secondary)
    }
}

/// The steps Claude took between two messages, folded into a line ("Working… · 4 steps" while it works, the latest
/// step under it); a tap lists them all, with the commands it ran.
struct StepsRow: View {
    let items: [ChatItem]
    let running: Bool
    @Binding var open: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation { open.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if running { ProgressView().controlSize(.mini) } else { Image(icon: "checklist") }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.medium))
                        if !open, !ChatRows.latest(items).isEmpty {
                            Text(ChatRows.latest(items)).font(.caption).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(icon: open ? "chevron.up" : "chevron.down").font(.caption)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Folds the steps" : "Lists the steps")
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                        let step = ToolSteps.step(i)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.title).font(.caption).fixedSize(horizontal: false, vertical: true)
                            if let code = step.code {
                                Text(verbatim: code)
                                    .font(.caption2.monospaced())
                                    .padding(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.leading, 26)
            }
        }
        .padding(.vertical, 2)
    }

    private var title: String {
        let n = items.count == 1 ? "1 step" : "\(items.count) steps"
        return running ? "Working… · \(n)" : n
    }
}

/// A session Claude was refused a tool in: what it wasn't allowed to run, Allow (`session.allow`) and Dismiss
/// (`session.dismiss_denials`: it isn't needed, nothing is said to Claude). The refusal stays until the Mac drops it.
struct PermissionCard: View {
    @Environment(AppModel.self) private var app
    let session: String
    let denials: [String]
    var answered: () async -> Void = {}
    @State private var working: String?

    var body: some View {
        let brain = app.connection.lastHello?.brain ?? "Claude"
        VStack(alignment: .leading, spacing: 8) {
            Label(denials.isEmpty ? "\(brain) needs your permission to go on." : "\(brain) wasn't allowed to run:", icon: "hand.raised")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(denials.enumerated()), id: \.offset) { _, d in
                Text(verbatim: d).font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 8) {
                Button(working == "session.allow" ? "Allowing…" : "Allow for this session") { run("session.allow") }
                    .buttonStyle(.borderedProminent)
                if !app.alwaysAllowMissing {
                    Button(working == "session.allow_always" ? "Allowing…" : "Always Allow") { allowAlways() }
                        .buttonStyle(.bordered)
                        .accessibilityHint("Allow it in every session from now on. You can take it back in Settings.")
                }
                Button(working == "session.dismiss_denials" ? "Dismissing…" : "Dismiss") { run("session.dismiss_denials") }
                    .buttonStyle(.bordered)
                    .accessibilityHint("It isn't needed: stop asking. Nothing is said to \(brain).")
                if working != nil { ProgressView().controlSize(.small) }
            }
            .disabled(working != nil)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.attention.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private func run(_ action: String) {
        working = action
        Task {
            await app.runAndReport(action, jsonOf(("id", session)))
            await answered()
            working = nil
        }
    }

    /// `session.allow_always`; a Mac that doesn't know it hides the button.
    private func allowAlways() {
        working = "session.allow_always"
        Task {
            await app.allowAlways(session: session)
            await answered()
            working = nil
        }
    }
}

extension AppModel {
    /// Allows what a session was refused in every session from now on. On a Mac older than that, the button goes and
    /// nothing else is said.
    func allowAlways(session: String) async {
        do {
            let o = try await runAction("session.allow_always", jsonOf(("id", session)))
            if o.status == .failed {
                if AlwaysAllow.isUnknown(speech: o.speech) { alwaysAllowMissing = true } else { problem(o.speech.isEmpty ? "That didn't work." : o.speech) }
            }
        } catch {
            if AlwaysAllow.isUnknown(error) { alwaysAllowMissing = true } else { problem(error) }
        }
    }
}

/// Above the message box of a Claude Code background session a project's skill started: its lead talks to it, and
/// what the user writes goes to it too (the Mac types it in). While blocked it shows what it waits for
/// (`background.prompt`, answered with `session.backgroundAnswer`), or that it waits for a reply. Stop stops it.
struct BackgroundSessionCard: View {
    @Environment(AppModel.self) private var app
    let session: String
    let state: String
    var prompt: BackgroundPrompt?
    var changed: () async -> Void = {}
    @State private var stopping = false
    @State private var answering = false

    var body: some View {
        let blocked = state == "blocked"
        VStack(alignment: .leading, spacing: 8) {
            if blocked, let prompt {
                Label(prompt.permission ? "It asks for your permission" : "It asks you", icon: "hand.raised.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.attention)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 2) {
                    if !prompt.title.isEmpty {
                        Text(prompt.title).font(.subheadline.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    }
                    if !prompt.detail.isEmpty {
                        if prompt.permission {
                            Text(prompt.detail).font(.caption.monospaced()).fixedSize(horizontal: false, vertical: true)
                                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                .padding(.top, 4)
                        } else {
                            Text(prompt.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .textSelection(.enabled)
                ForEach(Array(prompt.options.enumerated()), id: \.offset) { i, option in
                    Button { answer(i) } label: {
                        Text(option)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(answering)
                }
            } else {
                if blocked {
                    Label("It finished and waits for a reply. Write it below.", icon: "arrowshape.turn.up.left.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.attention)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Label("Claude Code runs this session in the background, and its lead talks to it. What you write below goes to it too.",
                      icon: "terminal")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state != "stopped" {
                Button(stopping ? "Stopping…" : "Stop") {
                    stopping = true
                    Task {
                        do {
                            _ = try await app.call("session.stop", jsonOf(("id", session)))
                            await changed()
                        } catch {
                            app.problem(error)
                        }
                        stopping = false
                    }
                }
                .buttonStyle(.bordered)
                .disabled(stopping)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((blocked ? Brand.attention : Color.secondary).opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private func answer(_ option: Int) {
        answering = true
        Task {
            defer { answering = false }
            do {
                _ = try await app.call("session.backgroundAnswer", jsonOf(("id", session), ("option", option)))
                await changed()
            } catch let e as RemoteError where e.code == "gone" {
                await changed()
            } catch let e as RemoteError where e.isUnknownMethod {
                app.problem("Update MindWheel on the Mac to answer this here.")
            } catch {
                app.problem(error)
            }
        }
    }
}

/// A question the session put to the overview session, above the message box: the user may answer it too, with one
/// of its options or in their own words below.
struct SessionAskCard: View {
    let ask: SessionAsk
    var enabled = true
    let answer: (String) -> Void
    var dismiss: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("It asks the overview, and you can answer").font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                if let dismiss { DismissButton(action: dismiss) }
            }
            Text(ask.question).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if !ask.options.isEmpty {
                ChoiceButtons(choices: ReplyChoices(options: ask.options), answer: answer).disabled(!enabled)
            } else {
                Text("Or write your own answer below.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.attention.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Messages sent while the session works wait for the turn to end and go together.
struct QueuedLine: View {
    let count: Int

    var body: some View {
        Label(count == 1 ? "1 waiting: it gets to it when it's done" : "\(count) waiting: it gets to them when it's done", icon: "tray.full")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Marks an incognito session, of which nothing is kept.
struct IncognitoLine: View {
    var body: some View {
        Label("Incognito: not saved, nothing from it goes into the knowledge base, and it's gone when MindWheel closes on the Mac.",
              icon: "eye.slash")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
    }
}

/// A chip in the colours it is given (a usage limit in slate, where the code is).
struct TintChip: View {
    let text: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    static func landing(_ l: Landing) -> TintChip {
        switch l.state {
        case "main": return TintChip(text: l.title, foreground: Brand.done, background: Brand.done.opacity(0.14))
        case "pullRequest": return TintChip(text: l.title, foreground: Brand.teal, background: Brand.teal.opacity(0.12))
        case "pushed", "local", "mergedElsewhere": return TintChip(text: l.title, foreground: Brand.onWaitingContainer, background: Brand.waitingContainer)
        default: return TintChip(text: l.title, foreground: .secondary, background: Color.secondary.opacity(0.12))
        }
    }
}

/// A Build session whose pull request merged or closed: says so and offers Keep and Archive (and Archive and clean
/// up for the user's own pull request merged into main). Once answered it shows what the Mac did.
struct PROutcomeCard: View {
    @Environment(AppModel.self) private var app
    let session: String
    let outcome: PROutcome
    var archived: () -> Void = {}
    @State private var working: String?
    @State private var done: String?
    @State private var problem: String?

    var body: some View {
        if outcome.asks || done != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text(outcome.text.isEmpty ? "Pull request #\(outcome.number) is \(outcome.merged ? "merged" : "closed")." : outcome.text)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let done {
                    Text(done).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text([outcome.question, outcome.detail].filter { !$0.isEmpty }.joined(separator: " "))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let problem { Text(problem).font(.caption).foregroundStyle(Brand.error) }
                    ButtonRow {
                        Button("Keep") { answer(PROutcome.keep) }.buttonStyle(.bordered)
                        if outcome.cleanUp {
                            Button(working == PROutcome.archive ? "Archiving…" : "Archive") { answer(PROutcome.archive) }.buttonStyle(.bordered)
                            Button(working == PROutcome.cleanUpAnswer ? "Cleaning up…" : "Archive and clean up") { answer(PROutcome.cleanUpAnswer) }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button(working == PROutcome.archive ? "Archiving…" : "Archive") { answer(PROutcome.archive) }.buttonStyle(.borderedProminent)
                        }
                    }
                    .disabled(working != nil)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func answer(_ a: String) {
        working = a
        problem = nil
        Task {
            do {
                let r = try await app.call("session.prAnswer", jsonOf(("id", session), ("answer", a)), timeout: 120)
                if r.bool("archived") == true { archived() }
                let text = r.string("text")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                done = text.isEmpty ? (a == PROutcome.keep ? "Kept." : "Archived.") : text
                app.bumpRefresh()
            } catch {
                problem = error.userMessage
            }
            working = nil
        }
    }
}
