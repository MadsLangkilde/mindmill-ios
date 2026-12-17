import Foundation

/// A card Home can show. The first five are on by default, in this order; the rest are there to switch on.
public enum HomeCard: String, CaseIterable, Sendable, Identifiable {
    case ask, needsYou, working, recent, factories
    case today, facts, builds, usage, pullRequests, reminders, meetings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ask: return "Ask MindWheel"
        case .needsYou: return "Needs you"
        case .working: return "Working now"
        case .recent: return "Recent sessions"
        case .factories: return "Factories"
        case .today: return "Today"
        case .facts: return "Facts to approve"
        case .builds: return "Builds"
        case .usage: return "Usage"
        case .pullRequests: return "Pull requests"
        case .reminders: return "Reminders"
        case .meetings: return "Meetings"
        }
    }

    public var about: String {
        switch self {
        case .ask: return "Write or talk to start a session"
        case .needsYou: return "Questions and reviews that wait for you; hidden when nothing waits"
        case .working: return "Sessions working now"
        case .recent: return "The five sessions you touched last"
        case .factories: return "Each factory in a line: how it runs and what is in it"
        case .today: return "Today's meetings from your calendar"
        case .facts: return "New facts and changes to approve"
        case .builds: return "The latest test build"
        case .usage: return "How full the AI's limits are"
        case .pullRequests: return "Pull requests waiting for your review"
        case .reminders: return "Your open reminders"
        case .meetings: return "Start a meeting on the Mac or record one here"
        }
    }

    public var symbol: String {
        switch self {
        case .ask: return "sparkles"
        case .needsYou: return "exclamationmark.bubble"
        case .working: return "gearshape.2"
        case .recent: return "clock"
        case .factories: return "building.2"
        case .today: return "calendar"
        case .facts: return "lightbulb"
        case .builds: return "testtube.2"
        case .usage: return "gauge.with.dots.needle.50percent"
        case .pullRequests: return "arrow.triangle.pull"
        case .reminders: return "checklist"
        case .meetings: return "person.2"
        }
    }

    public static let defaults: [HomeCard] = [.ask, .needsYou, .working, .recent, .factories]
    /// How many sessions Recent sessions lists.
    public static let recentCount = 5
}

/// Which cards Home shows and in what order, as the user set it; kept on the phone as one line
/// (`ask,needsYou,-today,…`: in order, a leading minus for one that is off).
public struct DashboardConfig: Equatable, Sendable {
    public private(set) var order: [HomeCard]
    public private(set) var on: Set<HomeCard>

    public init(order: [HomeCard], on: Set<HomeCard>) {
        var seen = Set<HomeCard>()
        let given = order.filter { seen.insert($0).inserted }
        self.order = given + HomeCard.allCases.filter { !seen.contains($0) }
        self.on = on
    }

    public static let standard = DashboardConfig(order: HomeCard.allCases, on: Set(HomeCard.defaults))

    /// The cards shown, in order.
    public var cards: [HomeCard] { order.filter(on.contains) }

    public var isStandard: Bool { self == .standard }

    public func isOn(_ c: HomeCard) -> Bool { on.contains(c) }

    public mutating func set(_ c: HomeCard, on value: Bool) {
        if value { on.insert(c) } else { on.remove(c) }
    }

    public mutating func move(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().map { order[$0] }
        var rest = order.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(max(destination - before, 0), rest.count))
        order = rest
    }

    public var serialized: String { isStandard ? "" : order.map { (on.contains($0) ? "" : "-") + $0.rawValue }.joined(separator: ",") }

    /// What `serialized` wrote; empty or unreadable gives the standard Home. Cards it doesn't know are left out, and
    /// cards newer than it come at the end, switched off.
    public static func parse(_ s: String) -> DashboardConfig {
        let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var order: [HomeCard] = []
        var on = Set<HomeCard>()
        for p in parts {
            let off = p.hasPrefix("-")
            guard let c = HomeCard(rawValue: off ? String(p.dropFirst()) : p) else { continue }
            order.append(c)
            if !off { on.insert(c) }
        }
        return order.isEmpty ? .standard : DashboardConfig(order: order, on: on)
    }
}

/// What Home's session cards list, from `sessions.list`.
public enum HomeSessions {
    public static func waiting(_ all: [SessionInfo]) -> [SessionInfo] {
        all.filter { !$0.archived && $0.needsYou }.sorted { $0.updated > $1.updated }
    }

    public static func working(_ all: [SessionInfo]) -> [SessionInfo] {
        all.filter { SessionFilter.working.matches($0) && !$0.needsYou }.sorted { $0.updated > $1.updated }
    }

    /// The last touched sessions that the cards above don't already show.
    public static func recent(_ all: [SessionInfo], count: Int = HomeCard.recentCount, shown: Set<String> = []) -> [SessionInfo] {
        Array(all.filter { !$0.archived && !shown.contains($0.id) && !$0.needsYou && !SessionFilter.working.matches($0) }
            .sorted { $0.updated > $1.updated }.prefix(count))
    }
}

/// A factory on Home in one line: how it runs, and what is in its lanes.
public enum FactoryLine {
    public static func text(_ f: Factory) -> String {
        var parts = [f.statusTitle]
        func add(_ lane: String, _ one: String, _ many: String) {
            if let n = f.lanes[lane], n > 0 { parts.append(n == 1 ? one : "\(n) \(many)") }
        }
        add("working", "1 working", "working")
        let questions = max(f.questions.count, f.lanes["needsYou"] ?? 0)
        if questions > 0 { parts.append(questions == 1 ? "1 needs you" : "\(questions) need you") }
        add("review", "1 in review", "in review")
        add("done", "1 done", "done")
        return parts.joined(separator: " · ")
    }

    public static func needsYou(_ f: Factory) -> Bool { !f.questions.isEmpty || (f.lanes["needsYou"] ?? 0) > 0 }
}
