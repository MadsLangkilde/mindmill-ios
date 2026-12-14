import Foundation
import Network

/// Listens on port 7879 while the app is open, for Macs on the tailnet offering to pair. One JSON line in, one line
/// back naming the phone. Anything not from a Tailscale address, or not an offer, is dropped.
public final class PairOfferListener: @unchecked Sendable {
    private let deviceName: @Sendable () -> String
    private let onOffer: @Sendable (PairOffer) -> Void
    private let port: UInt16
    private let allow: @Sendable (String) -> Bool
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "mindwheel.offers")

    public init(port: Int = PairOffer.port, allow: @escaping @Sendable (String) -> Bool = PairOffer.fromTailnet,
                deviceName: @escaping @Sendable () -> String, onOffer: @escaping @Sendable (PairOffer) -> Void) {
        self.port = UInt16(clamping: port)
        self.allow = allow
        self.deviceName = deviceName
        self.onOffer = onOffer
    }

    public var isListening: Bool { listener != nil }

    public func start() {
        guard listener == nil, let p = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params, on: p) else { return }
        l.newConnectionHandler = { [weak self] c in self?.handle(c) }
        l.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.stop() }
        }
        listener = l
        l.start(queue: queue)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ c: NWConnection) {
        let link = TCPLineLink(c)
        guard let host = link.remoteHost, allow(host) else { c.cancel(); return }
        link.startAccepted()
        Task {
            defer { link.close() }
            guard let line = await link.readLine(timeout: 3), let offer = PairOffer.parse(line) else { return }
            onOffer(offer)
            _ = await link.write(PairOffer.answer(device: deviceName()))
        }
    }
}
