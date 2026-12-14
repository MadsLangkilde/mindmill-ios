import Foundation
import Observation

/// Finds MindWheels announced nearby (`_mindwheel._tcp`): Bonjour on the phone, a fake in tests.
@MainActor
public protocol NearbyBrowser: AnyObject {
    func start(_ found: @escaping @MainActor ([MindWheelLink]) -> Void)
    func stop()
}

/// Where the MindWheels joined before and the person's name and email are kept: links in `secrets` (the Keychain),
/// name and email in `plain`.
@MainActor
public final class GuestStore {
    private let secrets: SecretStore
    private let plain: PlainStore

    public init(secrets: SecretStore, plain: PlainStore) {
        self.secrets = secrets
        self.plain = plain
    }

    public func loadLinks() -> [MindWheelLink] {
        guard let d = secrets.read("guest.links"), let o = JSON.parse(d)?.object else { return [] }
        return o.objects("links").compactMap(MindWheelLink.from)
    }

    public func saveLinks(_ links: [MindWheelLink]) {
        secrets.write("guest.links", Data(jsonOf(("links", links.map(\.json))).encoded.utf8))
    }

    public var personName: String {
        get { plain.string("person.name") ?? "" }
        set { plain.set("person.name", newValue) }
    }

    public var personEmail: String {
        get { plain.string("person.email") ?? "" }
        set { plain.set("person.email", newValue) }
    }
}

/// Other people's MindWheels: the ones joined before (kept), the ones nearby, and a connection to each the user opens.
/// The phone's own Macs aren't here: they stay in `RemoteConnection` with full access.
@MainActor
@Observable
public final class Guests {
    /// Where a MindWheel was found, in the order their names and addresses count.
    public enum Source: Int, CaseIterable, Sendable {
        /// Announced with Bonjour on this network.
        case announced
        /// What the phone's Mac found on its network and tailnet (`network.nearby`).
        case mac
        /// Asked directly over the tailnet.
        case probed
        /// Offering to pair right now.
        case offers
    }

    public private(set) var saved: [MindWheelLink]
    /// Other people's MindWheels found nearby: the phone's own Macs left out.
    public private(set) var nearby: [MindWheelLink] = []
    /// Every MindWheel found nearby, the phone's own Macs included.
    public private(set) var found: [MindWheelLink] = []
    public private(set) var connections: [String: GuestConnection] = [:]
    public private(set) var browsing = false

    @ObservationIgnored public let store: GuestStore
    @ObservationIgnored private let browser: NearbyBrowser?
    @ObservationIgnored private let signer: () -> PersonSigner?
    @ObservationIgnored private let deviceName: () -> String
    @ObservationIgnored private let ownFingerprints: () -> Set<String>
    @ObservationIgnored private let ask: @MainActor (String) async -> Bool
    @ObservationIgnored private let opener: SocketOpener
    @ObservationIgnored private var sources: [Source: [MindWheelLink]] = [:]

    public init(store: GuestStore, browser: NearbyBrowser?, signer: @escaping () -> PersonSigner?, deviceName: @escaping () -> String,
                ownFingerprints: @escaping () -> Set<String>, ask: @escaping @MainActor (String) async -> Bool,
                opener: SocketOpener = URLSessionSocketOpener()) {
        self.store = store
        self.browser = browser
        self.signer = signer
        self.deviceName = deviceName
        self.ownFingerprints = ownFingerprints
        self.ask = ask
        self.opener = opener
        saved = store.loadLinks()
    }

    /// The ones joined before, then new ones nearby.
    public func all() -> [MindWheelLink] { saved + nearby.filter { n in !saved.contains { $0.id == n.id } } }

    public func isSaved(_ id: String) -> Bool { saved.contains { $0.id == id } }

    public func startBrowsing() {
        guard !browsing, let browser else { return }
        browsing = true
        browser.start { [weak self] list in self?.setFound(.announced, list) }
    }

    /// Stops looking while the app is in the background; what was found is looked for afresh next time.
    public func stopBrowsing() {
        guard browsing else { return }
        browsing = false
        browser?.stop()
        setFound(.announced, [])
    }

    /// What one way of looking found now, in place of what it found before.
    public func setFound(_ source: Source, _ list: [MindWheelLink]) {
        var seen = Set<String>()
        sources[source] = list.filter { seen.insert($0.id).inserted }
        update()
    }

    /// What the phone's Mac found on its network and tailnet (`network.nearby`): Bonjour doesn't cross Tailscale.
    public func foundByMac(_ list: [MindWheelLink]) { setFound(.mac, list) }

    private func update() {
        let own = Set(ownFingerprints().map { $0.lowercased() })
        found = MindWheelLink.merge(Source.allCases.map { sources[$0] ?? [] })
        nearby = found.filter { !own.contains($0.fingerprint) }
        var changed = false
        let next = saved.map { s -> MindWheelLink in
            guard let n = nearby.first(where: { $0.id == s.id }) else { return s }
            var found = n
            found.invite = nil
            let m = s.merged(found)
            if m != s { changed = true }
            return m
        }
        if changed {
            persist(next)
            for l in next { connections[l.id]?.update(l) }
        }
    }

    /// Reconnects to the MindWheels joined before.
    public func resume() { for l in saved { connection(l).connect() } }

    public func connection(_ link: MindWheelLink) -> GuestConnection {
        if let c = connections[link.id] { return c }
        let c = GuestConnection(link: link, signer: signer, deviceName: deviceName(), opener: opener,
                                onLinkChanged: { [weak self] l in self?.save(l) }, ask: ask)
        connections[link.id] = c
        return c
    }

    public func connection(id: String) -> GuestConnection? { connections[id] }

    @discardableResult
    public func connect(_ link: MindWheelLink) -> GuestConnection {
        save(link)
        let l = saved.first { $0.id == link.id } ?? link
        let c = connection(l)
        c.update(l)
        c.connect()
        return c
    }

    /// An invite link opened or pasted: kept and connected.
    @discardableResult
    public func openInvite(_ text: String) -> MindWheelLink? {
        guard let link = MindWheelLink.parseInvite(text) else { return nil }
        let merged = saved.first { $0.id == link.id }?.merged(link) ?? link
        connect(merged)
        return merged
    }

    public func forget(_ id: String) {
        connections[id]?.disconnect()
        connections[id] = nil
        persist(saved.filter { $0.id != id })
    }

    private func save(_ link: MindWheelLink) {
        if saved.contains(where: { $0.id == link.id }) {
            persist(saved.map { s in
                guard s.id == link.id else { return s }
                var m = s.merged(link)
                m.invite = link.invite
                return m
            })
        } else {
            persist(saved + [link])
        }
    }

    private func persist(_ list: [MindWheelLink]) {
        saved = list
        store.saveLinks(list)
    }
}
