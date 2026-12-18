import Foundation
import MindWheelCore

extension AppModel {
    /// Restarts MindWheel on the Mac: `app.restart` while it answers (`force` even with changes not saved there), else
    /// the launcher's `RESTART`, else it says to restart it on the Mac. Returns once it is back or has given up; how it
    /// goes shows in the connection banner.
    func restartMindWheel(force: Bool = false) async {
        connection.restartMac(force: force)
        while connection.restart.busy { try? await Task.sleep(nanoseconds: 300_000_000) }
    }

    /// The Mac's MindWheel instances; nil from a Mac older than instances.
    func instances() async throws -> InstanceList? {
        do {
            return InstanceList.parse(try await call("instances.list"))
        } catch let e as RemoteError where e.isUnknownMethod {
            return nil
        }
    }

    /// Opens the instance `id` on the Mac (`instance.switch`); false when it was open already.
    func switchInstance(_ id: String, name: String) async throws -> Bool {
        try await restarting(id: id, name: name) { InstanceSwitchAnswer.parse(try await self.call("instance.switch", jsonOf(("id", id)))) }.switching
    }

    /// Makes an instance called `name` in the Mac folder `path` (`instance.create`); with `open`, the Mac switches to it.
    func createInstance(name: String, path: String, open: Bool) async throws -> InstanceSwitchAnswer {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await restarting(id: nil, name: n, assumeOnDrop: open) {
            InstanceSwitchAnswer.parse(try await self.call("instance.create", InstanceList.createParams(name: n, path: path, open: open)))
        }
    }

    /// A new, empty folder called `name` in the Mac folder `parent` (`folders.create`).
    func createFolder(name: String, in parent: String) async throws -> FolderListing.Folder? {
        let r = try await call("folders.create", jsonOf(("parent", parent), ("name", name.trimmingCharacters(in: .whitespacesAndNewlines))))
        let f = r.obj("folder")
        guard let path = f.text("path") else { return nil }
        return FolderListing.Folder(name: f.string("name") ?? ProjectLocation.lastSegment(path), path: path, repository: f.bool("repository") == true)
    }

    /// The Mac can close the connection to restart before its answer arrives: that counts as switching.
    private func restarting(id: String?, name: String, assumeOnDrop: Bool = true,
                            _ ask: () async throws -> InstanceSwitchAnswer) async throws -> InstanceSwitchAnswer {
        let wasOpen = connection.rpc.isOpen
        let answer: InstanceSwitchAnswer
        do {
            answer = try await ask()
        } catch let e as RemoteError where wasOpen && assumeOnDrop && (e.code == ErrorCode.offline || e.code == ErrorCode.interrupted) {
            answer = InstanceSwitchAnswer(id: id, switching: true)
        }
        if answer.switching { connection.instanceSwitching(id: answer.id ?? id, name: name) }
        return answer
    }

    /// Asks the Mac for the MindWheels and tailnet computers it finds; an older Mac without it is left alone.
    func lookViaMac(refresh: Bool = false) async {
        guard connection.state.isConnected,
              let r = try? await connection.rpc.call("network.nearby", jsonOf(("refresh", refresh ? true : nil)), timeout: 30) else { return }
        guests.foundByMac(r.objects("mindwheels").compactMap(MindWheelLink.fromNearby))
        finder.remember(r.objects("computers").compactMap(TailnetComputer.from))
    }
}
