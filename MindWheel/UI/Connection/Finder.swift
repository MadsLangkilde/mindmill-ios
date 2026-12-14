import Foundation
import MindWheelCore
import UIKit

/// Finds Macs to pair with where Bonjour doesn't reach: listens for Macs on the tailnet offering to pair (TCP 7879)
/// while the app is open, and asks the tailnet computers a Mac listed whether MindWheel runs there. What it finds goes
/// into `Guests`, beside what Bonjour and the Mac found.
@MainActor
@Observable
final class MindWheelFinder {
    private(set) var offers: [PairOffer] = []
    private(set) var searching = false
    private(set) var computers: [TailnetComputer]

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var searchedAt: Date?
    @ObservationIgnored private var listener: PairOfferListener?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(app: AppModel) {
        self.app = app
        computers = app.store.loadTailnet()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hidden() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.shown() }
            },
        ]
    }

    /// The app is in front: listen for offers, and ask the tailnet computers when no Mac is connected.
    func shown() {
        if listener == nil {
            let name = UIDevice.current.name
            listener = PairOfferListener(deviceName: { name }, onOffer: { [weak self] o in
                Task { @MainActor in self?.offered(o) }
            })
        }
        listener?.start()
        Task { await search() }
    }

    func hidden() { listener?.stop() }

    func liveOffers(_ now: Date = Date()) -> [PairOffer] { offers.filter { $0.live(now) } }

    func offered(_ o: PairOffer) {
        offers = offers.filter { $0.link.id != o.link.id && $0.live() } + [o]
        remember([TailnetComputer(name: o.link.name, hosts: o.link.hosts)])
        publishOffers()
        let left = o.expiresAt.timeIntervalSinceNow
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, left) * 1_000_000_000) + 500_000_000)
            self?.publishOffers()
        }
    }

    private func publishOffers() {
        offers = liveOffers()
        app?.guests.setFound(.offers, offers.map(\.link))
    }

    /// The tailnet's computers as a Mac listed them, before the ones known earlier.
    func remember(_ list: [TailnetComputer]) {
        guard !list.isEmpty else { return }
        let next = TailnetComputer.remembered(list, before: computers)
        if next != computers {
            computers = next
            app?.store.saveTailnet(next)
        }
    }

    /// Asks every tailnet computer the phone knows whether MindWheel runs there: its certificate and `join.challenge`,
    /// nothing joined. At most once a minute, and only while no Mac is connected, unless `force`d.
    func search(force: Bool = false) async {
        guard !searching, !computers.isEmpty else { return }
        if !force {
            if app?.connection.state.isConnected == true { return }
            if let at = searchedAt, Date().timeIntervalSince(at) < 60 { return }
        }
        searching = true
        defer { searching = false }
        let list = computers
        var found: [MindWheelLink] = []
        await withTaskGroup(of: MindWheelLink?.self) { group in
            for c in list {
                group.addTask { @MainActor in
                    for h in c.hosts {
                        if case .success(var l) = await MindWheelProbe.ask(host: h) {
                            l.hosts = c.hosts
                            return l
                        }
                    }
                    return nil
                }
            }
            for await l in group { if let l { found.append(l) } }
        }
        searchedAt = Date()
        app?.guests.setFound(.probed, found)
    }
}
