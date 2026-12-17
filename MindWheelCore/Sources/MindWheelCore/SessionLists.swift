import Foundation

/// A software factory in Build's session list, with the sessions started about it.
public struct FactoryGroup: Equatable, Sendable, Identifiable {
    public var factory: Factory
    public var rows: [SessionRow]
    public var id: String { factory.id }
    public var needsYou: Int { rows.filter { $0.session.needsYou }.count }

    public init(factory: Factory, rows: [SessionRow]) {
        self.factory = factory
        self.rows = rows
    }
}

public extension SessionGroups {
    /// Only the sessions of `space` that `filter` picks, as a dashboard tile counts them: the overview session first
    /// when it is one of them, then by scope as `build` groups them, helpers under their lead. Nothing is folded away
    /// or moved under a factory, so every session the tile counts is listed.
    static func filtered(_ all: [SessionInfo], filter: SessionFilter, space: Mode, scopes: [(id: String, title: String)],
                         now: TimeInterval = Date().timeIntervalSince1970) -> GroupedSessions {
        let picked = filter.pick(all, space: space)
        if space == .plan {
            let p = plan(picked, now: now)
            let older = p.older.isEmpty ? [] : [SessionGroup(id: "older", title: "Older", rows: p.older.map { SessionRow(session: $0) })]
            return GroupedSessions(groups: p.groups + older, archived: [])
        }
        let overview = picked.filter { $0.role == "overseer" }
        let rest = build(picked.filter { $0.role != "overseer" }, scopes: scopes)
        let first = overview.isEmpty ? [] : [SessionGroup(id: "overview", title: "Overview", rows: overview.map { SessionRow(session: $0) })]
        return GroupedSessions(groups: first + rest.groups, archived: [])
    }

    /// The row's quiet line: its state when it isn't plain, the factory it comes from, where it started, when, and how
    /// many messages.
    static func subtitle(_ s: SessionInfo, updated: String) -> String {
        let state = (s.needsYou || s.canBeArchived || ["working", "idle"].contains(s.state) || s.state.isEmpty) ? "" : stateTitle(s.state)
        return [state, s.factoryText.map { "Factory: \($0)" } ?? "", originTitle(s.origin) ?? "", updated, s.count > 0 ? "\(s.count) messages" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public extension RestoreOutcome {
    /// Where a linked conversation lives once it's back, in a sentence: it opens there, not as a session.
    static func linkHome(_ s: SessionInfo) -> String {
        let place = s.linkScreen ?? String(s.id.hasPrefix("link:") ? s.id.dropFirst(5) : Substring(s.id)).components(separatedBy: ":").first ?? ""
        switch place {
        case "meeting": return "It lives with its meeting."
        case "goals": return "It lives with your goals."
        case "ask": return "It lives in Ask on the Mac."
        default: return "It lives in its own place on the Mac."
        }
    }
}

/// What a new session is, by where it was asked for: Plan makes an assistant session; from a factory's screen a Build
/// session about that factory, in its scope; `ask` keeps a question apart from the work.
public struct NewSessionSpec: Equatable, Sendable {
    public var space: String
    public var assistant: Bool
    public var ask: Bool
    public var incognito: Bool
    public var factory: String?

    public init(mode: String, ask: Bool, factory: String?, incognito: Bool) {
        space = factory != nil ? "build" : mode
        assistant = mode == "plan" && factory == nil
        self.ask = ask && factory == nil
        self.incognito = incognito
        self.factory = factory
    }

    /// `session.new`'s params, with the first `message` when there is one (live chat leaves it out).
    public func params(message: String?, scope: String?) -> JSONObject {
        jsonOf(("space", space), ("scope", factory != nil ? nil : scope), ("message", message), ("assistant", assistant ? true : nil),
               ("ask", ask ? true : nil), ("incognito", incognito ? true : nil), ("factory", factory))
    }
}
