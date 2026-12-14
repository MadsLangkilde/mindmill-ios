import Foundation

/// Where the user is, in both modes. Pure: every change is a mutation of a value, so the rules are tested without UI.
///
/// Each place picked in the drawer keeps its own stack (`path`, the screens opened on top of its root); Plan and Build
/// each keep theirs. The first place of a mode is its start (Home in Plan, Overview in Build) and is never removed.
///
/// Back rules, in order:
/// 1. Pop the current place's stack.
/// 2. At a place's root that isn't the mode's start, go to the start (as it was left).
/// 3. Right after a Plan/Build switch, from the start, go back to the mode switched from, once.
/// 4. Otherwise there is nothing to go back to.
public struct NavState: Equatable, Sendable {
    public struct Place: Equatable, Sendable {
        public var root: Route
        public var path: [Route]

        public init(root: Route, path: [Route] = []) {
            self.root = root
            self.path = path
        }

        public var top: Route { path.last ?? root }
    }

    public struct ModeNav: Equatable, Sendable {
        public var places: [Place]
        public var current: Int
    }

    public private(set) var mode: Mode
    private var modes: [Mode: ModeNav]
    /// The mode the user just switched from, for rule 3; any other move forgets it.
    private var switchedFrom: Mode?

    public init(mode: Mode) {
        self.mode = mode
        modes = Dictionary(uniqueKeysWithValues: Mode.allCases.map { ($0, ModeNav(places: [Place(root: NavState.start(of: $0))], current: 0)) })
    }

    public static func start(of mode: Mode) -> Route { mode == .plan ? .home : .myWork }

    private var nav: ModeNav {
        get { modes[mode]! }
        set { modes[mode] = newValue }
    }

    public var place: Place { nav.places[nav.current] }
    public var top: Route { place.top }
    /// Deeper than a place's root: the navigation button is a back arrow.
    public var canGoUp: Bool { !place.path.isEmpty }
    /// On the mode's start place.
    public var atStart: Bool { nav.current == 0 }

    /// Opens a screen on top of the current place. The same screen twice in a row is one.
    public mutating func go(_ r: Route) {
        switchedFrom = nil
        guard r != top else { return }
        nav.places[nav.current].path.append(r)
    }

    /// Opens a screen in place of the one on top (a place's root stays).
    public mutating func replace(_ r: Route) {
        switchedFrom = nil
        var p = place.path
        if !p.isEmpty { p.removeLast() }
        p.append(r)
        nav.places[nav.current].path = p
    }

    /// Opening from the drawer: a session or a new one takes the place of the one on screen instead of piling up.
    public mutating func openFromDrawer(_ r: Route) {
        switch top {
        case .sessionChat, .newSession: replace(r)
        default: go(r)
        }
    }

    /// Picks a place: the one you're in goes back to its root; another opens as it was left.
    public mutating func select(_ root: Route) {
        switchedFrom = nil
        if place.root == root {
            nav.places[nav.current].path = []
            return
        }
        if let i = nav.places.firstIndex(where: { $0.root == root }) {
            nav.current = i
        } else {
            nav.places.append(Place(root: root))
            nav.current = nav.places.count - 1
        }
    }

    /// What the stack shows after the system changed it (a swipe back).
    public mutating func setPath(_ path: [Route]) {
        if path != place.path { switchedFrom = nil }
        nav.places[nav.current].path = path
    }

    public mutating func switchMode(_ m: Mode) {
        guard m != mode else { return }
        let from = mode
        mode = m
        switchedFrom = from
    }

    /// One step back by the rules above; false when there is nothing to go back to.
    @discardableResult
    public mutating func back() -> Bool {
        if !place.path.isEmpty {
            switchedFrom = nil
            nav.places[nav.current].path.removeLast()
            return true
        }
        if nav.current != 0 {
            switchedFrom = nil
            nav.current = 0
            return true
        }
        if let from = switchedFrom {
            switchedFrom = nil
            mode = from
            return true
        }
        return false
    }

    /// Everything starts over (another Mac, another instance): only each mode's start, at its root.
    public mutating func restart() {
        self = NavState(mode: mode)
    }

    /// The screens back leads through, the one on top last: the mode switched from (once), the mode's start, then
    /// the current place.
    public var history: [Route] {
        func of(_ m: Mode) -> [Route] {
            let n = modes[m]!
            let start = n.places[0]
            let here = n.current == 0 ? [] : [n.places[n.current]]
            return ([start] + here).flatMap { [$0.root] + $0.path }
        }
        return (switchedFrom.map(of) ?? []) + of(mode)
    }

    /// Whether live voice may keep talking: its session (`talking`) is still on the way back, or New Session is on top
    /// while it is starting there. Without either, it talks nowhere the user can see.
    public func keepsLive(talking: String?, startingNew: Bool) -> Bool {
        let onNew: Bool = { if case .newSession = top { return true }; return false }()
        if let talking {
            return onNew || history.contains { if case .sessionChat(let id, _) = $0 { return id == talking }; return false }
        }
        return startingNew ? onNew : true
    }
}

/// A screen that asks before the user leaves it. `ask` gets what leaving does, to run once the user has answered, and
/// says whether it asks; false lets the user leave at once.
public struct LeaveGuard: Identifiable {
    public let id = UUID()
    public let ask: (@escaping () -> Void) -> Bool

    public init(ask: @escaping (@escaping () -> Void) -> Bool) { self.ask = ask }
}

/// Holds the guard of the screen on top, if it has one: back, the drawer and Plan | Build go through it.
public final class LeaveGate {
    public private(set) var held: LeaveGuard?

    public init() {}

    public func hold(_ g: LeaveGuard) { held = g }

    public func release(_ g: LeaveGuard) { if held?.id == g.id { held = nil } }

    /// Does `move` now, or once the guard's question is answered.
    public func leave(_ move: @escaping () -> Void) {
        guard let g = held, g.ask({ [weak self] in
            self?.held = nil
            move()
        }) else { return move() }
    }
}

public extension Route {
    /// Where a new session starts when the user asks from this screen: on one of the Mac's factories, a Build
    /// session about it; elsewhere, one in `mode`, a question from Ask MindWheel with `ask` or a work session without.
    func newSessionFrom(mode: Mode, ask: Bool = true) -> Route {
        switch self {
        case .factoryBoard(let id, let name), .factorySharing(let id, let name):
            return .newSession(space: "build", ask: true, factory: id, factoryName: name)
        case .factoryItem(let factory, _, _):
            return .newSession(space: "build", ask: true, factory: factory)
        case .factoryEditor(let id?, false):
            return .newSession(space: "build", ask: true, factory: id)
        default:
            return .newSession(space: mode.rawValue, ask: ask)
        }
    }
}
