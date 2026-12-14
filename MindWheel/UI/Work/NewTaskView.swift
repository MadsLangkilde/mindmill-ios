import MindWheelCore
import SwiftUI

/// New tasks without a session (`work.create`): each line becomes a work item in the project's tracker, assigned to
/// the user, as tasks or bugs, and can go first in one of the project's factories. What the Mac did shows under the
/// top bar; the form stays for more.
struct NewTaskView: View {
    @Environment(AppModel.self) private var app
    var presetScope: String?
    var presetFactory: String?
    @State private var scope: String?
    @State private var placed = false
    @State private var text = ""
    @State private var kind = QuickWork.Kind.pbi
    @State private var details = ""
    @State private var factory: String?
    @State private var start = false
    @State private var loaded: [Factory]?
    @State private var factoriesProblem: String?
    @State private var creating = false

    private static let cacheKey = "newTask.factories"

    private var all: [Factory]? { loaded ?? app.lastLoaded[Self.cacheKey] as? [Factory] }
    private var factories: [Factory] { QuickWork.factories(all ?? [], scope: scope, scopes: app.scopes) }
    private var chosen: Factory? { factories.first { $0.id == factory } }
    private var titles: [String] { QuickWork.titles(text) }

    var body: some View {
        List {
            if !app.quickWork {
                ListEmptyState(text: "This Mac can't make tasks from the phone yet.", systemImage: "arrow.down.circle",
                               detail: "Update MindWheel on the Mac, or start a session and ask for them there.")
            } else {
                if !app.scopes.isEmpty { projectSection }
                tasksSection
                if titles.count == 1 {
                    Section("Description") {
                        TextField("What it is about, steps, links (optional)", text: $details, axis: .vertical)
                            .lineLimit(3...8)
                            .disabled(creating)
                    }
                }
                factorySection
                Section { createButton }
            }
        }
        .navigationTitle("New task")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.refresh) { await loadFactories() }
        .onAppear { place() }
    }

    private var projectSection: some View {
        Section("Project") {
            ForEach(Scopes.grouped(app.scopes)) { g in
                VStack(alignment: .leading, spacing: 6) {
                    if let t = g.title { Text(t).font(.footnote).foregroundStyle(.secondary) }
                    FlowLayout {
                        ForEach(g.scopes) { s in
                            WorkPickChip(title: g.title != nil && s.wide ? "Whole project" : s.title, on: s.id == scope, enabled: !creating) {
                                pickScope(s.id)
                            }
                            .accessibilityLabel(Scopes.label(s))
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var tasksSection: some View {
        Section {
            FlowLayout(spacing: 8) {
                ForEach(QuickWork.Kind.allCases, id: \.self) { k in
                    if k == kind {
                        Button { kind = k } label: { Label(k.title, systemImage: symbol(k)) }.buttonStyle(.borderedProminent)
                            .accessibilityAddTraits(.isSelected)
                    } else {
                        Button { kind = k } label: { Label(k.title, systemImage: symbol(k)) }.buttonStyle(.bordered)
                    }
                }
            }
            .labelStyle(.titleAndIcon)
            .disabled(creating)
            .padding(.vertical, 2)
            TextField(kind == .bug ? "What's wrong, one bug per line" : "What to do, one task per line", text: $text, axis: .vertical)
                .lineLimit(3...12)
                .disabled(creating)
        } header: {
            Text("Tasks")
        } footer: {
            Text(titles.count > 1 ? "\(titles.count) work items, one per line, assigned to you." : "Each line becomes a work item, assigned to you.")
        }
    }

    private var factorySection: some View {
        Section {
            if let all {
                FlowLayout {
                    WorkPickChip(title: "Don't queue", on: chosen == nil, enabled: !creating) { factory = nil }
                    ForEach(factories) { f in
                        WorkPickChip(title: f.name, on: f.id == factory, enabled: !creating) { factory = f.id }
                    }
                }
                .padding(.vertical, 2)
                if factories.isEmpty {
                    Text(all.isEmpty ? "There are no factories yet." : "No factory works in this project.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if let factoriesProblem {
                ErrorRetry(message: factoriesProblem) { Task { await loadFactories() } }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for the project's factories…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let f = chosen {
                Text("\(f.name) takes \(titles.count > 1 ? "them" : "it") first, before what its rules pick.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if QuickWork.offersStart(factoryStatus: f.status) {
                    WorkToggle(title: f.isPaused ? "Resume it" : "Start it",
                               detail: "\(f.statusTitle): it takes work only while it runs.", isOn: $start)
                        .disabled(creating)
                }
            }
        } header: {
            Text("Queue in a factory")
        }
    }

    @ViewBuilder
    private var createButton: some View {
        if creating {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(titles.count > 1 ? "Creating \(titles.count) work items…" : "Creating the work item…").foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } else {
            Button(action: create) {
                Text(QuickWork.createTitle(text, kind: kind)).fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(titles.isEmpty)
        }
    }

    private func symbol(_ k: QuickWork.Kind) -> String { k == .bug ? "ladybug" : "checklist" }

    /// Where the form starts: the project given or the phone's, and the factory it was opened from (in a project it
    /// works in) once the factories are known.
    private func place() {
        if scope == nil { scope = presetScope ?? app.currentScope }
        guard !placed, let all else { return }
        placed = true
        guard let preset = presetFactory else { return }
        let f = all.first { $0.id == preset }
        if presetScope == nil { scope = QuickWork.startScope(current: scope, factory: f, scopes: app.scopes) }
        factory = QuickWork.kept(preset, in: factories)
    }

    private func pickScope(_ id: String) {
        scope = id
        factory = QuickWork.kept(factory, in: factories)
    }

    private func loadFactories() async {
        do {
            let list = try await app.workData("factories.status").objects("factories").map(Factory.parse)
            app.lastLoaded[Self.cacheKey] = list
            loaded = list
            factoriesProblem = nil
            place()
            factory = QuickWork.kept(factory, in: factories)
        } catch {
            if !error.isCancellation && all == nil { factoriesProblem = error.userMessage }
        }
    }

    private func create() {
        let lines = titles
        guard !creating, !lines.isEmpty else { return }
        let target = chosen
        let p = QuickWork.params(scope: scope, text: text, kind: kind, description: details,
                                 factory: target.map { (id: $0.id, status: $0.status) }, start: start)
        creating = true
        Task {
            defer { creating = false }
            do {
                let r = QuickWorkResult.parse(try await app.call("work.create", p, timeout: 120))
                app.show(r.text, error: r.isProblem)
                guard !r.created.isEmpty else { return }
                text = r.failed.map(\.title).joined(separator: "\n")
                details = ""
                start = false
                app.bumpRefresh()
                if let target { await app.board(target.id).load(app) }
            } catch {
                app.problem(error)
            }
        }
    }
}
