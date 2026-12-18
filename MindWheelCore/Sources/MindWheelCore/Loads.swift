import Foundation

/// The last value each place on screen loaded, for the most recent places only: going back to a screen shows it at
/// once while it loads again.
@MainActor
public final class LastLoaded {
    private let max: Int
    private var values: [String: Any] = [:]
    private var order: [String] = []

    public init(max: Int = 120) { self.max = max }

    public subscript(key: String) -> Any? {
        get {
            guard let v = values[key] else { return nil }
            touch(key)
            return v
        }
        set {
            guard let newValue else {
                values[key] = nil
                order.removeAll { $0 == key }
                return
            }
            values[key] = newValue
            touch(key)
            while order.count > max { values[order.removeFirst()] = nil }
        }
    }

    public var count: Int { values.count }

    public func clear() {
        values = [:]
        order = []
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}

/// Runs a load when asked, never more than one at a time: asked again while one runs, it waits for that one and then
/// runs once more, with the work asked for last. Nothing cancels a run, so a stream of asks (a session talking live)
/// never keeps a list from loading.
@MainActor
public final class Reloads {
    private var latest: (@MainActor () async -> Void)?
    private var running: Task<Void, Never>?
    private var again = false

    public init() {}

    public var isRunning: Bool { running != nil }

    /// Runs `work` now, or after the run going on; the task finishes once the asked-for run is done.
    @discardableResult
    public func ask(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        latest = work
        if let running {
            again = true
            return running
        }
        let t = Task { @MainActor in
            repeat {
                again = false
                await latest?()
            } while again
            latest = nil
            running = nil
        }
        running = t
        return t
    }
}

/// Turns a burst of asks (the Mac's events while a session talks) into one run: `settle` seconds after the first ask
/// (so the rest of the burst joins it) when it hasn't run for `every` seconds, else as soon as that is over. Asks
/// before then join the run waiting.
@MainActor
public final class Coalesce {
    /// How long a burst of the Mac's events gets to finish before the one load it causes.
    public static let burst: TimeInterval = 0.3

    public let every: TimeInterval
    public let settle: TimeInterval
    private var last = Date.distantPast
    private var waiting: Task<Void, Never>?

    public init(every: TimeInterval, settle: TimeInterval = 0) {
        self.every = every
        self.settle = settle
    }

    public var isWaiting: Bool { waiting != nil }

    public func ask(_ work: @escaping @MainActor () async -> Void) {
        guard waiting == nil else { return }
        let delay = max(settle, every - Date().timeIntervalSince(last))
        waiting = Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard let self, !Task.isCancelled else { return }
            self.waiting = nil
            self.last = Date()
            await work()
        }
    }

    /// Drops the run waiting (its screen went away).
    public func cancel() {
        waiting?.cancel()
        waiting = nil
    }
}

/// Whether a conversation counts as scrolled to its end, by the distance left below what shows. Leaving the end
/// takes a real scroll up; coming back takes reaching it, so small changes near it (a reply growing, a bar coming or
/// going) never flip it back and forth.
public enum ScrollEnd {
    public static let leave = 60.0
    public static let reach = 6.0

    public static func atEnd(gap: Double, was: Bool) -> Bool {
        was ? gap < leave : gap < reach
    }
}
