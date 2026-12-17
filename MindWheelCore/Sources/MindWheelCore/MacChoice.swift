import Foundation

/// Which MindWheel (paired Mac) the phone connects to at launch: with one, that one; with several, the user picks,
/// with the last one used picked already, unless they asked to remember a choice and it can still be reached.
public enum MacChoice {
    public enum Launch: Equatable, Sendable {
        /// Nothing is paired: the pairing screen.
        case pair
        /// Connect to this one without asking.
        case connect(String)
        /// Ask "Which MindWheel?", with this one picked.
        case ask(preselected: String)
    }

    /// The decision at launch.
    public static func launch(_ pairings: Pairings, remember: Bool, remembered: String?) -> Launch {
        guard let first = pairings.macs.first else { return .pair }
        if pairings.macs.count == 1 { return .connect(first.fingerprint) }
        if remember, let r = remembered, let m = pairings.find(r) { return .connect(m.fingerprint) }
        return .ask(preselected: preselected(pairings) ?? first.fingerprint)
    }

    /// The one to pick already: the last used, else the active one.
    public static func preselected(_ pairings: Pairings) -> String? {
        let used = pairings.macs.filter { ($0.lastUsed ?? 0) > 0 }.max { ($0.lastUsed ?? 0) < ($1.lastUsed ?? 0) }
        return (used ?? pairings.active)?.fingerprint
    }

    /// The paired Macs, most recently used first (never used ones after, in the order they were paired).
    public static func ordered(_ pairings: Pairings) -> [StoredPairing] {
        pairings.macs.enumerated().sorted { a, b in
            let x = a.element.lastUsed ?? 0, y = b.element.lastUsed ?? 0
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }

    /// A remembered choice was connected to without asking: when it turns out it can't be reached before it ever
    /// connected this launch, the picker comes up after all (with several paired).
    public static func fallsBack(_ state: ConnectionState, connectedOnce: Bool, pairedCount: Int) -> Bool {
        guard !connectedOnce, pairedCount > 1 else { return false }
        switch state {
        case .unreachable, .macClosed: return true
        case let .reconnecting(_, p, attempt, _, _): return attempt >= 1 || p.kind == .noNetwork
        default: return false
        }
    }

    /// "Last used today 14:32", "Never used", for a card.
    public static func lastUsedText(_ p: StoredPairing, now: Date = Date()) -> String {
        guard let t = p.lastUsed, t > 0 else { return "Not used yet" }
        return "Last used " + TimeText.at(t, now: now)
    }
}
