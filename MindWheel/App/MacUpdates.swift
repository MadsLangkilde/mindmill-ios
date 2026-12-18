import Foundation
import MindWheelCore
import Observation

/// Updating MindWheel on the Mac from the phone: what the release feed offers, and an update's way from the first step
/// to "updated", through the restart (when the offline overlay stays away). Only on Macs with the `update` feature.
@MainActor
@Observable
final class MacUpdates {
    private(set) var check: MacUpdate.Check?
    private(set) var checking = false
    private(set) var checkError: String?
    private(set) var flow = UpdateFlow()
    /// Where the full-screen progress came from, to say "Done" and go back there.
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored weak var app: AppModel?

    var screenShown: Bool { flow.showsScreen }

    func available(_ app: AppModel) -> Bool { app.hasFeature(MacUpdate.feature) }

    /// Looks at the release feed through the Mac. An update already running there shows its progress.
    func refresh() async {
        guard let app, available(app), !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let c = MacUpdate.Check.parse(try await app.call("app.update.check", timeout: 30))
            check = c
            checkError = nil
            if c.state != "idle", let p = c.progress, !flow.showsScreen {
                flow.started(p.version)
                change { $0.progress(p, now: Date()) }
                watch()
            }
        } catch {
            if !error.isCancellation { checkError = error.userMessage }
        }
    }

    /// Starts the update the check found; the full-screen progress shows at once.
    func install(_ version: String) {
        guard let app else { return }
        change { $0.started(version) }
        watch()
        Task {
            do {
                _ = try await app.call("app.update.install", jsonOf(("version", version)), timeout: 60)
            } catch let e as RemoteError where e.mayHaveArrived {
                change { $0.disconnected(now: Date()) }
            } catch {
                change { $0.failed(version, error.userMessage) }
            }
        }
    }

    func event(_ data: JSONObject) {
        guard let p = MacUpdate.Progress.parse(data) else { return }
        if !flow.showsScreen {
            guard p.phase != .failed else { return }
            flow.started(p.version)
        }
        change { $0.progress(p, now: Date()) }
        watch()
    }

    func connectionChanged(connected: Bool, running: String?) {
        guard flow.showsScreen else { return }
        change { connected ? $0.connected(running: running) : $0.disconnected(now: Date()) }
        if connected, case .done = flow.step { Task { await refresh() } }
    }

    /// Done, or closed after a failure: back to where the user was.
    func close() {
        change { $0.finish() }
        ticker?.cancel()
        ticker = nil
    }

    func tryAgain() {
        guard let v = flow.target else { return }
        install(v)
    }

    private func change(_ f: (inout UpdateFlow) -> Void) {
        var next = flow
        f(&next)
        guard next != flow else { return }
        flow = next
        app?.updateOverlay()
    }

    /// While it restarts: knocks on the Mac every couple of seconds so the phone is back as soon as MindWheel is, and
    /// gives up after a few minutes.
    private func watch() {
        guard ticker == nil else { return }
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, let app = self.app else { return }
                self.change { $0.tick(Date()) }
                if case .restarting = self.flow.step, !app.connection.state.isConnected { app.connection.retryNow() }
                if !self.flow.hidesOverlay { self.ticker = nil; return }
            }
        }
    }
}
