import Foundation

/// Something that happens once and can be awaited by any number of tasks.
@MainActor
public final class Signal {
    private var fired = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public var isFired: Bool { fired }

    public func fire() {
        guard !fired else { return }
        fired = true
        let w = waiters
        waiters = []
        w.forEach { $0.resume() }
    }

    public func wait() async {
        if fired { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

/// A sleep that can be cut short: the connection loop waits out its backoff in one, and Retry wakes it.
@MainActor
public final class Wake {
    private var waiter: CheckedContinuation<Void, Never>?
    private var pending = false

    public init() {}

    /// Sleeps for `seconds`, or until `wake()`. A wake that came while nobody slept ends the next sleep at once.
    public func sleep(_ seconds: TimeInterval) async {
        if pending { pending = false; return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            waiter = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                self?.resume()
            }
        }
    }

    public func wake() {
        if waiter != nil { resume() } else { pending = true }
    }

    private func resume() {
        let w = waiter
        waiter = nil
        w?.resume()
    }
}

/// Runs `body`, failing with `RemoteError(timeout)` after `seconds`.
@MainActor
public func withTimeout<T>(_ seconds: TimeInterval, _ body: @escaping @MainActor () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { @MainActor in try await body() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw RemoteError(ErrorCode.timeout, "Timed out.")
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}

/// Matches each answer to its request by `id`, and hands events and binary frames to whoever listens. The connection
/// sets `sender` while a socket is open.
@MainActor
public final class RpcChannel {
    public var sender: ((String) -> Bool)?
    public var binarySender: ((Data) -> Bool)?

    private let defaultTimeout: TimeInterval
    private var pending: [String: CheckedContinuation<JSONObject, Error>] = [:]
    private var nextId = 1
    private var eventListeners: [(id: UUID, fn: (String, JSONObject) -> Void)] = []
    private var frameListeners: [(id: UUID, fn: (BinaryFrame) -> Void)] = []

    public init(defaultTimeout: TimeInterval = 30) { self.defaultTimeout = defaultTimeout }

    public var isOpen: Bool { sender != nil }
    public var pendingCount: Int { pending.count }

    @discardableResult
    public func onEvent(_ fn: @escaping (String, JSONObject) -> Void) -> UUID {
        let id = UUID()
        eventListeners.append((id, fn))
        return id
    }

    @discardableResult
    public func onFrame(_ fn: @escaping (BinaryFrame) -> Void) -> UUID {
        let id = UUID()
        frameListeners.append((id, fn))
        return id
    }

    public func removeListener(_ id: UUID) {
        eventListeners.removeAll { $0.id == id }
        frameListeners.removeAll { $0.id == id }
    }

    public func call(_ method: String, _ params: JSONObject = JSONObject(), timeout: TimeInterval? = nil) async throws -> JSONObject {
        guard let send = sender else { throw RemoteError(ErrorCode.offline, offlineMessage) }
        let id = String(nextId)
        nextId += 1
        let limit = timeout ?? defaultTimeout
        return try await withCheckedThrowingContinuation { c in
            pending[id] = c
            if !send(RemoteMessage.request(id: id, method: method, params: params).encoded) {
                finish(id, .failure(RemoteError(ErrorCode.offline, offlineMessage)))
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
                self?.finish(id, .failure(RemoteError(ErrorCode.timeout, "The Mac didn't answer in time.")))
            }
        }
    }

    private func finish(_ id: String, _ result: Result<JSONObject, Error>) {
        guard let c = pending.removeValue(forKey: id) else { return }
        c.resume(with: result)
    }

    @discardableResult
    public func sendFrame(_ frame: BinaryFrame) -> Bool { binarySender?(frame.encode()) ?? false }

    public func onText(_ text: String) {
        switch RemoteMessage.decode(text) {
        case let .response(id, result)?: finish(id, .success(result.object ?? JSONObject()))
        case let .failure(id, code, message)?: finish(id, .failure(RemoteError(code, message)))
        case let .event(name, data)?: eventListeners.forEach { $0.fn(name, data) }
        default: break
        }
    }

    public func onBinary(_ data: Data) {
        guard let frame = BinaryFrame.decode(data) else { return }
        frameListeners.forEach { $0.fn(frame) }
    }

    /// The socket closed: every waiting call fails now rather than at its timeout.
    public func failAll(_ message: String = "The connection to the Mac closed before it answered.") {
        sender = nil
        binarySender = nil
        let waiting = pending
        pending = [:]
        waiting.values.forEach { $0.resume(throwing: RemoteError(ErrorCode.interrupted, message)) }
    }
}
