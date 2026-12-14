import CryptoKit
import Foundation
import Network

/// What asking the Mac's launcher to start MindWheel came to.
public enum LaunchResult: Equatable, Sendable {
    /// MindWheel is starting on the Mac, in the background.
    case started
    /// MindWheel was running already.
    case running
    /// The launcher said no: it doesn't know this phone any more, or it is turned off on the Mac.
    case refused
    /// Nothing answered on the launcher port: it is off, the Mac sleeps, or it can't be reached from here.
    case noAnswer

    public var ok: Bool { self == .started || self == .running }

    /// What to say in the layout about asking `mac`'s launcher.
    public func message(_ mac: String) -> String {
        switch self {
        case .started: return "Starting MindWheel on \(mac)."
        case .running: return "MindWheel is running on \(mac) already."
        case .refused:
            return "\(mac) said no: starting MindWheel from the phone is turned off there "
                + "(Settings → General → In the Background), or it doesn't know this phone any more."
        case .noAnswer:
            return "Nothing answered on \(mac): starting MindWheel from the phone is off, \(mac) is asleep, or it can't be reached from here."
        }
    }
}

/// What asking the Mac's launcher to restart MindWheel came to.
public enum RestartResult: Equatable, Sendable {
    /// The running MindWheel was stopped and started again.
    case restarted
    /// MindWheel wasn't running, so the launcher started it.
    case started
    /// The launcher only knows how to start MindWheel (version 1): it has to be restarted on the Mac.
    case oldLauncher
    case refused
    case noAnswer

    public var ok: Bool { self == .restarted || self == .started }

    public func message(_ mac: String) -> String {
        switch self {
        case .restarted: return "Restarting MindWheel on \(mac)."
        case .started: return "MindWheel wasn't running on \(mac), so it was started."
        case .oldLauncher:
            return "\(mac) can only start MindWheel from the phone, not restart it: update MindWheel there. "
                + "Until then, quit MindWheel on \(mac) and open it again."
        case .refused:
            return "\(mac) said no: starting MindWheel from the phone is turned off there "
                + "(Settings → General → In the Background), or it doesn't know this phone any more. Restart MindWheel on \(mac)."
        case .noAnswer:
            return "Nothing answered on \(mac): starting MindWheel from the phone is off, \(mac) is asleep, "
                + "or it can't be reached from here. Restart MindWheel on \(mac)."
        }
    }
}

/// The proof the launcher wants: the token itself never goes over the plain connection.
public enum LauncherProof {
    public static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func tokenHash(_ token: String) -> String { sha256Hex(token) }

    public static func proof(token: String, nonce: String) -> String { sha256Hex(tokenHash(token) + nonce) }
}

/// The launcher's first line: its protocol `version` (1 starts MindWheel; 2 also restarts it) and a fresh `nonce`.
public struct LauncherGreeting: Equatable, Sendable {
    public var version: Int
    public var nonce: String

    public static func parse(_ line: String?) -> LauncherGreeting? {
        guard let l = line?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let parts = l.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == "MINDWHEEL", let v = Int(parts[1]), (1...999).contains(v), parts[1].first != "0",
              parts[2].count == 32, parts[2].allSatisfy(\.isHexDigit) else { return nil }
        return LauncherGreeting(version: v, nonce: parts[2])
    }
}

/// A plain TCP connection that speaks one line at a time.
public protocol LineLink: AnyObject, Sendable {
    /// One line up to `\n`, without it; nil when the other side closed first, sent too much, or `timeout` passed.
    func readLine(timeout: TimeInterval) async -> String?
    func write(_ text: String) async -> Bool
    func close()
}

/// Opens `LineLink`s; Network.framework on the phone, a fake in tests.
public protocol LineConnector: Sendable {
    func connect(host: String, port: Int, timeout: TimeInterval) async -> LineLink?
}

/// Asks the small launcher on a paired Mac to start or restart MindWheel: plain TCP to the Mac's hosts in order, one
/// line each way. The first `OK` wins; a host that doesn't answer, or answers something else, hands over to the next.
/// A restart waits up to `restartTimeout` for its answer: the launcher stops MindWheel first, forcing it after 10 s.
public final class MacLauncher: Sendable {
    private let connector: LineConnector
    private let connectTimeout: TimeInterval
    private let readTimeout: TimeInterval
    private let restartTimeout: TimeInterval

    public init(connector: LineConnector = TCPLineConnector(), connectTimeout: TimeInterval = 3, readTimeout: TimeInterval = 10,
                restartTimeout: TimeInterval = 30) {
        self.connector = connector
        self.connectTimeout = connectTimeout
        self.readTimeout = readTimeout
        self.restartTimeout = restartTimeout
    }

    public func start(hosts: [String], port: Int, token: String) async -> LaunchResult {
        var refused = false
        for host in hosts {
            switch MacLauncher.parseAnswer(await exchange(host, port, token, verb: "START", minVersion: 1, answerTimeout: readTimeout).answer) {
            case .started?: return .started
            case .running?: return .running
            case .refused?: refused = true
            default: break
            }
        }
        return refused ? .refused : .noAnswer
    }

    /// Restarts MindWheel with `RESTART`, which only a version 2 launcher takes: an older one isn't asked anything.
    public func restart(hosts: [String], port: Int, token: String) async -> RestartResult {
        var refused = false
        for host in hosts {
            let (greeting, answer) = await exchange(host, port, token, verb: "RESTART", minVersion: 2, answerTimeout: restartTimeout)
            if answer == "OK restarted" { return .restarted }
            if let a = answer, a == "OK" || a.hasPrefix("OK ") { return .started }
            if let a = answer, a == "NO" || a.hasPrefix("NO ") { refused = true; continue }
            if let g = greeting, g.version < 2 { return .oldLauncher }
        }
        return refused ? .refused : .noAnswer
    }

    /// Whether the launcher greets on any of `hosts`: the Mac is awake and reachable, so when MindWheel doesn't answer,
    /// it is closed there. Nothing is sent; the launcher drops the connection by itself.
    public func awake(hosts: [String], port: Int) async -> Bool {
        for host in hosts {
            guard let link = await connector.connect(host: host, port: port, timeout: connectTimeout) else { continue }
            let line = await link.readLine(timeout: readTimeout)
            link.close()
            if LauncherGreeting.parse(line) != nil { return true }
        }
        return false
    }

    private func exchange(_ host: String, _ port: Int, _ token: String, verb: String, minVersion: Int,
                          answerTimeout: TimeInterval) async -> (greeting: LauncherGreeting?, answer: String?) {
        guard let link = await connector.connect(host: host, port: port, timeout: connectTimeout) else { return (nil, nil) }
        defer { link.close() }
        guard let greeting = LauncherGreeting.parse(await link.readLine(timeout: readTimeout)) else { return (nil, nil) }
        guard greeting.version >= minVersion else { return (greeting, nil) }
        guard await link.write("\(verb) \(LauncherProof.proof(token: token, nonce: greeting.nonce))\n") else { return (greeting, nil) }
        return (greeting, await link.readLine(timeout: answerTimeout)?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func parseAnswer(_ line: String?) -> LaunchResult? {
        guard let l = line?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if l == "OK running" { return .running }
        if l == "OK" || l.hasPrefix("OK ") { return .started }
        if l == "NO" || l.hasPrefix("NO ") { return .refused }
        return nil
    }
}

/// `LineConnector` over Network.framework TCP.
public struct TCPLineConnector: LineConnector {
    public init() {}

    public func connect(host: String, port: Int, timeout: TimeInterval) async -> LineLink? {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)), !host.isEmpty else { return nil }
        let link = TCPLineLink(NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp))
        return await link.open(timeout: timeout) ? link : nil
    }
}

/// One line-based TCP connection; also used for the connections the pairing-offer listener accepts.
public final class TCPLineLink: LineLink, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "mindwheel.line")
    private var buffer = Data()
    private var ended = false

    public init(_ connection: NWConnection) { self.connection = connection }

    public var remoteHost: String? {
        if case let .hostPort(host, _) = connection.endpoint {
            switch host {
            case .ipv4(let a): return "\(a)"
            case .ipv6(let a): return "\(a)"
            case .name(let n, _): return n
            @unknown default: return nil
            }
        }
        return nil
    }

    func open(timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let once = Once(c)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(true)
                case .failed, .cancelled: once.resume(false)
                case .waiting: once.resume(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                if once.resume(false) { self?.connection.cancel() }
            }
        }
    }

    /// Starts an accepted connection.
    public func startAccepted() { connection.start(queue: queue) }

    public func readLine(timeout: TimeInterval) async -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if let line = takeLine() { return line }
            if ended || buffer.count > 4096 || Date() >= deadline { return nil }
            guard await receive(until: deadline) else {
                return takeLine()
            }
        }
    }

    private func takeLine() -> String? {
        guard let i = buffer.firstIndex(of: 0x0A) else { return nil }
        let line = buffer[buffer.startIndex..<i]
        buffer.removeSubrange(buffer.startIndex...i)
        var s = String(decoding: line, as: UTF8.self)
        if s.hasSuffix("\r") { s.removeLast() }
        return s
    }

    private func receive(until deadline: Date) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let once = Once(c)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, complete, error in
                guard let self else { once.resume(false); return }
                if let data, !data.isEmpty { self.buffer.append(data) }
                if complete || error != nil { self.ended = true }
                once.resume(data?.isEmpty == false)
            }
            let left = max(0, deadline.timeIntervalSinceNow)
            queue.asyncAfter(deadline: .now() + left) { if once.resume(false) { self.ended = true } }
        }
    }

    public func write(_ text: String) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            connection.send(content: Data(text.utf8), completion: .contentProcessed { error in c.resume(returning: error == nil) })
        }
    }

    public func close() { connection.cancel() }
}

/// Resumes a continuation once; later tries do nothing and say so.
final class Once<T>: @unchecked Sendable {
    private var c: CheckedContinuation<T, Never>?
    private let lock = NSLock()

    init(_ c: CheckedContinuation<T, Never>) { self.c = c }

    @discardableResult
    func resume(_ value: T) -> Bool {
        lock.lock()
        let k = c
        c = nil
        lock.unlock()
        k?.resume(returning: value)
        return k != nil
    }
}
