import MindmillCore
import SwiftUI

/// A session's conversation, kept in step with `session.get` and `session.changed`.
@MainActor
@Observable
final class ChatModel {
    private(set) var log = ChatLog()
    private(set) var loaded = false
    private(set) var error: String?
    var id: String?
    /// The reply whose question the user dismissed here, hidden until the Mac says so too.
    var dismissedAt: Int?
    /// The overview question the user answered or dismissed here, hidden until the Mac drops it.
    var askSettled: SessionAsk?
    /// The user answered the session's ask to be archived here, hidden until the Mac drops it.
    var archiveAnswered = false
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var again = false

    init(id: String? = nil) { self.id = id }

    func reset(_ id: String?) {
        self.id = id
        log = ChatLog()
        loaded = false
        error = nil
        dismissedAt = nil
        askSettled = nil
        archiveAnswered = false
    }

    func fetch(_ app: AppModel) async {
        guard let id else { return }
        if fetching { again = true; return }
        fetching = true
        defer { fetching = false }
        repeat {
            again = false
            do {
                let since = log.since
                let r = try await app.call("session.get", jsonOf(("id", id), ("since", since)))
                guard id == self.id else { return }
                if log.apply(r, askedSince: since) {
                    log.reset()
                    _ = log.apply(try await app.call("session.get", jsonOf(("id", id), ("since", 0))), askedSince: 0)
                }
                loaded = true
                error = nil
            } catch {
                self.error = error.userMessage
            }
        } while again
    }

    /// Sends a message, shown at once as "Sending…". A usage limit takes it out again (the caller puts it back in the
    /// box); anything else leaves it as "Not sent", to send again or remove. Throws what went wrong.
    func send(_ text: String, spoken: Bool = false, app: AppModel) async throws {
        guard let id else { return }
        let key = log.addPending(text, spoken: spoken)
        try await deliver(id, key: key, text: text, spoken: spoken, app: app)
    }

    func resend(key: Int, app: AppModel) async throws {
        guard let id, let m = log.retryPending(key: key) else { return }
        try await deliver(id, key: key, text: m.text, spoken: m.spoken, app: app)
    }

    private func deliver(_ id: String, key: Int, text: String, spoken: Bool, app: AppModel) async throws {
        do {
            _ = try await app.call("session.send", jsonOf(("id", id), ("text", text), ("spoken", spoken ? true : nil)))
            await fetch(app)
        } catch {
            if (error as? RemoteError)?.code == "limited" { log.dropPending(key: key) } else { log.failPending(key: key) }
            throw error
        }
    }

    func discard(key: Int) { log.dropPending(key: key) }

    /// A line from the phone itself in the transcript (live chat's "Got it."), kept until the session is opened afresh.
    func note(_ text: String) { log.note(text) }

    /// `session.changed` for this session: fetch when the Mac has more than the phone.
    func changed(_ data: JSONObject, _ app: AppModel) async {
        guard data.text("id") == id else { return }
        if log.isBehind(count: data.int("count")) || data.bool("busy") != log.busy || data.string("state") != log.state { await fetch(app) }
    }
}

/// The session transcripts open on the phone: one `ChatModel` per session, shared by the chat screen and live chat,
/// so what one adds the other shows.
@MainActor
final class SessionChats {
    static let shared = SessionChats()
    private var models: [String: ChatModel] = [:]

    func model(_ id: String) -> ChatModel {
        if let m = models[id] { return m }
        let m = ChatModel(id: id)
        models[id] = m
        return m
    }

    func existing(_ id: String) -> ChatModel? { models[id] }

    func forget(_ id: String) { models[id] = nil }
}

/// The messages of a session and a box to answer in. Claude's steps fold into a line between messages; the reply
/// the session waits on gets its options as buttons and a cross that dismisses the question. Below the messages, in
/// the layout: a refused tool, a question put to the overview, how many messages wait, live chat, and the box.
struct ChatPane<Header: View>: View {
    @Environment(AppModel.self) private var app
    let chat: ChatModel
    var placeholder = "Message"
    var empty = "No messages yet."
    let header: (SessionInfo?) -> Header
    @State private var draft = ""
    @State private var openSteps: Set<String> = []

    init(chat: ChatModel, placeholder: String = "Message", empty: String = "No messages yet.", @ViewBuilder header: @escaping (SessionInfo?) -> Header) {
        self.chat = chat
        self.placeholder = placeholder
        self.empty = empty
        self.header = header
    }

    /// Opening a conversation shows its newest message, again once the rows above have their real heights.
    private func openAtEnd(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("end", anchor: .bottom)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            proxy.scrollTo("end", anchor: .bottom)
            try? await Task.sleep(for: .milliseconds(400))
            proxy.scrollTo("end", anchor: .bottom)
        }
    }

    var body: some View {
        let log = chat.log
        let items = log.items
        let rows = ChatRows.group(items)
        let session = log.session
        let busy = log.busy
        let locked = app.sendLock != nil
        let leftBehind = session?.questionLeftBehind ?? false
        let waits = session.map { $0.needsYou && !$0.asksArchive && !$0.questionLeftBehind } ?? false
        let waiting = waits ? ReplyParts.waitingIndex(items, busy: busy).flatMap { $0 == chat.dismissedAt ? nil : $0 } : nil
        let active = ReplyParts.activeIndex(items, busy: busy, leftBehind: leftBehind).flatMap { $0 == chat.dismissedAt ? nil : $0 }
        let ask = session?.asks.flatMap { $0 == chat.askSettled || busy ? nil : $0 }
        let lastIsSteps: Bool = { if case .steps = rows.last { return true }; return false }()
        VStack(spacing: 0) {
            if session?.incognito == true { IncognitoLine() }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        header(session)
                        if let e = chat.error, !chat.loaded {
                            ErrorRetry(message: e) { Task { await chat.fetch(app) } }
                        } else if !chat.loaded {
                            ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                        } else if items.isEmpty {
                            ListEmptyState(text: empty, systemImage: "bubble.left")
                        }
                        ForEach(rows) { row in
                            rowView(row, last: row == rows.last, busy: busy, active: locked ? nil : active, waiting: locked ? nil : waiting)
                        }
                        if !log.suggestions.isEmpty {
                            SuggestionCards(suggestions: log.suggestions) { await chat.fetch(app) }
                        }
                        if busy && !lastIsSteps {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Working…").font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.top, for: .alignment)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: items.count) { old, new in
                    if old == 0 || new - old > 2 { openAtEnd(proxy) } else { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                }
                .onChange(of: busy) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: chat.loaded) { _, _ in openAtEnd(proxy) }
                .onChange(of: chat.id) { _, _ in openAtEnd(proxy) }
                .onAppear { openAtEnd(proxy) }
            }
            VStack(alignment: .leading, spacing: 8) {
                if let e = chat.error, chat.loaded {
                    ErrorRetry(message: e) { Task { await chat.fetch(app) } }
                }
                if log.state == "blocked" && !busy, let id = chat.id {
                    PermissionCard(session: id, denials: log.denials) { await chat.fetch(app) }
                }
                if session?.asksArchive == true && !chat.archiveAnswered && !busy {
                    ArchiveAskCard(enabled: !locked, answer: answerArchive)
                }
                if let ask {
                    SessionAskCard(ask: ask, enabled: !locked, answer: { send($0, settling: ask) },
                                   dismiss: { dismissQuestion(at: active, ask: ask) })
                }
                if log.queued > 0 { QueuedLine(count: log.queued) }
                if let id = chat.id { LiveChatPanel(target: .session(id)) }
                Composer(placeholder: placeholder, enabled: chat.id != nil, live: chat.id.map { .session($0) },
                         slash: SlashSource(session: chat.id, scope: nil), draft: $draft) { send($0) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .task(id: chat.id) {
            await chat.fetch(app)
            for await (name, data) in app.events.stream() where name == "session.changed" { await chat.changed(data, app) }
        }
        .task(id: app.refresh) { if chat.loaded { await chat.fetch(app) } }
    }

    @ViewBuilder
    private func rowView(_ row: ChatRow, last: Bool, busy: Bool, active: Int?, waiting: Int?) -> some View {
        switch row {
        case .steps(_, let steps):
            StepsRow(items: steps, running: busy && last, open: Binding(get: { openSteps.contains(row.id) },
                                                                         set: { if $0 { openSteps.insert(row.id) } else { openSteps.remove(row.id) } }))
        case .message(let index, let item):
            if item.local {
                Label(item.text, systemImage: "iphone").font(.caption).foregroundStyle(Brand.accent).fixedSize(horizontal: false, vertical: true)
            } else if item.from != nil {
                SenderMessage(item: item)
            } else if item.role == "assistant" && (item.dismissed || index == chat.dismissedAt) {
                DismissedQuestion(text: item.text)
            } else if item.role == "assistant" {
                let answerable = index == active
                VStack(alignment: .leading, spacing: 6) {
                    AssistantMessage(session: chat.id ?? "", index: index, item: item,
                                     answer: answerable ? { send($0) } : nil,
                                     dismiss: index == waiting ? { dismissQuestion(at: index, ask: nil) } : nil)
                    if let id = chat.id {
                        ReplyLinksCard(session: id, reply: index, text: item.text, previewsId: item.previews?.id,
                                       previewTitles: item.previews?.titles ?? [],
                                       options: ReplyParts.trailing(item.text)?.options.map(\.label) ?? [],
                                       canChoose: answerable, choose: { send($0) })
                    }
                }
            } else if item.role == "user" {
                UserMessage(item: item, resend: resend, discard: { chat.discard(key: $0) })
            } else if item.role == "limit" {
                LimitLine(text: item.text)
            } else if item.role == "error" {
                Label(item.text, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Brand.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(item.text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func send(_ text: String, settling ask: SessionAsk? = nil) {
        let asked = ask ?? chat.log.session?.asks
        if let asked { chat.askSettled = asked }
        Task {
            do {
                try await chat.send(text, app: app)
            } catch {
                if asked != nil { chat.askSettled = nil }
                if (error as? RemoteError)?.code == "limited" { giveBack(text) }
                app.notSent(error)
            }
        }
    }

    private func resend(_ key: Int) {
        Task {
            do { try await chat.resend(key: key, app: app) } catch { app.notSent(error) }
        }
    }

    private func giveBack(_ text: String) {
        draft = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : text + "\n" + draft
    }

    private func answerArchive(_ archive: Bool) {
        guard let id = chat.id else { return }
        chat.archiveAnswered = true
        Task {
            do {
                _ = try await app.call("session.archiveAnswer", jsonOf(("id", id), ("archive", archive)))
                if archive { app.done("Archived.") }
                await chat.fetch(app)
            } catch {
                chat.archiveAnswered = false
                app.notSent(error)
            }
        }
    }

    /// A Mac from before dismissing is told in words instead, which settles the question all the same.
    private func dismissQuestion(at index: Int?, ask: SessionAsk?) {
        guard let id = chat.id else { return }
        chat.dismissedAt = index
        if let ask { chat.askSettled = ask }
        Task {
            do {
                if app.hasFeature(MacFeature.dismissQuestion) {
                    try await app.dismissQuestion(session: id)
                    await chat.fetch(app)
                } else {
                    try await chat.send(dismissWords, app: app)
                }
            } catch {
                chat.dismissedAt = nil
                chat.askSettled = nil
                app.notSent(error)
            }
        }
    }
}

extension ChatPane where Header == EmptyView {
    init(chat: ChatModel, placeholder: String = "Message", empty: String = "No messages yet.") {
        self.init(chat: chat, placeholder: placeholder, empty: empty) { _ in EmptyView() }
    }
}

/// One message on its own, as the chat shows it (voice's transcript uses it too).
struct MessageRow: View {
    let item: ChatItem

    var body: some View {
        if item.from != nil {
            SenderMessage(item: item)
        } else {
            switch item.role {
            case "user":
                UserMessage(item: item)
            case "assistant":
                MarkdownWithDiagrams(markdown: item.text, title: "Diagram").textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            case "error":
                Label(item.text, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou).font(.subheadline)
            default:
                Text(item.text).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Where the message box's slash list comes from: a session's skills, or (no session yet) a scope's.
struct SlashSource: Equatable {
    var session: String?
    var scope: String?
}

/// A message box with dictation and send. Typing `/` lists the skills above it, in the layout; picking one puts its
/// command in the box. While a usage limit is reached nothing can be sent: what is typed stays, and a line above the
/// box says until when. While the box is empty its button starts live chat, when there is somewhere to talk to.
struct Composer: View {
    @Environment(AppModel.self) private var app
    var placeholder = "Message"
    var enabled = true
    var live: LiveChatTarget?
    var liveStarted: (String) -> Void = { _ in }
    var slash: SlashSource?
    @Binding var draft: String
    let send: (String) -> Void
    @State private var dictation = Dictation()
    @State private var skills: [SkillInfo]?
    @State private var skillsTick = 0

    var body: some View {
        let lock = app.sendLock
        let query = slash == nil ? nil : SlashSkills.query(draft)
        let matches = query.map { SlashSkills.matches(skills ?? [], $0) } ?? []
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 6) {
            if !matches.isEmpty { slashList(matches) }
            if let lock { LimitLine(text: lock) }
            if dictation.listening {
                Text(dictation.partial.isEmpty ? "Listening…" : dictation.partial).font(.footnote).foregroundStyle(Brand.accent)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(placeholder, text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.roundedBorder)
                Button { dictate() } label: {
                    Image(systemName: dictation.listening ? "stop.circle.fill" : "mic")
                        .foregroundStyle(dictation.listening ? Brand.needsYou : .secondary)
                }
                .accessibilityLabel(dictation.listening ? "Stop dictation" : "Dictate")
                if empty, let live, !dictation.listening {
                    LiveChatButton(target: live, enabled: enabled && lock == nil, started: liveStarted)
                } else {
                    Button {
                        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        draft = ""
                        send(t)
                    } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    .disabled(!enabled || lock != nil || empty)
                    .accessibilityLabel("Send")
                }
            }
        }
        .task(id: "\(query != nil)#\(skillsTick)") {
            guard query != nil, skills == nil, let slash else { return }
            let scope = slash.scope ?? (slash.session == nil ? app.currentScope : nil)
            if let r = try? await app.call("skills.list", jsonOf(("session", slash.session), ("scope", scope))) {
                skills = SkillInfo.list(r)
            }
        }
        .task { for await (name, _) in app.events.stream() where name == "skills.changed" { skills = nil; skillsTick += 1 } }
        .onDisappear { dictation.stop() }
    }

    private func slashList(_ list: [SkillInfo]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(list, id: \.command) { s in
                    Button { draft = SlashSkills.insert(s) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: s.command).font(.subheadline.monospaced()).foregroundStyle(.primary)
                                Spacer(minLength: 8)
                                Text(s.sourceLabel).font(.caption2).foregroundStyle(.secondary)
                            }
                            if !s.description.isEmpty {
                                Text(s.description).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Puts \(s.command) in the message box")
                    Divider()
                }
            }
        }
        .frame(maxHeight: min(232, CGFloat(list.count) * 64))
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func dictate() {
        if dictation.listening { dictation.stop() } else if app.voice.active {
            app.done("End the voice conversation first: both need the microphone.", error: true)
        } else if LiveMeetingRecorder.shared.state.isLive {
            app.done("A meeting is recording on this phone: it has the microphone.", error: true)
        } else {
            Task {
                await dictation.start(locale: .current) { said in
                    draft = [draft.trimmingCharacters(in: .whitespaces), said].filter { !$0.isEmpty }.joined(separator: " ")
                } problem: { app.done($0, error: true) }
            }
        }
    }
}

/// A session's chat: its title (incognito marked), how a usage limit holds it and where its code is, a merged or
/// closed pull request's question, then the messages. The menu has Test's deliveries for a Build session, archive,
/// and Show on the Mac.
struct SessionChatView: View {
    @Environment(AppModel.self) private var app
    let id: String
    let title: String

    var body: some View {
        let chat = app.chats.model(id)
        let shownTitle = chat.log.title ?? title
        ChatPane(chat: chat) { s in
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if s?.incognito == true { Image(systemName: "eye.slash").foregroundStyle(.secondary).accessibilityLabel("Incognito") }
                    Text(shownTitle).font(.headline).fixedSize(horizontal: false, vertical: true)
                }
                if let s {
                    let limit = s.limitText()
                    let landing = s.space == "build" ? s.landing : nil
                    if limit != nil || landing != nil {
                        FlowLayout {
                            if let limit { TintChip(text: limit, foreground: Brand.onWaitingContainer, background: Brand.waitingContainer) }
                            if let landing { TintChip.landing(landing) }
                        }
                    }
                    if let d = landing?.detail, !d.isEmpty {
                        Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if s.space == "build", let o = s.prOutcome {
                        PROutcomeCard(session: id, outcome: o) { SessionArchive.shared.overrides[id] = true }
                    }
                }
            }
        }
        .navigationTitle(shownTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { SessionMenu(id: id, title: shownTitle, session: chat.log.session) }
        }
    }
}

/// Ask Mindmill, from the sparkle button and the home card: a new question in the mode the phone is in.
struct AssistantView: View {
    @Environment(AppModel.self) private var app

    var body: some View { NewSessionView(space: app.mode.rawValue) }
}
