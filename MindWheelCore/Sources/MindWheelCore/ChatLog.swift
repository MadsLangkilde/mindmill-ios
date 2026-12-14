import Foundation

/// Who sent a message that is neither the user's nor Claude's (`from{name, kind}`): another session, the overview,
/// MindWheel itself, a factory, live voice, the command line, or a person the user shares a factory with. A kind the
/// phone doesn't know yet is drawn as a session.
public struct Sender: Equatable, Sendable, Hashable {
    public var name: String
    public var kind: String

    public init(name: String, kind: String) {
        self.name = name
        self.kind = kind
    }

    public static func parse(_ o: JSONObject?) -> Sender? {
        guard let name = o.string("name")?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return Sender(name: name, kind: o.string("kind") ?? "")
    }

    /// The sender and the message of a line from a Mac that doesn't send `from`: `✉ <label>\n<text>`, the older
    /// `✉ <label>: <text>`, or `[From <label>]` as Claude reads it. Nil for anything else, and for the user's own words
    /// passed on through a lead (`[From you, …]`).
    public static func split(_ text: String) -> (label: String, text: String)? {
        if text.hasPrefix("[From ") {
            guard let close = text.firstIndex(of: "]") else { return nil }
            let label = String(text[text.index(text.startIndex, offsetBy: 6)..<close])
            if label.isEmpty || label.lowercased().hasPrefix("you") { return nil }
            return (label, String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard text.hasPrefix("✉ ") else { return nil }
        let rest = String(text.dropFirst(2))
        if let nl = rest.firstIndex(of: "\n") { return (String(rest[..<nl]), String(rest[rest.index(after: nl)...])) }
        if let r = rest.range(of: "(lead): ") { return (String(rest[..<r.lowerBound]) + "(lead)", String(rest[r.upperBound...])) }
        if let r = rest.range(of: ": ") { return (String(rest[..<r.lowerBound]), String(rest[r.upperBound...])) }
        return (rest, "")
    }

    /// The Mac app as a sender; sessions logged before the rename keep the old name.
    static let appLabels: Set<String> = ["the MindWheel app", "the Mindmill app"]

    /// The label of an old sender line as the Mac names it: "Overview", "MindWheel", "Session “Login” (lead)".
    public static func name(_ label: String) -> String {
        if label == "the overview session" { return "Overview" }
        if appLabels.contains(label) { return "MindWheel" }
        if label == "the command line" { return "The command line" }
        if label.hasSuffix(" (lead)") { return "Session “\(label.dropLast(7))” (lead)" }
        if label.hasPrefix("the ") { return label.prefix(1).uppercased() + label.dropFirst() }
        return "Session “\(label)”"
    }

    public static func kind(_ label: String) -> String {
        let l = label.lowercased()
        if label == "the overview session" { return "overview" }
        if appLabels.contains(label) { return "app" }
        if label == "the command line" { return "cli" }
        if l.hasPrefix("the ") && l.contains("factory") { return "factory" }
        if l.hasPrefix("the ") && l.contains("voice") { return "voice" }
        return "session"
    }

    public static func of(_ label: String) -> Sender { Sender(name: name(label), kind: kind(label)) }
}

/// Previews the Mac attached to a reply that asks the user to choose (`previews` on a `session.get` item): a
/// slideshow served as the preview `id`'s `index.html` through `preview.get`, one slide per title.
public struct ChatPreviews: Equatable, Sendable, Hashable {
    public var id: String
    public var titles: [String]

    public init(id: String, titles: [String]) {
        self.id = id
        self.titles = titles
    }

    /// What the button that opens them says.
    public var heading: String { ChatPreviews.heading(titles.count) }

    public static func heading(_ count: Int) -> String {
        count == 0 ? "Review the options" : count == 1 ? "Review 1 option" : "Review \(count) options"
    }

    public static func parse(_ o: JSONObject?) -> ChatPreviews? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ChatPreviews(id: id, titles: o.strings("titles").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }
}

/// One message of a session. `from` says who sent it when that wasn't the user or Claude, and `body` is the message
/// without the sender line older Macs start `text` with. `spoken` was said out loud. `local` is the phone's own (what
/// live chat said besides Claude's replies) and never reaches the Mac. A `pending` message is on its way; a `failed`
/// one didn't get there and can be sent again by its `key`.
public struct ChatItem: Equatable, Sendable, Identifiable {
    public var id: Int
    public var role: String
    public var text: String
    public var pending: Bool
    public var from: Sender?
    public var body: String
    public var spoken: Bool
    public var local: Bool
    public var failed: Bool
    public var key: Int?
    public var previews: ChatPreviews?
    /// When it was sent or arrived (ISO 8601), when the Mac kept it.
    public var at: String?
    /// A question the user dismissed: shown small and greyed out.
    public var dismissed = false

    public init(id: Int, role: String, text: String, pending: Bool = false, from: Sender? = nil, body: String? = nil, spoken: Bool = false,
                local: Bool = false, failed: Bool = false, key: Int? = nil, previews: ChatPreviews? = nil, at: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.pending = pending
        self.from = from
        self.body = body ?? text
        self.spoken = spoken
        self.local = local
        self.failed = failed
        self.key = key
        self.previews = previews
        self.at = at
    }

    public static func parse(_ o: JSONObject, id: Int = 0) -> ChatItem {
        let role = o.string("role") ?? "status"
        let text = o.string("text") ?? ""
        let sent = Sender.parse(o.obj("from"))
        let line = (sent != nil || role == "user") ? Sender.split(text) : nil
        var item = ChatItem(id: id, role: role, text: text, from: sent ?? line.map { Sender.of($0.label) }, body: o.string("body") ?? line?.text ?? text,
                            spoken: o.bool("spoken") == true, previews: ChatPreviews.parse(o.obj("previews")), at: o.string("at"))
        item.dismissed = o.bool("dismissed") == true
        return item
    }

    /// When it was sent, as a date; nil for items from before times were kept.
    public var date: Date? {
        guard let at, !at.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: at) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: at)
    }
}

/// A session's messages as the phone has them, kept in step with `session.get` and `since`. When the Mac's count goes
/// down (the session was cleared or replaced) it starts over. Messages the user just sent show at once and give way
/// to the Mac's copy when it arrives; one that failed stays, marked, until it is sent again or removed. The phone's
/// own notes sit after what was there when they were added.
public struct ChatLog: Equatable, Sendable {
    private struct Pending: Equatable, Sendable {
        var key: Int
        var text: String
        var spoken: Bool
        var failed = false
        /// What goes to the Mac when it differs from what the chat shows (`text` is then `session.send`'s `display`).
        var message: String?
    }

    /// After the first `count` confirmed messages, or right after the pending message `after`.
    private struct Note: Equatable, Sendable {
        var text: String
        var count: Int
        var after: Int?
    }

    private var confirmed: [ChatItem] = []
    private var pending: [Pending] = []
    private var notes: [Note] = []
    private var keys = 0

    public private(set) var busy = false
    public private(set) var title: String?
    public private(set) var state = ""
    public private(set) var scope: String?
    public private(set) var space = ""
    /// Messages that wait for the turn running now (`session.queued`); 0 from older Macs.
    public private(set) var queued = 0
    /// The session as `sessions.list` lists it, from the last answer.
    public private(set) var session: SessionInfo?
    /// What Claude was refused in its last turn (`state` blocked), when the Mac says.
    public private(set) var denials: [String] = []
    /// What the session suggests adding to the knowledge base, waiting for the user.
    public private(set) var suggestions: [Suggestion] = []
    /// A question from Ask MindWheel: where it most likely belongs if kept (`plan`/`build`); nil from older Macs.
    public private(set) var fileGuess: String?

    public init() {}

    public var items: [ChatItem] {
        var out: [ChatItem] = []
        func add(_ i: ChatItem) {
            var c = i
            c.id = out.count
            out.append(c)
        }
        let placed = Dictionary(grouping: notes.filter { $0.after == nil }, by: { min($0.count, confirmed.count) })
        for i in 0...confirmed.count {
            placed[i]?.forEach { add(note($0)) }
            if i < confirmed.count { add(confirmed[i]) }
        }
        for p in pending {
            add(ChatItem(id: 0, role: "user", text: p.text, pending: true, spoken: p.spoken, failed: p.failed, key: p.key))
            notes.filter { $0.after == p.key }.forEach { add(note($0)) }
        }
        return out
    }

    /// What the Mac has, without what the phone shows besides.
    public var confirmedItems: [ChatItem] { confirmed }

    private func note(_ n: Note) -> ChatItem { ChatItem(id: 0, role: "status", text: n.text, local: true) }

    /// What to pass as `since` next.
    public var since: Int { confirmed.count }

    /// Applies a `session.get` answer asked with `since` = `askedSince`. True when the Mac has fewer messages than that
    /// (the session was cleared): fetch again with `since` 0.
    public mutating func apply(_ result: JSONObject, askedSince: Int) -> Bool {
        let total = result.int("count")
        if let s = result.obj("session") {
            session = SessionInfo.parse(s)
            busy = s.bool("busy") == true
            if let t = s.string("title") { title = t }
            state = s.string("state") ?? ""
            scope = s.string("scope")
            space = s.string("space") ?? ""
            queued = max(0, s.int("queued") ?? 0)
        }
        denials = result.strings("denials")
        suggestions = Suggestion.list(result)
        fileGuess = result.string("fileGuess")
        if askedSince > 0, let total, total < askedSince { return true }
        let kept = askedSince == 0 ? [] : Array(confirmed.prefix(askedSince))
        let fresh = result.objects("items").enumerated().map { ChatItem.parse($0.element, id: kept.count + $0.offset) }
        confirmed = kept + fresh
        var left = pending
        for (k, item) in fresh.enumerated() where item.role == "user" && item.from == nil {
            let body = item.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let i = left.firstIndex(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == body }) else { continue }
            let p = left.remove(at: i)
            notes = notes.map { $0.after == p.key ? Note(text: $0.text, count: kept.count + k + 1) : $0 }
        }
        pending = left
        return false
    }

    /// `session.changed` says how many there are: is a fetch needed?
    public func isBehind(count: Int?) -> Bool { count == nil || count != confirmed.count }

    /// A message on its way, shown at once; the key it is known by until the Mac's copy arrives. With `display`, the
    /// chat shows that (as the Mac will) while `text` is what is sent.
    @discardableResult
    public mutating func addPending(_ text: String, display: String? = nil, spoken: Bool = false) -> Int {
        keys += 1
        pending.append(Pending(key: keys, text: display ?? text, spoken: spoken, message: display == nil ? nil : text))
        return keys
    }

    public mutating func dropPending(_ text: String) {
        if let p = pending.last(where: { $0.text == text }) { dropPending(key: p.key) }
    }

    public mutating func dropPending(key: Int) {
        guard pending.contains(where: { $0.key == key }) else { return }
        pending.removeAll { $0.key == key }
        let count = confirmed.count
        notes = notes.map { $0.after == key ? Note(text: $0.text, count: count) : $0 }
    }

    public mutating func failPending(key: Int) {
        pending = pending.map { var p = $0; if p.key == key { p.failed = true }; return p }
    }

    /// A failed message goes again: its text, what the chat shows for it (nil: the text), and whether it was said, or
    /// nil when it is gone.
    public mutating func retryPending(key: Int) -> (text: String, display: String?, spoken: Bool)? {
        guard let p = pending.first(where: { $0.key == key }) else { return nil }
        pending = pending.map { var q = $0; if q.key == key { q.failed = false }; return q }
        return (p.message ?? p.text, p.message == nil ? nil : p.text, p.spoken)
    }

    /// Something the phone said or noticed, shown after everything there now.
    public mutating func note(_ text: String) {
        notes.append(Note(text: text, count: confirmed.count, after: pending.last?.key))
    }

    public mutating func reset() { self = ChatLog() }
}
