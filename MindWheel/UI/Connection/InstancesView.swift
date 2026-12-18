import MindWheelCore
import SwiftUI

/// The Mac's MindWheel instances (`instances.list`): which one is open, switching to another (MindWheel restarts on the
/// Mac, so it asks first), and making a new one in a folder picked on the Mac.
struct InstancesView: View {
    @Environment(AppModel.self) private var app
    @State private var confirm: InstanceInfo?
    @State private var problem: String?
    @State private var creating = false

    var body: some View {
        let mac = app.connection.pairedMacName ?? "the Mac"
        Loading(key: "instances") {
            try await app.instances()
        } content: { list, reload in
            List {
                Section {
                    if let list {
                        Text("Each instance is a knowledge base of its own, with its own projects, sessions and factories. One is open on \(mac) at a time.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let problem {
                            Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Brand.needsYou)
                        }
                        if creating {
                            NewInstanceForm(mac: mac) { answer, name in
                                creating = false
                                if !answer.switching {
                                    Task { await reload() }
                                }
                            } cancel: { creating = false }
                        } else {
                            ButtonRow { Button("New instance") { creating = true }.disabled(app.connection.switching != nil) }
                        }
                        if list.instances.isEmpty { ListEmptyState(text: "\(mac) lists no instances.", systemImage: "square.stack.3d.up") }
                    } else {
                        ListEmptyState(text: "MindWheel on \(mac) doesn't have instances yet. Update MindWheel on the Mac to use them.",
                                       systemImage: "square.stack.3d.up")
                    }
                }
                if let list {
                    ForEach(list.instances) { i in
                        Section {
                            InstanceRow(instance: i, mac: mac, open: i.id == list.current, opening: app.connection.switching?.id == i.id,
                                        canSwitch: app.connection.switching == nil) { confirm = i }
                        }
                    }
                }
            }
        }
        .navigationTitle("Instances")
        .confirmationDialog("Open \(confirm?.name ?? "")?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { i in
            Button("Switch") { switchTo(i) }
        } message: { i in
            Text("MindWheel restarts on \(mac) with \(i.name) open, which takes a few seconds. The phone reconnects by itself.")
        }
    }

    private func switchTo(_ i: InstanceInfo) {
        problem = nil
        Task {
            do {
                if try await !app.switchInstance(i.id, name: i.name) {
                    app.bumpRefresh()
                }
            } catch {
                problem = error.userMessage
            }
        }
    }
}

private struct InstanceRow: View {
    let instance: InstanceInfo
    let mac: String
    let open: Bool
    let opening: Bool
    let canSwitch: Bool
    let onSwitch: () -> Void

    var body: some View {
        let i = instance
        let switchable = !open && i.exists && canSwitch
        VStack(alignment: .leading, spacing: 6) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.name).font(.body.weight(.medium))
                    let parts = [i.path.isEmpty ? nil : i.path, i.projects.map { $0 == 1 ? "1 project" : "\($0) projects" }].compactMap { $0 }
                    if !parts.isEmpty {
                        Text(verbatim: parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: "square.stack.3d.up")
            }
            if !i.exists {
                Text("Its folder is gone from \(mac). Find it again or remove it on the Mac.").font(.caption).foregroundStyle(Brand.needsYou)
            }
            FlowLayout {
                if open { Chip(text: "Open on \(mac)", color: Brand.done) }
                else if opening { Chip(text: "Opening…", color: Brand.running) }
                else if switchable { Button("Switch to it", action: onSwitch).buttonStyle(.bordered) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A new instance: its name, its folder on the Mac (picked with `folders.list`, or made there), and whether to open it
/// now. The Mac's `bad_params` message shows as it is.
private struct NewInstanceForm: View {
    @Environment(AppModel.self) private var app
    let mac: String
    let created: (InstanceSwitchAnswer, String) -> Void
    let cancel: () -> Void
    @State private var name = ""
    @State private var path: String?
    @State private var open = false
    @State private var picking = false
    @State private var busy = false
    @State private var tried = false
    @State private var macProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New instance").font(.headline)
            Text("Its knowledge base goes in a folder on \(mac): a new, empty one, or one that holds a knowledge base already.")
                .font(.footnote).foregroundStyle(.secondary)
            TextField("Name *", text: $name).textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 2) {
                Text("Folder").font(.subheadline.weight(.medium))
                if let path {
                    Text(verbatim: path).font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("None chosen yet.").font(.subheadline).foregroundStyle(tried ? Brand.needsYou : .secondary)
                }
            }
            ButtonRow { Button(path == nil ? "Choose a folder" : "Choose another folder") { picking = true } }
            Toggle(isOn: $open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open it now")
                    Text("MindWheel restarts on \(mac) with the new instance open.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let p = macProblem ?? (tried ? InstanceList.createProblem(name: name, path: path) : nil) {
                Label(p, systemImage: "exclamationmark.circle").foregroundStyle(Brand.needsYou)
            }
            ButtonRow {
                Button(busy ? "Creating…" : "Create instance", action: create).buttonStyle(.borderedProminent).disabled(busy)
                Button("Cancel", action: cancel)
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: $picking) {
            InstanceFolderPicker { p in path = p }
        }
    }

    private func create() {
        tried = true
        macProblem = nil
        guard InstanceList.createProblem(name: name, path: path) == nil, let folder = path else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                created(try await app.createInstance(name: name, path: folder, open: open), name.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch let e as RemoteError where e.code == ErrorCode.badParams {
                macProblem = e.message.isEmpty ? "The Mac can't make an instance like this." : e.message
            } catch {
                macProblem = error.userMessage
            }
        }
    }
}

/// Browses the Mac's folders under its home folder (`folders.list`), makes a new one there (`folders.create`), and
/// picks one for an instance.
struct InstanceFolderPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pick: (String) -> Void
    @State private var path: String?
    @State private var newName = ""
    @State private var making = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Loading(key: path ?? "~") {
                FolderListing.parse(try await app.call("folders.list", jsonOf(("path", path))))
            } content: { listing, _ in
                List {
                    Section {
                        Text(verbatim: listing.path).font(.footnote.monospaced()).foregroundStyle(.secondary)
                        Button { pick(listing.path); dismiss() } label: {
                            Text(listing.parent == nil ? "Use the home folder" : "Use \(listing.name)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        if let parent = listing.parent {
                            Button { path = parent } label: {
                                Label { Text("Up").foregroundStyle(.primary) } icon: { Image(systemName: "arrow.up") }
                            }
                        }
                    }
                    Section(listing.parent == nil ? "New folder in the home folder" : "New folder in \(listing.name)") {
                        TextField("Folder name", text: $newName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let problem { Text(problem).font(.footnote).foregroundStyle(Brand.needsYou) }
                        Button(making ? "Making…" : "Make it and use it") { make(in: listing.path) }
                            .disabled(making || newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Section {
                        if listing.folders.isEmpty { ListEmptyState(text: "No folders in here.", systemImage: "folder") }
                        ForEach(listing.folders) { f in
                            Button { path = f.path } label: {
                                Label { Text(f.name).foregroundStyle(.primary) } icon: { Image(systemName: "folder") }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Choose the instance's folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func make(in parent: String) {
        making = true
        problem = nil
        Task {
            defer { making = false }
            do {
                if let f = try await app.createFolder(name: newName, in: parent) {
                    pick(f.path)
                    dismiss()
                }
            } catch {
                problem = error.userMessage
            }
        }
    }
}

/// MindWheel on the active Mac: its instances, and restarting or starting it from the phone.
struct MacMindWheelSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate

    var body: some View {
        if let mac = app.connection.active {
            Section {
                if app.connection.state.isConnected {
                    Button { navigate(.instances) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Instances").foregroundStyle(.primary)
                                if let i = app.connection.lastHello?.instance {
                                    Text("Open: \(i.name)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: { Image(systemName: "square.stack.3d.up") }
                    }
                }
                if app.connection.state.isConnected && app.updates.available(app) {
                    Button { navigate(.updateMindWheel) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Update MindWheel").foregroundStyle(.primary)
                                if let v = app.connection.lastHello?.appVersion { Text("Running \(v)").font(.caption).foregroundStyle(.secondary) }
                            }
                        } icon: { Image(systemName: "arrow.down.circle") }
                    }
                }
                ButtonRow {
                    if app.connection.state.isConnected || canRestartMindWheel(mac, app.connection.state) { RestartMindWheelButton() }
                    StartMindWheelButton()
                }
            } header: {
                Text("MindWheel on \(mac.macName)")
            } footer: {
                if mac.launcherPort == nil && !app.connection.state.isConnected {
                    Text("To start MindWheel from the phone, allow it on \(mac.macName): Settings → General → In the Background.")
                }
            }
        }
    }
}
