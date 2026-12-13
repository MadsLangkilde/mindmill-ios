import Foundation

/// New tasks without a session (`work.create`): each non-empty line is a work item in the project's tracker, assigned
/// to the user, optionally queued first in one of the project's factories. Only on Macs with `quickWork`.
public enum QuickWork {
    public enum Kind: String, CaseIterable, Sendable {
        case pbi
        case bug

        public var title: String { self == .bug ? "Bug" : "Task" }
    }

    public static func available(_ features: Set<String>) -> Bool { features.contains(MacFeature.quickWork) }

    /// The tasks in what the user wrote, as the Mac reads it: one per non-empty line, with a list mark (`- `, `- [ ] `,
    /// `* `, `• `, `1. `) dropped.
    public static func titles(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { stripMark($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
    }

    private static func stripMark(_ line: String) -> String {
        var t = line
        for mark in ["- [ ] ", "- ", "* ", "• "] where t.hasPrefix(mark) { t = String(t.dropFirst(mark.count)) }
        if let r = t.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) { t.removeSubrange(r) }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// A description belongs to a single task only.
    public static func takesDescription(_ text: String) -> Bool { titles(text).count == 1 }

    /// "Start it" is offered for a chosen factory that isn't taking work.
    public static func offersStart(factoryStatus: String?) -> Bool {
        guard let factoryStatus else { return false }
        return factoryStatus != "running"
    }

    /// What Create sends. The description goes only with a single task; `start` only with a factory that offers it.
    public static func params(scope: String?, text: String, kind: Kind, description: String = "",
                              factory: (id: String, status: String)? = nil, start: Bool = false) -> JSONObject {
        let titles = titles(text)
        var p = jsonOf(("scope", scope), ("titles", titles), ("kind", kind.rawValue))
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if titles.count == 1, !d.isEmpty { p["description"] = .string(d) }
        if let factory {
            p["factory"] = .string(factory.id)
            if start && offersStart(factoryStatus: factory.status) { p["start"] = .bool(true) }
        }
        return p
    }

    /// Where the form starts: the phone's project, unless the factory it was opened from doesn't work there; then
    /// that factory's first project the Mac has.
    public static func startScope(current: String?, factory: Factory?, scopes: [Scope]) -> String? {
        guard let factory, !Factory.relevant([factory], scope: current, allScopes: scopes).contains(where: { $0.id == factory.id }) else { return current }
        return factory.scopes.first { s in scopes.contains { $0.id == s } } ?? current
    }

    /// The factories tasks in `scope` can be queued in.
    public static func factories(_ all: [Factory], scope: String?, scopes: [Scope]) -> [Factory] {
        Factory.relevant(all, scope: scope, allScopes: scopes)
    }

    /// The chosen factory, while it is still one of `list` (the project changed).
    public static func kept(_ factory: String?, in list: [Factory]) -> String? {
        guard let factory, list.contains(where: { $0.id == factory }) else { return nil }
        return factory
    }

    /// The Create button's title for what is written.
    public static func createTitle(_ text: String, kind: Kind) -> String {
        let n = titles(text).count
        let noun = kind == .bug ? "bug" : "task"
        return n > 1 ? "Create \(n) \(noun)s" : "Create \(noun)"
    }
}

/// What `work.create` answered.
public struct QuickWorkResult: Equatable, Sendable {
    public struct Created: Equatable, Sendable {
        public var id: String?
        public var title: String
    }

    public struct Failed: Equatable, Sendable {
        public var title: String
        public var error: String
    }

    public var created: [Created]
    public var failed: [Failed]
    public var queuedIn: String?
    public var started: Bool
    /// What happened, in the Mac's words, to show as is.
    public var text: String

    /// Nothing was made: the notice is a problem.
    public var isProblem: Bool { created.isEmpty }

    public static func parse(_ o: JSONObject) -> QuickWorkResult {
        let created = o.objects("created").map { Created(id: $0.text("id"), title: $0.string("title") ?? "") }
        let failed = o.objects("failed").map { Failed(title: $0.string("title") ?? "", error: $0.string("error") ?? "") }
        let queuedIn = o.string("queuedIn").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let started = o.bool("started") == true
        let given = (o.string("text") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return QuickWorkResult(created: created, failed: failed, queuedIn: queuedIn, started: started,
                               text: given.isEmpty ? summary(created, failed, queuedIn, started) : given)
    }

    private static func summary(_ created: [Created], _ failed: [Failed], _ queuedIn: String?, _ started: Bool) -> String {
        var parts: [String] = []
        if created.isEmpty {
            parts.append("Nothing was created.")
        } else {
            let ids = created.compactMap(\.id).map { "#\($0)" }
            let what = created.count == 1 ? "1 task" : "\(created.count) tasks"
            parts.append("Created \(what)" + (ids.isEmpty ? "" : " (\(ids.joined(separator: ", ")))") + ".")
        }
        if let queuedIn, !created.isEmpty { parts.append("Queued first in \(queuedIn)" + (started ? ", which is starting." : ".")) }
        for f in failed { parts.append("“\(f.title)” failed: \(f.error)") }
        return parts.joined(separator: " ")
    }
}

/// Putting Up next cards first in a factory (`factory.queue`), shown at once and kept until the board says so too.
public enum FactoryQueue {
    public enum Choice: Equatable, Sendable {
        case queueFirst
        case unqueue

        public var title: String { self == .queueFirst ? "Queue first" : "Unqueue" }
    }

    /// What shows in place of the button while the Mac hasn't answered; `queued` is what was asked for.
    public static func pendingText(queued: Bool) -> String { queued ? "Queuing…" : "Unqueuing…" }

    /// What an Up next card offers; nil for other cards and on Macs without `quickWork`.
    public static func choice(_ card: FactoryBoard.Card, available: Bool) -> Choice? {
        guard available, card.kind == "next" else { return nil }
        return card.queued ? .unqueue : .queueFirst
    }

    public static func params(factory: String, workItem: Int, remove: Bool) -> JSONObject {
        var p = jsonOf(("factory", factory), ("work_items", [String(workItem)]))
        if remove { p["remove"] = .bool(true) }
        return p
    }

    /// The board with the user's queue changes still on their way (`overrides`: work item → queued): queued cards go
    /// first in Up next, in the order they were.
    public static func applying(_ overrides: [Int: Bool], to board: FactoryBoard) -> FactoryBoard {
        var b = board
        for i in b.lanes.indices where b.lanes[i].id == "upNext" {
            var cards = b.lanes[i].cards
            for j in cards.indices { if let q = overrides[cards[j].workItem] { cards[j].queued = q } }
            b.lanes[i].cards = cards.filter(\.queued) + cards.filter { !$0.queued }
        }
        return b
    }

    /// The overrides the board doesn't show yet: those it agrees with, or whose card left Up next, go.
    public static func unsettled(_ overrides: [Int: Bool], board: FactoryBoard) -> [Int: Bool] {
        let upNext = board.lane("upNext")?.cards ?? []
        return overrides.filter { item, queued in
            guard let c = upNext.first(where: { $0.workItem == item }) else { return false }
            return c.queued != queued
        }
    }
}
