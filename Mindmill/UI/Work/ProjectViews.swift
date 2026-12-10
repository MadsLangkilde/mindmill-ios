import MindmillCore
import SwiftUI

/// The Mac's projects with their locations and scopes (`projects.config.get`); each opens the editor.
struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate

    var body: some View {
        Loading {
            ProjectsConfig.parse(try await app.call("projects.config.get"))
        } content: { cfg, _ in
            List {
                Section {
                    Text("A project has locations, the folders on the Mac its code is in, and scopes: one for the whole project and one per app or part."
                         + (cfg.scopeTitle(cfg.current).map { " Current on the Mac: \($0)." } ?? ""))
                        .foregroundStyle(.secondary)
                    ButtonRow {
                        Button { navigate(.projectEditor(id: nil)) } label: { Label("New project", systemImage: "plus") }.buttonStyle(.borderedProminent)
                        Button { navigate(.sharingDefaults()) } label: { Label("Private and shared", systemImage: "lock") }
                    }
                    if cfg.projects.isEmpty { ListEmptyState(text: "No projects yet. Make one to give sessions their folders.", systemImage: "folder") }
                }
                ForEach(cfg.projects) { p in
                    Section { ProjectCard(project: p, current: cfg.current) }
                }
            }
        }
        .navigationTitle("Projects")
    }
}

private struct ProjectCard: View {
    @Environment(\.navigate) private var navigate
    let project: ProjectInfo
    let current: String?

    var body: some View {
        Button { navigate(.projectEditor(id: project.id)) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "folder.fill").font(.title2).foregroundStyle(Brand.accent).frame(width: 32)
                VStack(alignment: .leading, spacing: 6) {
                    Text(project.title).font(.headline).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Text("\(plural(project.locations.count, "location")) · \(plural(project.scopes.count, "scope"))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    ForEach(project.locations, id: \.path) { l in
                        Text(verbatim: "\(l.name): \(l.path)" + (l.exists ? "" : " (missing on the Mac)"))
                            .font(.caption)
                            .foregroundStyle(l.exists ? Color.secondary : Brand.needsYou)
                            .multilineTextAlignment(.leading)
                    }
                    FlowLayout {
                        ForEach(project.scopes, id: \.key) { s in
                            if s.id == current { StatusChip(text: "\(s.title) · on the Mac", status: .done) }
                            else { Chip(text: s.wide ? "\(s.title) · whole project" : s.title) }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        }
    }
}

private func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)" + (n == 1 ? "" : "s") }

/// Makes or changes a project: its title, its locations (folders picked on the Mac with `folders.list`, each named),
/// and its scopes (which locations each works on, which scopes it also shows, which it reads knowledge from, and
/// which one is project-wide). Removing a scope asks first; it is deleted on save. The Mac's `bad_params` message
/// shows as it is.
struct ProjectEditorView: View {
    @Environment(AppModel.self) private var app
    let id: String?

    var body: some View {
        Loading(key: id ?? "") {
            ProjectsConfig.parse(try await app.call("projects.config.get"))
        } content: { cfg, _ in
            if let id, cfg.project(id) == nil {
                List { ListEmptyState(text: "This project isn't on the Mac any more.", systemImage: "folder.badge.questionmark") }
            } else {
                ProjectEditorForm(id: id, config: cfg)
            }
        }
        .navigationTitle(id == nil ? "New project" : "Edit project")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProjectEditorForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String?
    let config: ProjectsConfig
    @State private var base: ProjectInfo?
    @State private var draft: ProjectDraft
    @State private var changedOnMac: ProjectInfo?
    @State private var saving = false
    @State private var macProblem: String?
    @State private var saveError: String?
    @State private var showLocal = false
    @State private var picking = false
    @State private var removing: ProjectScope?

    init(id: String?, config: ProjectsConfig) {
        self.id = id
        self.config = config
        let loaded = config.project(id)
        _base = State(initialValue: loaded)
        _draft = State(initialValue: loaded.map(ProjectDraft.from) ?? ProjectDraft.new())
    }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    if let fresh = changedOnMac {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("This project changed on the Mac. Reload to see it; your changes here are dropped.")
                            ButtonRow {
                                Button("Reload") { base = fresh; draft = ProjectDraft.from(fresh); changedOnMac = nil }
                                Button("Keep mine") { changedOnMac = nil }
                            }
                        }
                    }
                    if let macProblem { Label(macProblem, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
                    let problems = draft.problems()
                    if showLocal && !problems.isEmpty { WorkProblems(problems: problems) }
                    if let saveError { Label(saveError, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
                    TextField("Title", text: Binding(get: { draft.title }, set: { draft = draft.withTitle($0) })).font(.headline)
                    if draft.isNew {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Id (optional)", text: Binding(get: { draft.newId }, set: { draft = draft.withNewId($0) }))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Text("The project's folder name. Left empty, it comes from the title. It can't change later.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let pid = draft.id {
                        Text(verbatim: "Id: \(pid)").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .id("top")

                locations
                Section {
                    Text("One scope shows everything in the project; add one per app or part, each working on some of the locations.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if draft.wideScope == nil {
                        Text("No scope is project-wide yet: saving adds one called Overview.").font(.subheadline)
                    }
                } header: {
                    Text("Scopes")
                }
                ForEach(draft.scopes, id: \.key) { s in scopeSection(s) }
                Section {
                    Button { draft = draft.addScope() } label: { Label("Add a scope", systemImage: "plus") }
                }

                Section {
                    Button {
                        Task { await save(); if macProblem != nil || saveError != nil || !draft.problems().isEmpty { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
                    } label: {
                        HStack {
                            if saving { ProgressView() }
                            Text(saving ? "Saving…" : draft.isNew ? "Create project" : "Save")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    let gone = draft.removedScopes(base)
                    if !gone.isEmpty {
                        Text("Saving deletes \(gone.map(\.title).joined(separator: ", ")); \(gone.count == 1 ? "its" : "their") entries move to \(draft.wideScope?.title ?? "the project-wide scope").")
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(draft.isNew ? "Create" : "Save") {
                        Task { await save(); if macProblem != nil || saveError != nil || !draft.problems().isEmpty { withAnimation { proxy.scrollTo("top", anchor: .top) } } }
                    }
                    .disabled(saving)
                }
            }
        }
        .onChange(of: config) { _, cfg in
            guard let id, let loaded = cfg.project(id), loaded != base else { return }
            if draft == base.map(ProjectDraft.from) {
                base = loaded
                draft = ProjectDraft.from(loaded)
            } else {
                changedOnMac = loaded
            }
        }
        .sheet(isPresented: $picking) {
            FolderPicker { path, repository in draft = draft.addLocation(path, repository: repository) }
        }
        .confirmationDialog(removeTitle, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { s in
            Button("Remove", role: .destructive) { draft = draft.removeScope(s.key) }
        } message: { s in
            Text(removeMessage(s))
        }
    }

    private var removeTitle: String {
        let t = removing?.title.trimmingCharacters(in: .whitespaces) ?? ""
        return t.isEmpty ? "Remove this scope?" : "Remove the scope \(t)?"
    }

    private func removeMessage(_ s: ProjectScope) -> String {
        guard s.id != nil else { return "It hasn't been saved yet." }
        let into = draft.wideScope.map { $0.key == s.key ? nil : $0.title } ?? nil
        let entries = s.entries.map { $0 == 1 ? "Its 1 entry moves" : "Its \($0) entries move" } ?? "Its entries move"
        return "When you save, it is deleted. \(entries) to \(into ?? "the project-wide scope"). Sessions and settings that use it lose it."
    }

    // MARK: Locations

    private var locations: some View {
        Section {
            Text("The folders on the Mac the project's code is in, each with a name.").font(.subheadline).foregroundStyle(.secondary)
            if draft.locations.isEmpty { ListEmptyState(text: "No locations yet.", systemImage: "folder") }
            ForEach(draft.locations, id: \.path) { l in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Name", text: Binding(get: { l.name }, set: { draft = draft.renameLocation(l.path, $0) }))
                        Button(role: .destructive) { draft = draft.removeLocation(l.path) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(l.name)")
                    }
                    if showLocal && l.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Needs a name.").font(.caption).foregroundStyle(Brand.needsYou)
                    }
                    Text(verbatim: l.path + (l.repository ? " · Git repository" : "") + (l.exists ? "" : " · missing on the Mac"))
                        .font(.caption)
                        .foregroundStyle(l.exists ? Color.secondary : Brand.needsYou)
                }
            }
            Button { picking = true } label: { Label("Add a location", systemImage: "folder.badge.plus") }
        } header: {
            Text("Locations")
        }
    }

    // MARK: Scopes

    private func scopeSection(_ s: ProjectScope) -> some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                TextField("Scope title", text: Binding(get: { s.title }, set: { draft = draft.renameScope(s.key, $0) }))
                Button(role: .destructive) { removing = s } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(!draft.canRemove(s.key))
                    .accessibilityLabel("Remove \(s.title.isEmpty ? "scope" : s.title)")
            }
            Text([s.id.map { "Id: \($0)" } ?? "New: its id comes from the title",
                  s.entries.map { "\($0) \($0 == 1 ? "entry" : "entries")" }].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            WorkToggle(title: "Project-wide",
                       detail: s.wide ? "Shows everything in the project. Make another scope project-wide to change this." : "Show everything in the project.",
                       isOn: Binding(get: { s.wide }, set: { if $0 { draft = draft.setWide(s.key) } }))
                .disabled(s.wide)
            chips("Works on", empty: draft.locations.isEmpty ? "Add a location first." : nil) {
                ForEach(draft.locations, id: \.path) { l in
                    WorkPickChip(title: l.name.isEmpty ? l.path : l.name, on: s.paths.contains(l.path)) { draft = draft.togglePath(s.key, l.path) }
                }
            }
            if !s.wide {
                let includable = draft.includable(s.key)
                chips("Also shows", empty: includable.isEmpty ? "Other scopes of the project show here once they are saved." : nil) {
                    ForEach(includable, id: \.key) { o in
                        if let oid = o.id {
                            WorkPickChip(title: o.title, on: s.includes.contains(oid)) { draft = draft.toggleInclude(s.key, oid) }
                        }
                    }
                }
            }
            let readable = draft.readable(s.key, all: config.allScopes)
            chips("Reads knowledge from", empty: readable.isEmpty ? "No other saved scopes yet." : nil) {
                ForEach(readable) { r in
                    let label = r.project == draft.id || (draft.isNew && r.project.isEmpty) || r.projectTitle == r.title ? r.title : "\(r.projectTitle) · \(r.title)"
                    WorkPickChip(title: label, on: s.related.contains(r.id)) { draft = draft.toggleRelated(s.key, r.id) }
                }
            }
        } header: {
            Text(s.title.trimmingCharacters(in: .whitespaces).isEmpty ? "New scope" : s.title)
        }
    }

    private func chips<C: View>(_ title: String, empty: String?, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            if let empty { Text(empty).font(.caption).foregroundStyle(.secondary) }
            FlowLayout { content() }
        }
        .padding(.vertical, 2)
    }

    private func save() async {
        showLocal = true
        saveError = nil
        macProblem = nil
        guard draft.problems().isEmpty else { return }
        saving = true
        defer { saving = false }
        do {
            _ = try await app.call("projects.config.save", draft.forSave())
            let t = draft.title.trimmingCharacters(in: .whitespaces)
            app.done(draft.isNew ? "Created \(t)." : "Saved \(t).")
            try? await app.connection.refreshState()
            app.bumpRefresh()
            dismiss()
        } catch let e as RemoteError where e.code == ErrorCode.badParams {
            macProblem = e.message.isEmpty ? "The Mac can't save the project like this." : e.message
        } catch {
            saveError = error.userMessage
        }
    }
}

/// Browses the Mac's folders under its home folder (`folders.list`) and picks one.
private struct FolderPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let pick: (String, Bool) -> Void
    @State private var path: String?
    @State private var repository = false

    var body: some View {
        NavigationStack {
            Loading(key: path ?? "~") {
                FolderListing.parse(try await app.call("folders.list", jsonOf(("path", path))))
            } content: { listing, _ in
                List {
                    Section {
                        Text(verbatim: listing.path).font(.footnote.monospaced()).foregroundStyle(.secondary)
                        Button { pick(listing.path, repository); dismiss() } label: {
                            Text(listing.parent == nil ? "Use the home folder" : "Use \(listing.name)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        if let parent = listing.parent {
                            Button { path = parent; repository = false } label: {
                                Label { Text("Up").foregroundStyle(.primary) } icon: { Image(systemName: "arrow.up") }
                            }
                        }
                    }
                    Section {
                        if listing.folders.isEmpty { ListEmptyState(text: "No folders in here.", systemImage: "folder") }
                        ForEach(listing.folders) { f in
                            Button { path = f.path; repository = f.repository } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.name).foregroundStyle(.primary)
                                        if f.repository { Text("Git repository").font(.caption).foregroundStyle(.secondary) }
                                    }
                                } icon: {
                                    Image(systemName: f.repository ? "folder.badge.gearshape" : "folder")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Choose a folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .workSheetChrome()
    }
}
