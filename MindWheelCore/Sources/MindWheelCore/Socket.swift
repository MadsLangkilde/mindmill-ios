import Foundation

/// What a socket tells its owner, on the main actor.
public struct SocketEvents {
    public var text: @MainActor (String) -> Void
    public var data: @MainActor (Data) -> Void
    public var closed: @MainActor (Error?) -> Void

    public init(text: @escaping @MainActor (String) -> Void, data: @escaping @MainActor (Data) -> Void, closed: @escaping @MainActor (Error?) -> Void) {
        self.text = text
        self.data = data
        self.closed = closed
    }
}

/// An open WebSocket to the Mac.
@MainActor
public protocol SocketLink: AnyObject {
    func send(_ text: String) -> Bool
    func send(_ data: Data) -> Bool
    func close()
    /// A WebSocket ping: true when its pong (or anything else) came within `timeout`.
    func ping(timeout: TimeInterval) async -> Bool
}

public extension SocketLink {
    func ping(timeout: TimeInterval) async -> Bool { true }
}

/// Opens WebSockets; the real one pins the Mac's certificate, tests use a fake.
@MainActor
public protocol SocketOpener {
    /// Opens `wss://host:port/`, trusting only the certificate whose SHA-256 is `pin`. Throws when it can't within `timeout`.
    func open(host: String, port: Int, pin: String, timeout: TimeInterval, events: SocketEvents) async throws -> SocketLink
}

public enum SocketURL {
    public static func make(host: String, port: Int) -> URL? {
        let h = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return URL(string: "wss://\(h):\(port)/")
    }
}

/// `URLSessionWebSocketTask` with the pin as the whole of the trust: no certificate authority and no host name check,
/// since the Mac is reached by addresses a self-signed certificate can't vouch for.
public final class URLSessionSocketOpener: SocketOpener {
    nonisolated public init() {}

    public func open(host: String, port: Int, pin: String, timeout: TimeInterval, events: SocketEvents) async throws -> SocketLink {
        guard let url = SocketURL.make(host: host, port: port) else { throw ConnectionProblemError(ConnectionProblem(.notFound)) }
        let link = URLSessionSocket(url: url, pin: pin, timeout: timeout, events: events)
        try await link.start(timeout: timeout)
        return link
    }
}

@MainActor
final class URLSessionSocket: NSObject, SocketLink {
    private let delegate: Delegate
    private let session: URLSession
    private let task: URLSessionWebSocketTask
    private let events: SocketEvents
    private var opened: CheckedContinuation<Void, Error>?
    private var isOpen = false
    private var isClosed = false
    private var pinger: Task<Void, Never>?
    /// Bumps with every frame that arrives: anything heard counts as a pong.
    private var heard = 0

    /// The leaf certificate's fingerprint, as seen; with no `pin`, any certificate is taken and only noted.
    var seenFingerprint: String? { delegate.seen }

    init(url: URL, pin: String?, timeout: TimeInterval, events: SocketEvents) {
        self.events = events
        delegate = Delegate(pin: pin)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.waitsForConnectivity = false
        session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        task = session.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        super.init()
        delegate.owner = self
    }

    func start(timeout: TimeInterval) async throws {
        task.resume()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            opened = c
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.failOpen(URLError(.timedOut))
            }
        }
        receive()
        pinger = Task { @MainActor [weak self] in
            var live = Liveness()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Liveness.every * 1_000_000_000))
                guard let self, !self.isClosed, !Task.isCancelled else { return }
                let ok = await self.ping(timeout: Liveness.pongWait)
                if self.isClosed { return }
                if !live.after(answered: ok) {
                    self.ended(URLError(.timedOut))
                    return
                }
            }
        }
    }

    func ping(timeout: TimeInterval) async -> Bool {
        guard isOpen, !isClosed else { return false }
        let before = heard
        let answered = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let once = Once(c)
            task.sendPing { error in once.resume(error == nil) }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(0.1, timeout) * 1_000_000_000))
                once.resume(false)
            }
        }
        return answered || heard != before
    }

    fileprivate func didOpen() {
        isOpen = true
        let c = opened
        opened = nil
        c?.resume()
    }

    fileprivate func failOpen(_ error: Error) {
        guard let c = opened else { return }
        opened = nil
        isClosed = true
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
        c.resume(throwing: delegate.pinFailed ? PinMismatch() : error)
    }

    fileprivate func ended(_ error: Error?) {
        if opened != nil { failOpen(error ?? URLError(.networkConnectionLost)); return }
        guard !isClosed else { return }
        isClosed = true
        pinger?.cancel()
        session.invalidateAndCancel()
        events.closed(error)
    }

    private func receive() {
        task.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                if case .success = result { self.heard &+= 1 }
                switch result {
                case .success(.string(let s)): self.events.text(s); self.receive()
                case .success(.data(let d)): self.events.data(d); self.receive()
                case .success: self.receive()
                case .failure(let e): self.ended(e)
                }
            }
        }
    }

    func send(_ text: String) -> Bool {
        guard isOpen, !isClosed else { return false }
        task.send(.string(text)) { [weak self] e in if let e { Task { @MainActor [weak self] in self?.ended(e) } } }
        return true
    }

    func send(_ data: Data) -> Bool {
        guard isOpen, !isClosed else { return false }
        task.send(.data(data)) { [weak self] e in if let e { Task { @MainActor [weak self] in self?.ended(e) } } }
        return true
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        pinger?.cancel()
        task.cancel(with: .normalClosure, reason: nil)
        session.finishTasksAndInvalidate()
    }

    final class Delegate: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
        let pin: String?
        weak var owner: URLSessionSocket?
        private let lock = NSLock()
        private var _pinFailed = false
        private var _seen: String?
        var pinFailed: Bool { lock.lock(); defer { lock.unlock() }; return _pinFailed }
        var seen: String? { lock.lock(); defer { lock.unlock() }; return _seen }

        init(pin: String?) { self.pin = pin }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  let trust = challenge.protectionSpace.serverTrust,
                  let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            let der = SecCertificateCopyData(leaf) as Data
            lock.lock(); if _seen == nil { _seen = CertificatePin.sha256Hex(der) }; lock.unlock()
            guard let pin else {
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }
            if CertificatePin.accepts(leafDER: der, pin: pin) {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                lock.lock(); _pinFailed = true; lock.unlock()
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }

        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
            Task { @MainActor [weak self] in self?.owner?.didOpen() }
        }

        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
            Task { @MainActor [weak self] in self?.owner?.ended(nil) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            Task { @MainActor [weak self] in self?.owner?.ended(error) }
        }
    }
}

/// Finds a MindWheel by name or address, for networks Bonjour doesn't cross (Tailscale): it notes the certificate the
/// machine shows, without trusting anything else, and asks `join.challenge` for its name and owner. Pairing or joining
/// afterwards pins that certificate, and needs the Mac's code or the owner's yes as before.
@MainActor
public enum MindWheelProbe {
    public static func ask(host: String, port: Int = MindWheelTarget.defaultPort) async -> Result<MindWheelLink, RemoteError> {
        let failed = RemoteError(ErrorCode.failed, "No MindWheel answered at \(host). Check the name, that MindWheel runs there with Remote on, "
            + "and that both are on Tailscale.")
        guard let url = SocketURL.make(host: host, port: port) else { return .failure(failed) }
        let rpc = RpcChannel()
        let socket = URLSessionSocket(url: url, pin: nil, timeout: 6, events: SocketEvents(
            text: { rpc.onText($0) }, data: { _ in }, closed: { _ in rpc.failAll("The connection to \(host) closed.") }))
        do {
            try await socket.start(timeout: 6)
        } catch {
            return .failure(failed)
        }
        defer { socket.close() }
        guard let fp = socket.seenFingerprint else { return .failure(failed) }
        rpc.sender = { [weak socket] text in socket?.send(text) ?? false }
        let challenge = try? await rpc.call("join.challenge", JSONObject(), timeout: 6)
        return .success(MindWheelTarget.link(fingerprint: fp, challenge: challenge, host: host, port: port))
    }
}
