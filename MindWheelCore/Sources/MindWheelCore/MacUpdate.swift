import Foundation

/// Updating MindWheel on the Mac from the phone (`app.update.check`, `app.update.install`, `app.update.progress`; Macs
/// with the `update` feature).
public enum MacUpdate {
    public static let feature = "update"
    /// How long the phone waits for MindWheel to come back with the new version after it said it restarts.
    public static let comeBackPatience: TimeInterval = 180

    public struct Release: Equatable, Sendable {
        public var version: String
        public var title: String?
        public var notes: [String]
        public var beta: Bool

        public init(version: String, title: String? = nil, notes: [String] = [], beta: Bool = false) {
            self.version = version
            self.title = title
            self.notes = notes
            self.beta = beta
        }
    }

    /// What `app.update.check` found.
    public struct Check: Equatable, Sendable {
        public var running: String?
        public var latest: Release?
        public var canInstall: Bool
        public var reason: String?
        /// idle, downloading, installing or restarting: an update already runs on the Mac.
        public var state: String
        public var progress: Progress?

        public init(running: String?, latest: Release?, canInstall: Bool, reason: String? = nil, state: String = "idle",
                    progress: Progress? = nil) {
            self.running = running
            self.latest = latest
            self.canInstall = canInstall
            self.reason = reason
            self.state = state
            self.progress = progress
        }

        public var available: Bool { latest != nil }

        public static func parse(_ o: JSONObject) -> Check {
            let l = o.obj("latest")
            let latest = l.flatMap { l in
                l.string("version").flatMap { $0.isEmpty ? nil : $0 }.map {
                    Release(version: $0, title: l.string("title"), notes: l.strings("notes"), beta: l.bool("beta") == true)
                }
            }
            return Check(running: o.string("running"), latest: (o.bool("available") ?? true) ? latest : nil,
                         canInstall: o.bool("canInstall") == true, reason: o.string("reason"), state: o.string("state") ?? "idle",
                         progress: Progress.parse(o.obj("progress")))
        }

        /// What the screen says under "Update MindWheel".
        public var headline: String {
            if let l = latest { return "MindWheel \(l.version) is available" }
            return "MindWheel \(running ?? "") is up to date".replacingOccurrences(of: "  ", with: " ")
        }
    }

    public enum Phase: String, Equatable, Sendable {
        case downloading, verifying, installing, restarting, failed
    }

    /// One step of an update (`app.update.progress`).
    public struct Progress: Equatable, Sendable {
        public var version: String
        public var phase: Phase
        public var fraction: Double?
        public var message: String

        public init(version: String, phase: Phase, fraction: Double? = nil, message: String = "") {
            self.version = version
            self.phase = phase
            self.fraction = fraction
            self.message = message
        }

        public static func parse(_ o: JSONObject?) -> Progress? {
            guard let o, let p = o.string("phase").flatMap(Phase.init(rawValue:)) else { return nil }
            return Progress(version: o.string("version") ?? "", phase: p, fraction: o.double("fraction").map { min(1, max(0, $0)) },
                            message: o.string("message") ?? "")
        }
    }

    /// The same version, written either way ("v2026.12.18", "2026.12.18 ").
    public static func same(_ a: String?, _ b: String?) -> Bool {
        func norm(_ s: String?) -> String? {
            guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !t.isEmpty else { return nil }
            if t.hasPrefix("v") { t.removeFirst() }
            return t
        }
        guard let x = norm(a), let y = norm(b) else { return false }
        return x == y
    }

    public static func confirmation(mac: String) -> String {
        "MindWheel on \(mac) restarts when the update is done. Sessions that are working stop; they carry on when you send them a message."
    }
}

/// Where an update started from the phone is, from the full-screen progress to "updated". No I/O, so it can be tested:
/// the app feeds it the Mac's events and the connection, and shows what it says.
public struct UpdateFlow: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case idle
        /// Asked to install; waiting for the first step.
        case starting(version: String)
        case running(MacUpdate.Progress)
        /// MindWheel restarts: the connection is expected to drop; no offline overlay meanwhile.
        case restarting(version: String, since: Date)
        case done(version: String)
        case failed(version: String, message: String)
    }

    public private(set) var step: Step = .idle

    public init() {}

    /// The full-screen progress shows.
    public var showsScreen: Bool { step != .idle }

    /// The offline overlay stays away: the Mac is expected to go and come back.
    public var hidesOverlay: Bool {
        switch step {
        case .starting, .running, .restarting: return true
        default: return false
        }
    }

    public var target: String? {
        switch step {
        case .idle: return nil
        case .starting(let v), .restarting(let v, _), .done(let v), .failed(let v, _): return v
        case .running(let p): return p.version
        }
    }

    public mutating func started(_ version: String) { step = .starting(version: version) }

    /// `app.update.progress`, or the progress `app.update.check` reports for an update already running.
    public mutating func progress(_ p: MacUpdate.Progress, now: Date) {
        switch p.phase {
        case .failed: step = .failed(version: p.version, message: Self.plain(p.message))
        case .restarting: step = .restarting(version: p.version, since: now)
        default: step = .running(p)
        }
    }

    /// The connection dropped: once installed, that is the restart.
    public mutating func disconnected(now: Date) {
        switch step {
        case .running(let p) where p.phase == .installing || p.phase == .verifying: step = .restarting(version: p.version, since: now)
        default: break
        }
    }

    /// Connected again, to a MindWheel that says it is `running`.
    public mutating func connected(running: String?) {
        guard let target else { return }
        switch step {
        case .restarting, .running, .starting:
            if MacUpdate.same(running, target) { step = .done(version: target) }
            else if case .restarting = step, running != nil {
                step = .failed(version: target, message: "MindWheel came back as \(running ?? "another version"), not \(target). Try again.")
            }
        default: break
        }
    }

    /// Time passed: a restart that takes too long has failed.
    public mutating func tick(_ now: Date) {
        if case let .restarting(v, since) = step, now.timeIntervalSince(since) > MacUpdate.comeBackPatience {
            step = .failed(version: v, message: "MindWheel didn't come back within a few minutes. Open it on the Mac to finish the update.")
        }
    }

    public mutating func failed(_ version: String, _ message: String) { step = .failed(version: version, message: Self.plain(message)) }

    public mutating func finish() { step = .idle }

    /// A failure in plain words, never empty.
    static func plain(_ m: String) -> String {
        let t = m.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "The update didn't work. Nothing changed on the Mac." : t
    }

    /// What the screen says now.
    public var title: String {
        switch step {
        case .idle: return ""
        case .starting(let v): return "Updating to MindWheel \(v)…"
        case .running(let p):
            switch p.phase {
            case .downloading: return "Downloading MindWheel \(p.version)…"
            case .verifying: return "Checking the download…"
            case .installing: return "Installing MindWheel \(p.version)…"
            default: return "Updating MindWheel…"
            }
        case .restarting: return "Restarting MindWheel…"
        case .done(let v): return "MindWheel is updated to \(v)"
        case .failed: return "The update didn't finish"
        }
    }

    /// The download's progress, 0…1, while it is known.
    public var fraction: Double? {
        if case .running(let p) = step, p.phase == .downloading { return p.fraction }
        return nil
    }
}
