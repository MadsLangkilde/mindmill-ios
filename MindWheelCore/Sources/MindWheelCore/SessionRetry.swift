import Foundation

/// The Try Again button under a session's last error (`canRetry` and `connectionLost` on `sessions.list`, Macs with
/// the `retry` feature); it calls `session.retry`. Nothing while the session works, or from Macs that send neither.
public struct SessionRetry: Equatable, Sendable {
    /// The error item it goes under, as an index into the items shown.
    public var index: Int

    public init(index: Int) {
        self.index = index
    }

    public static func of(_ items: [ChatItem], session: SessionInfo?, busy: Bool) -> SessionRetry? {
        of(items, canRetry: session?.canRetry ?? false, connectionLost: session?.connectionLost ?? false, busy: busy)
    }

    /// A lost connection can always be tried again: `session.retry` then carries on at once.
    public static func of(_ items: [ChatItem], canRetry: Bool, connectionLost: Bool, busy: Bool) -> SessionRetry? {
        guard canRetry || connectionLost, !busy,
              let at = items.lastIndex(where: { $0.role == "error" && !$0.local && !$0.pending }) else { return nil }
        return SessionRetry(index: at)
    }
}
