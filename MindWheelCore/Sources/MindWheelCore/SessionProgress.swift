import Foundation

/// Where a session is in its work (`progress` on `sessions.list`, Macs with the `progress` feature): the steps of the
/// whole job, the one it is on, what it does now and what comes right after. The session screen shows it in one quiet
/// line that changes in place; it never goes into the conversation.
public struct SessionProgress: Equatable, Sendable, Hashable {
    public enum StepState: Equatable, Sendable { case done, current, later }

    public var steps: [String]
    /// Index into `steps`.
    public var current: Int
    public var now: String
    public var next: String?
    public var done: Bool

    public init(steps: [String], current: Int, now: String = "", next: String? = nil, done: Bool = false) {
        self.steps = steps
        self.current = steps.isEmpty ? 0 : max(0, min(current, steps.count - 1))
        self.now = now
        self.next = next
        self.done = done
    }

    /// Nil when it is missing, not an object, or has fewer than two steps.
    public static func parse(_ o: JSONObject?) -> SessionProgress? {
        guard let o else { return nil }
        let steps = (o["steps"]?.array ?? []).compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard steps.count >= 2 else { return nil }
        let next = o.string("next")?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SessionProgress(steps: steps, current: o.int("current") ?? 0,
                               now: o.string("now")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                               next: next?.isEmpty == false ? next : nil, done: o.bool("done") == true)
    }

    public func state(of step: Int) -> StepState {
        if done || step < current { return .done }
        return step == current ? .current : .later
    }

    /// "Step 2 of 6 · Write the tests", or "Done · 6 steps".
    public var headline: String {
        if done { return "Done · \(steps.count) steps" }
        return "Step \(current + 1) of \(steps.count) · \(steps[current])"
    }

    /// "Now: Running the tests · Next: Open a pull request" (`Last:` while the session doesn't work); nil when done or
    /// there is nothing to say.
    public func detail(busy: Bool) -> String? {
        guard !done else { return nil }
        var parts: [String] = []
        if !now.isEmpty { parts.append((busy ? "Now: " : "Last: ") + now) }
        if let next { parts.append("Next: " + next) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
