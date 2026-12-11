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
