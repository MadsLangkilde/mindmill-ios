import MindmillCore
import SwiftUI

/// The user's goals (`goals.list`) by status, and how they are going; each opens to log progress, ask the coach or
/// change its status.
struct GoalsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var tick = 0
    @State private var open: Goal?
    @State private var creating = false
    @State private var showDone = false

    var body: some View {
        Loading(key: "\(tick)") {
            try await app.workData("goals.list").objects("goals").map(Goal.parse)
        } content: { goals, _ in
            List {
                Section {
                    Text("Your goals, and how they are going.").foregroundStyle(.secondary)
                    ButtonRow {
                        Button { creating = true } label: { Label("New goal", systemImage: "plus") }.buttonStyle(.borderedProminent)
                        Button { navigate(.allActions(area: "Reminders and Goals")) } label: { Label("More in Reminders and Goals", systemImage: "bolt") }
                    }
                }
                if goals.isEmpty { ListEmptyState(text: "No goals yet.", systemImage: "flag", detail: "Add one with New goal.") }
                ForEach(["active", "paused"], id: \.self) { s in
                    let list = goals.filter { $0.status == s }
                    if !list.isEmpty {
                        Section(Goal.statusTitle(s)) { ForEach(list) { row($0) } }
                    }
                }
                let other = goals.filter { !["active", "paused"].contains($0.status) }
                if !other.isEmpty {
                    Section {
                        DisclosureGroup("Achieved and dropped · \(other.count)", isExpanded: $showDone) {
                            ForEach(other) { row($0) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Goals")
        .sheet(item: $open) { g in GoalSheet(goal: g) { tick += 1 } }
        .sheet(isPresented: $creating) { NewGoalSheet { tick += 1 } }
    }

    private func row(_ g: Goal) -> some View {
        Button { open = g } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(g.title).font(.body.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                FlowLayout {
                    if !g.horizon.isEmpty { Chip(text: g.horizon, systemImage: "calendar") }
                    if g.status != "active" { StatusChip(text: Goal.statusTitle(g.status), status: g.status == "achieved" ? .done : .idle) }
                    if g.openSuggestions > 0 {
                        StatusChip(text: g.openSuggestions == 1 ? "1 suggestion" : "\(g.openSuggestions) suggestions", status: .needsYou)
                    }
                }
                if let p = g.lastProgress {
                    Text(p).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading).lineLimit(3)
                }
            }
        }
    }
}

/// One goal: log progress, ask the coach, set its status, show it on the Mac, or delete it (asking first).
private struct GoalSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let goal: Goal
    var changed: () -> Void
    @State private var progress = ""
    @State private var question = ""
    @State private var coachSaid: String?
    @State private var busy = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(goal.title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    FlowLayout {
                        if !goal.horizon.isEmpty { Chip(text: goal.horizon, systemImage: "calendar") }
                        Chip(text: Goal.statusTitle(goal.status))
                        if goal.openSuggestions > 0 {
                            StatusChip(text: goal.openSuggestions == 1 ? "1 suggestion from the coach" : "\(goal.openSuggestions) suggestions from the coach", status: .needsYou)
                        }
                    }
                    if let p = goal.lastProgress {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Latest progress").font(.caption).foregroundStyle(.secondary)
                            Text(p)
                        }
                    }
                }
                Section("Log progress") {
                    TextField("What moved?", text: $progress, axis: .vertical).lineLimit(2...6)
                    Button("Log progress") {
                        run("goal.progress", jsonOf(("id", goal.id), ("text", trimmed(progress)))) { progress = ""; changed() }
                    }
                    .disabled(busy || trimmed(progress).isEmpty)
                }
                Section {
                    TextField("Ask the coach something", text: $question, axis: .vertical).lineLimit(2...6)
                    Button("Ask the coach") {
                        run("goal.coach", jsonOf(("id", goal.id), ("text", trimmed(question)))) { question = "" }
                    }
                    .disabled(busy || trimmed(question).isEmpty)
                    if let coachSaid { Label(coachSaid, systemImage: "checkmark.circle").foregroundStyle(Brand.done) }
                } header: {
                    Text("Coach")
                } footer: {
                    Text("The coach answers with the goal on the Mac.")
                }
                Section("Status") {
                    FlowLayout {
                        ForEach(Goal.statuses, id: \.0) { s in
                            Button(s.1) { run("goal.status", jsonOf(("id", goal.id), ("status", s.0))) { changed(); dismiss() } }
                                .buttonStyle(.bordered)
                                .disabled(busy || s.0 == goal.status)
                        }
                    }
                }
                Section {
                    Button { Task { await app.runAndReport("app.show", jsonOf(("screen", "goals"), ("id", goal.id))) } } label: {
                        Label("Show on the Mac", systemImage: "macwindow")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete goal", systemImage: "trash") }
                }
            }
            .navigationTitle("Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Delete \(goal.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    busy = true
                    Task {
                        let o = await app.runAfterYes("goal.delete", jsonOf(("id", goal.id)))
                        busy = false
                        if o?.ok == true { changed(); dismiss() }
                    }
                }
            } message: {
                Text("The goal and its progress go away.")
            }
        }
        .workSheetChrome()
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func run(_ action: String, _ params: JSONObject, then: @escaping () -> Void) {
        busy = true
        Task {
            let o = await app.runAndReport(action, params)
            busy = false
            if o?.ok == true {
                if action == "goal.coach" { coachSaid = o?.speech }
                then()
            }
        }
    }
}

private struct NewGoalSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var created: () -> Void
    @State private var title = ""
    @State private var horizon = ""
    @State private var why = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Title", text: $title, axis: .vertical).lineLimit(1...3) }
                Section {
                    TextField("By when (optional)", text: $horizon)
                    TextField("Why it matters (optional)", text: $why, axis: .vertical).lineLimit(2...6)
                }
            }
            .navigationTitle("New goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { Task { await add() } }.disabled(busy || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .workSheetChrome()
    }

    private func add() async {
        busy = true
        defer { busy = false }
        let h = horizon.trimmingCharacters(in: .whitespaces), w = why.trimmingCharacters(in: .whitespacesAndNewlines)
        let o = await app.runAndReport("goal.create", jsonOf(("title", title.trimmingCharacters(in: .whitespacesAndNewlines)),
                                                            ("horizon", h.isEmpty ? nil : h), ("why", w.isEmpty ? nil : w)))
        if o?.ok == true {
            created()
            dismiss()
        }
    }
}
