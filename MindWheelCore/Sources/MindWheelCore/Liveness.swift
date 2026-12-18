import Foundation

/// Whether the socket to the Mac is still there, from WebSocket pings. The Mac answers pings on its network queue,
/// whatever its main thread is busy with, so a missed pong says the link is gone where a slow answer doesn't. Only
/// `misses` missed pongs in a row (and nothing else heard meanwhile) count as offline; a slow or failed request never
/// does.
public struct Liveness: Equatable, Sendable {
    /// How often an idle link is pinged.
    public static let every: TimeInterval = 15
    /// How long a pong may take.
    public static let pongWait: TimeInterval = 8
    public static let misses = 2

    public let misses: Int
    public private(set) var missed = 0

    public init(misses: Int = Liveness.misses) { self.misses = misses }

    /// After a ping: `answered` when its pong came or anything else arrived meanwhile. False once the link counts as gone.
    public mutating func after(answered: Bool) -> Bool {
        if answered {
            missed = 0
            return true
        }
        missed += 1
        return missed < misses
    }
}

/// How the phone checks the link at the moments it may have died without saying so.
public enum LinkCheck: Equatable, Sendable {
    /// A request got no answer in time: the Mac may only be busy. Two pings, and only two missed pongs close it.
    case slowAnswer
    /// The app came back from the background: one quick ping, and a missed pong reconnects at once, quietly.
    case foreground
    /// The network changed under the socket.
    case networkChanged

    public var pongWait: TimeInterval {
        switch self {
        case .slowAnswer: return 4
        case .foreground: return 2
        case .networkChanged: return 3
        }
    }

    public var pings: Int { self == .slowAnswer ? 2 : 1 }
}

/// Requests that change something wait for the connection, in the order they were made, and each goes out once.
/// While the phone reconnects they queue (each shows as on its way where it was made) instead of failing.
@MainActor
public final class WriteQueue {
    public nonisolated static let patience: TimeInterval = 45

    private var waiting: [(id: Int, resume: CheckedContinuation<Bool, Never>)] = []
    private var next = 0

    public init() {}

    public var count: Int { waiting.count }

    /// Waits until `open()` (true) or `patience` seconds (false), behind the writes queued before it.
    public func wait(patience: TimeInterval = WriteQueue.patience) async -> Bool {
        next += 1
        let id = next
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            waiting.append((id, c))
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, patience) * 1_000_000_000))
                self?.give(up: id)
            }
        }
        // The next write goes only once this one has run on to its send: resumed all at once, the tasks could send
        // in any order.
        if ok { Task { @MainActor [weak self] in self?.releaseNext() } }
        return ok
    }

    /// The connection is up (`ok`): every queued write goes, oldest first. Not `ok`: it won't come (the phone was
    /// removed, or the Mac changed), and every write fails now.
    public func release(_ ok: Bool = true) {
        guard ok else {
            let w = waiting
            waiting = []
            w.forEach { $0.resume.resume(returning: false) }
            return
        }
        releaseNext()
    }

    private func releaseNext() {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst().resume.resume(returning: true)
    }

    private func give(up id: Int) {
        guard let i = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: i).resume.resume(returning: false)
    }
}

/// At most `limit` reads in flight to the Mac; the rest wait their turn, oldest first. Writes don't wait here.
@MainActor
public final class CallLimiter {
    public let limit: Int
    public private(set) var running = 0
    public private(set) var peak = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    public init(limit: Int = 4) { self.limit = max(1, limit) }

    public var queued: Int { waiting.count }

    public func run<T>(_ work: @MainActor () async throws -> T) async rethrows -> T {
        if running >= limit {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            running += 1
        }
        peak = max(peak, running)
        defer {
            if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
        }
        return try await work()
    }
}
