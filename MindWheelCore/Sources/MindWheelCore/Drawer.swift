import Foundation

/// What the navigation drawer holds for a mode, worked out without UI.
public enum DrawerModel {
    /// Shown elsewhere in the drawer: its own sessions part, and the Project picker.
    static let ownParts: Set<String> = ["sessions", "project", "projects", "more"]

    /// The mode's sections from `app.structure`, in the user's order, then More. With `meetingNotes` (the Mac has
    /// them), Meeting notes follows Meetings under the same heading, unless the Mac lists it itself.
    public static func destinations(_ sections: [NavSection], meetingNotes: Bool = false) -> [NavSection] {
        let shown = sections.filter { !ownParts.contains($0.id) }
        var withNotes = shown
        if meetingNotes, let at = shown.firstIndex(where: { $0.id == "meetings" }), !shown.contains(where: { $0.id == "meetingNotes" }) {
            withNotes.insert(NavSection(id: "meetingNotes", title: "Meeting notes", icon: "note.text", group: shown[at].group), at: at + 1)
        }
        return withNotes + [NavSection(id: "more", title: "More", icon: "ellipsis")]
    }

    /// The mode's sessions for the drawer: every one that needs the user first (newest first), then the `recent` most
    /// recently touched others. Archived ones stay out, and so do Build's overview session and its questions from
    /// Ask MindWheel unless they need the user: the work is what Build lists here.
    public static func sessions(_ all: [SessionInfo], mode: Mode, recent: Int = 8) -> [SessionInfo] {
        let mine = all.filter { inDrawer($0, mode) }.sorted { $0.updated > $1.updated }
        return mine.filter(\.needsYou) + mine.filter { !$0.needsYou }.prefix(recent)
    }

    /// A row's badge: how many things in it wait for the user, counted the way its screen lists them, so opening it
    /// shows exactly those. The Mac's other counts are totals, not things that wait, so they get none. `inbox` is
    /// the Inbox screen's own list size: everything in the inbox waits to be sorted.
    public static func badge(_ s: NavSection, mode: Mode, inbox: Int? = nil) -> Int {
        switch s.id {
        case "sessions", "factories": return s.needsYou
        case "overview", "myWork": return mode == .build ? s.needsYou : 0
        case "inbox": return mode == .plan ? (inbox ?? 0) : 0
        default: return 0
        }
    }

    /// What the Plan | Build switch shows for `mode`: its rows' badges together, sessions that wait included.
    public static func modeBadge(_ sections: [NavSection], mode: Mode, inbox: Int? = nil) -> Int {
        var seen = Set<String>()
        return sections.filter { seen.insert($0.id).inserted }.reduce(0) { $0 + badge($1, mode: mode, inbox: inbox) }
    }

    /// The drawer's main places, always at the top: Home, Sessions, Factories, Testing.
    public static let mainIds = ["home", "sessions", "factories", "testing"]

    /// How many sessions the drawer lists.
    public static let listed = 6

    /// The drawer's sessions: those that need the user first, then those working, then the most recently touched,
    /// `limit` in all, from both modes. Archived ones stay out, and so do Build's overview session and questions from
    /// Ask MindWheel unless they need the user.
    public static func drawerSessions(_ all: [SessionInfo], limit: Int = DrawerModel.listed) -> [SessionInfo] {
        let mine = all.filter { !$0.archived && ($0.needsYou || ($0.role != "overseer" && !$0.ask)) }.sorted { $0.updated > $1.updated }
        let working = mine.filter { !$0.needsYou && ($0.busy || $0.state == "working") }
        let ids = Set(working.map(\.id))
        let rest = mine.filter { !$0.needsYou && !ids.contains($0.id) }
        return Array((mine.filter(\.needsYou) + working + rest).prefix(limit))
    }

    /// A drawer session's one line: why it needs the user, that it works, or when it was last touched.
    public static func stateLine(_ s: SessionInfo, now: Date = Date()) -> String {
        let st = status(s)
        if !st.isEmpty { return st }
        return s.updatedDate.map { MessageTimes.label($0, now: now) } ?? SessionGroups.stateTitle(s.state.isEmpty ? "idle" : s.state)
    }

    /// The quiet More group: every other place in both modes' sidebars, Plan's first, each once, with the mode it
    /// opens in; the main places and the parts the drawer shows itself stay out.
    public static func more(plan: [NavSection], build: [NavSection], meetingNotes: Bool = false) -> [(section: NavSection, mode: Mode)] {
        let skip = Set(mainIds + ["test", "overview", "myWork"]).union(ownParts)
        var seen = Set<String>()
        func alias(_ id: String) -> String { id == "prs" ? "pullRequests" : id }
        var out: [(NavSection, Mode)] = []
        for (list, mode) in [(plan, Mode.plan), (build, Mode.build)] {
            for s in destinations(list, meetingNotes: meetingNotes) where !skip.contains(s.id) && seen.insert(alias(s.id)).inserted {
                out.append((s, mode))
            }
        }
        if let overview = build.first(where: { $0.id == "overview" || $0.id == "myWork" }) { out.append((overview, .build)) }
        return out
    }

    /// A badge's text: the count, or 99+.
    public static func badgeText(_ n: Int) -> String { n > 99 ? "99+" : "\(n)" }

    static func inDrawer(_ s: SessionInfo, _ mode: Mode) -> Bool {
        guard !s.archived else { return false }
        switch mode {
        case .build: return s.space == "build" && (s.needsYou || (s.role != "overseer" && !s.ask))
        case .plan: return s.space != "build"
        }
    }

    /// The status line under a session in the drawer: why it needs the user (and which factory), or that it works.
    public static func status(_ s: SessionInfo) -> String {
        if s.needsYou {
            let why = s.waitsFor ?? SessionGroups.stateTitle(s.state.isEmpty ? "waiting" : s.state)
            return [why, s.factoryName].compactMap { $0 }.joined(separator: " · ")
        }
        if s.busy || s.state == "working" { return "Working" }
        if s.canBeArchived { return "Can be archived" }
        return ""
    }
}

/// Only the sessions a dashboard tile counted.
public enum SessionFilter: String, CaseIterable, Sendable {
    case needsYou
    case working

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .needsYou: return "Need you"
        case .working: return "Working now"
        }
    }

    public var empty: String {
        switch self {
        case .needsYou: return "Nothing needs you right now."
        case .working: return "Nothing is working right now."
        }
    }

    /// Working now is the work: a question from Ask MindWheel that is answering doesn't count.
    public func matches(_ s: SessionInfo) -> Bool {
        guard !s.archived else { return false }
        switch self {
        case .needsYou: return s.needsYou
        case .working: return !s.ask && (s.busy || s.state == "working")
        }
    }

    public func pick(_ all: [SessionInfo], space: Mode) -> [SessionInfo] {
        all.filter { ($0.space == "build") == (space == .build) && matches($0) }
    }

    public static func of(_ id: String?) -> SessionFilter? { id.flatMap(SessionFilter.init(rawValue:)) }
}

/// A fact waiting for the user's yes or no, from `facts.pending`: a new one (`isChange` false), or a change to the
/// fact `updates` (titled `updatesTitle`).
public struct PendingFact: Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var scope: String
    public var isChange: Bool
    public var text: String?
    public var reason: String?
    public var question: String?
    public var updates: String?
    public var updatesTitle: String?
    public var proposedBy: String?

    public init(id: String, title: String, scope: String = "", isChange: Bool = false, text: String? = nil, reason: String? = nil,
                question: String? = nil, updates: String? = nil, updatesTitle: String? = nil, proposedBy: String? = nil) {
        self.id = id
        self.title = title
        self.scope = scope
        self.isChange = isChange
        self.text = text
        self.reason = reason
        self.question = question
        self.updates = updates
        self.updatesTitle = updatesTitle
        self.proposedBy = proposedBy
    }

    public static func parse(_ o: JSONObject) -> PendingFact? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        func s(_ k: String) -> String? { o.string(k).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        return PendingFact(id: id, title: s("title") ?? "Untitled fact", scope: s("scope") ?? "", isChange: o.string("kind") == "change",
                           text: s("text"), reason: s("reason"), question: s("question"),
                           updates: o.text("updates").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                           updatesTitle: s("updatesTitle"), proposedBy: s("proposedBy"))
    }
}

/// `facts.pending`'s answer; `supported` is false on a Mac older than it, which has only `facts.proposed` per scope.
public struct PendingFacts: Equatable, Sendable {
    public var supported: Bool
    public var entries: [PendingFact]

    public init(supported: Bool, entries: [PendingFact]) {
        self.supported = supported
        self.entries = entries
    }

    public static let missing = PendingFacts(supported: false, entries: [])

    public static func parse(_ o: JSONObject) -> PendingFacts { PendingFacts(supported: true, entries: o.objects("entries").compactMap(PendingFact.parse)) }

    /// The entries by scope, in `order` (the Mac's scopes), then scopes it doesn't list, then those without one.
    public func byScope(_ order: [String]) -> [(scope: String, facts: [PendingFact])] {
        var keys: [String] = order.filter { k in entries.contains { $0.scope == k } }
        for e in entries where !e.scope.isEmpty && !keys.contains(e.scope) { keys.append(e.scope) }
        if entries.contains(where: { $0.scope.isEmpty }) { keys.append("") }
        return keys.map { k in (k, entries.filter { $0.scope == k }) }
    }

    public static func load(_ call: (String, JSONObject) async throws -> JSONObject) async throws -> PendingFacts {
        do {
            return parse(try await call("facts.pending", JSONObject()))
        } catch let e as RemoteError where e.isUnknownMethod {
            return missing
        }
    }

    /// `facts.decide`: what the Mac says it did, or a sentence of the phone's own when it says nothing.
    public static func decide(_ fact: PendingFact, approve: Bool, _ call: (String, JSONObject) async throws -> JSONObject) async throws -> String {
        let r = try await call("facts.decide", jsonOf(("id", fact.id), ("decision", approve ? "approve" : "decline")))
        let m = r.string("message")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return m.isEmpty ? doneText(fact, approve: approve) : m
    }

    public static func doneText(_ fact: PendingFact, approve: Bool) -> String {
        switch (fact.isChange, approve) {
        case (true, true): return "Updated “\(fact.updatesTitle ?? fact.title)”."
        case (true, false): return "Kept “\(fact.updatesTitle ?? fact.title)” as it is."
        case (false, true): return "Added “\(fact.title)”."
        case (false, false): return "Declined “\(fact.title)”."
        }
    }
}
