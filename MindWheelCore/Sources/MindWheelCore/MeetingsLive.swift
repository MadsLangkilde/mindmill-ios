import Foundation

/// A meeting recorded on the phone, from Start to the Mac writing the summary: what the screen shows and what may
/// happen next. The recorder drives it; every change goes through here.
public struct LiveMeetingState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case idle, starting, live, stopping, finished }

    public private(set) var phase: Phase = .idle
    public private(set) var meeting: String?
    public private(set) var title = ""
    public private(set) var lines: [String] = []
    public private(set) var partial = ""
    public private(set) var notes: [String] = []
    public private(set) var notice: String?
    /// The meeting just stopped, for opening its notes.
    public private(set) var finished: String?

    public init() {}

    public var isLive: Bool { phase == .live || phase == .stopping }
    public var starting: Bool { phase == .starting }
    public var stopping: Bool { phase == .stopping }

    /// Whether to ask the Mac for a meeting now: not while one is starting or running.
    public mutating func start(title: String) -> Bool {
        guard phase == .idle || phase == .finished else { return false }
        self = LiveMeetingState()
        phase = .starting
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return true
    }

    public mutating func started(_ id: String) {
        guard phase == .starting else { return }
        meeting = id
        phase = .live
    }

    public mutating func startFailed(_ message: String) {
        self = LiveMeetingState()
        notice = message
    }

    public mutating func heardPartial(_ text: String) {
        guard phase == .live else { return }
        partial = text
    }

    /// A finished line: shown, and returned for `meeting.line`; nil when there's nothing to send.
    public mutating func heardLine(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLive, !t.isEmpty else { return nil }
        lines.append(t)
        partial = ""
        return t
    }

    /// A typed note: shown, and returned for `meeting.note`.
    public mutating func addNote(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .live, !t.isEmpty else { return nil }
        notes.append(t)
        return t
    }

    /// The meeting to stop, or nil when none is running or it's already stopping.
    public mutating func stop() -> String? {
        guard phase == .live, let meeting else { return nil }
        phase = .stopping
        partial = ""
        return meeting
    }

    public mutating func stopped() {
        let id = meeting
        let t = title
        self = LiveMeetingState()
        phase = .finished
        finished = id
        title = t
    }

    /// Stopping didn't reach the Mac: still recording, so the user can try again.
    public mutating func stopFailed(_ message: String) {
        guard phase == .stopping else { return }
        phase = .live
        notice = message
    }

    public mutating func problem(_ message: String) { notice = message }
    public mutating func dismissNotice() { notice = nil }
    /// The finished meeting has been opened.
    public mutating func clearFinished() {
        if phase == .finished { self = LiveMeetingState() }
    }

    /// "Recording Weekly sync. 12 lines."
    public var recordingText: String {
        "Recording \(title.isEmpty ? "the meeting" : title). \(lines.count) \(lines.count == 1 ? "line" : "lines")."
    }
}

/// What the phone still has to send to the meeting on the Mac, in the order it happened. Lines and notes wait here
/// while the Mac can't be reached (a lift, a locked phone on a weak network) and go when it can, instead of being lost.
public struct MeetingOutbox: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case line, note }

    public struct Item: Equatable, Sendable, Identifiable {
        public var id: Int
        public var kind: Kind
        public var text: String
    }

    public private(set) var pending: [Item] = []
    public private(set) var failures = 0
    private var inFlight: Int?
    private var nextId = 0

    public init() {}

    public var isEmpty: Bool { pending.isEmpty }

    public mutating func add(_ kind: Kind, _ text: String) {
        pending.append(Item(id: nextId, kind: kind, text: text))
        nextId += 1
    }

    /// The next item to send, or nil while one is on its way or there's nothing left.
    public mutating func next() -> Item? {
        guard inFlight == nil, let first = pending.first else { return nil }
        inFlight = first.id
        return first
    }

    public mutating func sent(_ id: Int) {
        guard inFlight == id else { return }
        inFlight = nil
        failures = 0
        pending.removeAll { $0.id == id }
    }

    /// It didn't arrive: it stays first in line. Returns how long to wait before trying again.
    @discardableResult
    public mutating func failed(_ id: Int) -> TimeInterval {
        guard inFlight == id else { return 0 }
        inFlight = nil
        failures += 1
        return Self.backoff(failures)
    }

    /// The Mac refused it for good (a bad request): drop it so the rest can go.
    public mutating func drop(_ id: Int) {
        guard inFlight == id else { return }
        inFlight = nil
        pending.removeAll { $0.id == id }
    }

    public static func backoff(_ failures: Int) -> TimeInterval { min(30, pow(2, Double(max(0, failures - 1)))) }

    /// The first failure says so; the rest stay quiet until it goes through.
    public var shouldTell: Bool { failures == 1 }

    /// "3 lines waiting to reach the Mac."
    public var waitingText: String? {
        guard !pending.isEmpty, failures > 0 else { return nil }
        return "\(pending.count) waiting to reach the Mac."
    }
}

/// Turns continuous speech recognition into lines: what has been heard so far becomes a line after a short silence,
/// or when someone talks for long enough that the recogniser would stop (Apple's runs about a minute per request).
/// Times are seconds on any clock that only goes forward.
public struct UtteranceSplitter: Equatable, Sendable {
    public var silenceAfter: TimeInterval
    public var longest: TimeInterval
    public private(set) var text = ""
    private var startedAt: TimeInterval?
    private var changedAt: TimeInterval?

    public init(silenceAfter: TimeInterval = 1.6, longest: TimeInterval = 50) {
        self.silenceAfter = silenceAfter
        self.longest = longest
    }

    /// The recogniser's text for the current utterance so far.
    public mutating func heard(_ text: String, at now: TimeInterval) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if startedAt == nil { startedAt = now }
        if t != self.text { changedAt = now }
        self.text = t
    }

    /// Whether the current utterance should end now.
    public func isDue(at now: TimeInterval) -> Bool {
        guard !text.isEmpty, let startedAt, let changedAt else { return false }
        return now - changedAt >= silenceAfter || now - startedAt >= longest
    }

    /// Ends the utterance: its text, or nil when nothing was heard.
    public mutating func take() -> String? {
        let t = text
        text = ""
        startedAt = nil
        changedAt = nil
        return t.isEmpty ? nil : t
    }
}
