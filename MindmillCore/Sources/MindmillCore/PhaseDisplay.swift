import Foundation

/// What a voice conversation shows about where it is. The engines change state faster than reads well (the voice API
/// can go thinking, listening, speaking within a few hundred milliseconds), so a new state must last `holdMs` before
/// it shows, except the ones the user must see at once.
public enum PhaseDisplay {
    public static let holdMs = 250

    public enum Kind: Equatable, Sendable { case idle, starting, listening, thinking, speaking, paused, other }

    /// A phase as `VoiceConversation` or the Mac's `voice.state` words it ("Listening", "thinking"…).
    public static func kind(_ phase: String) -> Kind {
        let p = phase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if p.hasPrefix("listen") { return .listening }
        if p.hasPrefix("think") || p.hasPrefix("sending") || p.hasPrefix("working") { return .thinking }
        if p.hasPrefix("speak") { return .speaking }
        if p.hasPrefix("pause") { return .paused }
        if p.hasPrefix("start") || p.hasPrefix("connect") { return .starting }
        if p.isEmpty || p.hasPrefix("not talking") || p == "idle" { return .idle }
        return .other
    }

    /// Speaking shows at once, and listening when a conversation has just started; every other change waits.
    public static func showsAtOnce(shown: Kind, next: Kind) -> Bool {
        next == .speaking || (next == .listening && (shown == .idle || shown == .starting))
    }

    public static func title(_ kind: Kind, phase: String) -> String {
        switch kind {
        case .idle: return "Not talking"
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .thinking: return "Thinking…"
        case .speaking: return "Speaking"
        case .paused: return "Paused"
        case .other:
            let t = phase.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.prefix(1).uppercased() + t.dropFirst()
        }
    }
}

/// Holds a value back until it has lasted `holdMs`, unless `atOnce` says it shows straight away: the state line of a
/// voice conversation doesn't flicker through states that last a moment.
public struct SteadyValue<T: Equatable> {
    public private(set) var shown: T
    private var pending: T?
    private var since: Int64 = 0
    private let holdMs: Int64
    private let atOnce: (T, T) -> Bool

    public init(_ initial: T, holdMs: Int = PhaseDisplay.holdMs, atOnce: @escaping (T, T) -> Bool = { _, _ in false }) {
        shown = initial
        self.holdMs = Int64(holdMs)
        self.atOnce = atOnce
    }

    /// The value now is `value` at `now` (ms); true when what shows changed.
    @discardableResult
    public mutating func update(_ value: T, now: Int64) -> Bool {
        if value == shown { pending = nil; return false }
        if atOnce(shown, value) {
            shown = value
            pending = nil
            return true
        }
        if pending != value {
            pending = value
            since = now
        }
        return tick(now: now)
    }

    /// Time passed: shows what has waited long enough; true when what shows changed.
    @discardableResult
    public mutating func tick(now: Int64) -> Bool {
        guard let p = pending, now - since >= holdMs else { return false }
        shown = p
        pending = nil
        return true
    }

    /// How long until the value waiting shows, if one waits.
    public func due(now: Int64) -> Int64? {
        pending == nil ? nil : max(0, holdMs - (now - since))
    }
}
