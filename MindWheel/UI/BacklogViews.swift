import MindWheelCore
import SwiftUI

/// Your or everyone's work items; open one to change state, assign, comment.
struct BacklogView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var mine = true
    @State private var query = ""

    var body: some View {
        Loading(key: "\(app.currentScope ?? "")#\(mine)") {
            let r = try await app.call("tracker.items", jsonOf(("scope", app.currentScope), ("mine", mine)))
            return r.objects("items").map(WorkItem.parse)
        } content: { items, _ in
            let shown = items.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || String($0.id).contains(query) }
            List {
                WorkHeaderSections()
                Section {
                    Picker("Whose", selection: $mine) {
                        Text("Mine").tag(true)
                        Text("Everyone's").tag(false)
                    }
                    .pickerStyle(.segmented)
                    FlowLayout {
                        Button { navigate(.runAction(name: "workitem.create", defaults: [:])) } label: { Label("New work item", systemImage: "plus") }
                            .buttonStyle(.borderedProminent)
                        Button { navigate(.pullRequests) } label: { Text("Pull requests") }.buttonStyle(.bordered)
                    }
                }
                Section {
                    if shown.isEmpty { ListEmptyState(text: mine ? "Nothing is assigned to you." : "No work items.") }
                    ForEach(shown) { WorkItemRow(item: $0) }
                }
            }
            .searchable(text: $query, prompt: "Find a work item")
        }
        .navigationTitle("Backlog")
    }
}

struct WorkItemRow: View {
    @Environment(\.navigate) private var navigate
    let item: WorkItem

    var body: some View {
        Button { navigate(.workItem(id: item.id)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "#\(item.id) \(item.title)").foregroundStyle(.primary).multilineTextAlignment(.leading)
                FlowLayout {
                    Chip(text: item.state, color: stateColor)
                    if !item.type.isEmpty { Chip(text: item.type) }
                    if !item.sprintName.isEmpty { Chip(text: item.sprintName) }
                    if !item.assignee.isEmpty { Text(item.assignee).font(.caption).foregroundStyle(.secondary) }
                    ForEach(item.tags, id: \.self) { Chip(text: $0, color: Brand.accent) }
                }
            }
        }
    }

    private var stateColor: Color {
        let s = item.state.lowercased()
        if ["done", "closed", "resolved", "removed"].contains(s) { return Brand.done }
        if ["active", "in progress", "committed", "doing"].contains(s) { return Brand.running }
        return .secondary
    }
}

/// One work item: its details from the tracker, and state, assignee and comments.
struct WorkItemView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let id: Int
    @State private var comment = ""
    @State private var assignee = ""
    @State private var newState = ""
    @State private var busy = false
    @State private var tick = 0

    var body: some View {
        Loading(key: "\(id)", trigger: tick) {
            try await app.runAction("workitem.get", jsonOf(("id", id), ("scope", app.currentScope)))
        } content: { o, _ in
            let item = WorkItem.parse(o.data.obj("item") ?? o.data)
            Form {
                Section {
                    Text(verbatim: "#\(id) \(item.title.isEmpty ? (o.data.string("title") ?? "") : item.title)").font(.title3.bold())
                    FlowLayout {
                        if !item.state.isEmpty { Chip(text: item.state) }
                        if !item.type.isEmpty { Chip(text: item.type) }
                        if !item.sprintName.isEmpty { Chip(text: item.sprintName) }
                        if !item.assignee.isEmpty { Chip(text: item.assignee, systemImage: "person") }
                    }
                }
                if let text = o.data.string("text") ?? o.data.string("description"), !text.isEmpty {
                    Section("Details") { Text(text).textSelection(.enabled) }
                } else if o.speech.count > 0 {
                    Section("Details") { Text(o.speech).textSelection(.enabled) }
                }
                Section("Change") {
                    Button("Assign to me") { update([("assignee", "me")]) }.disabled(busy)
                    FlowLayout {
                        ForEach(["New", "Active", "Resolved", "Done"], id: \.self) { s in
                            Button(s) { update([("state", s)]) }.buttonStyle(.bordered).disabled(busy || s == item.state)
                        }
                    }
                    HStack {
                        TextField("Another state", text: $newState)
                        Button("Set") { update([("state", newState.trimmingCharacters(in: .whitespaces))]) }.disabled(busy || newState.isEmpty)
                    }
                    HStack {
                        TextField("Assign to (name or email)", text: $assignee)
                        Button("Assign") { update([("assignee", assignee.trimmingCharacters(in: .whitespaces))]) }.disabled(busy || assignee.isEmpty)
                    }
                }
                Section("Comment") {
                    TextField("A comment for the tracker", text: $comment, axis: .vertical).lineLimit(2...6)
                    Button("Post comment") { update([("comment", comment.trimmingCharacters(in: .whitespacesAndNewlines))]) { comment = "" } }
                        .disabled(busy || comment.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Section {
                    Button { Task { await app.runAndReport("workitem.implement", jsonOf(("id", id), ("scope", app.currentScope))) } } label: {
                        Label("Implement in a Build session", systemImage: "hammer")
                    }
                    if let url = URL(string: item.url), !item.url.isEmpty {
                        Button { openURL(url) } label: { Label("Open in the tracker", systemImage: "arrow.up.right.square") }
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: "#\(id)"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func update(_ change: [(String, String)], then: @escaping () -> Void = {}) {
        busy = true
        Task {
            var p = jsonOf(("id", id), ("scope", app.currentScope))
            for (k, v) in change { p[k] = .string(v) }
            let o = await app.runAndReport("workitem.update", p)
            busy = false
            if o?.ok == true { then(); tick += 1 }
        }
    }
}
