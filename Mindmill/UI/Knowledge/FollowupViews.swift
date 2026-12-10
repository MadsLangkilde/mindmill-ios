import MindmillCore
import SwiftUI

/// Open follow-ups: on you, waiting on others, or all. Close, drop or note them, change who and when, and merge the
/// ones that say the same.
struct FollowupsView: View {
    @Environment(AppModel.self) private var app
    let filter: String
    @State private var chosen: FollowupFilter?
    @State private var creating = false
    @State private var editing: EntrySummary?
    @State private var merging: MergeChoice?
    @State private var tick = 0

    private var current: FollowupFilter { chosen ?? FollowupFilter.of(filter) }

    struct MergeChoice: Identifiable {
        let entry: EntrySummary
        let all: [EntrySummary]
        var id: String { entry.id }
    }

    var body: some View {
        Loading(key: "\(current.rawValue)#\(app.currentScope ?? "")#\(tick)") {
            try await app.runAction("followups.list", jsonOf(("filter", current.rawValue), ("scope", app.currentScope)))
        } content: { outcome, reload in
            let entries = EntrySummary.list(outcome.data)
            let pairs = Followups.likelyDuplicates(entries)
            List {
                Section {
                    FlowLayout {
                        ForEach(FollowupFilter.allCases, id: \.self) { f in
                            ChoicePill(f.title, selected: current == f) { chosen = f }
                        }
                    }
                    ButtonRow {
                        Button { creating = true } label: { Label("New follow-up", systemImage: "plus") }
                        Button { Task { await app.runAndReport("followups.duplicates", jsonOf(("scope", app.currentScope))) } } label: {
                            Label("Find duplicates", systemImage: "square.on.square")
                        }
                        Button { Task { await app.runAndReport("followups.check", jsonOf(("scope", app.currentScope))) } } label: {
                            Label("Check for answers", systemImage: "checkmark.message")
                        }
                    }
                }
                if !outcome.ok {
                    Section { Label(outcome.speech, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
                }
                if !pairs.isEmpty {
                    Section {
                        ForEach(pairs) { p in DuplicatePairRow(pair: p) { keep, other in merge(keep: keep, other: other, reload) } }
                    } header: {
                        SectionTitle(text: "Possible duplicates", count: pairs.count)
                    }
                }
                Section {
                    if entries.isEmpty && outcome.ok {
                        ListEmptyState(text: current.emptyText, systemImage: "checkmark.circle")
                        Button("New follow-up") { creating = true }
                    }
                    ForEach(entries) { e in
                        FollowupRow(entry: e,
                                    update: { params in update(params, reload) },
                                    edit: { editing = e },
                                    merge: { merging = MergeChoice(entry: e, all: entries) })
                    }
                }
            }
        }
        .navigationTitle("Follow-ups")
        .sheet(isPresented: $creating) { NewFollowupSheet { tick += 1 } }
        .sheet(item: $editing) { e in FollowupDetailsSheet(entry: e) { tick += 1 } }
        .sheet(item: $merging) { m in
            MergeFollowupSheet(entry: m.entry, all: m.all) { target in
                Task {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    merge(keep: target.id, other: m.entry.id) { tick += 1 }
                }
            }
        }
    }

    private func update(_ params: JSONObject, _ reload: @escaping () async -> Void) {
        Task {
            await app.runAndReport("followup.update", params)
            await reload()
        }
    }

    private func merge(keep: String, other: String, _ reload: @escaping () async -> Void) {
        Task {
            let o = await app.runAndReport("followup.merge", jsonOf(("keep", keep), ("other", other)))
            if o?.ok == true { await reload() }
        }
    }
}

struct FollowupRow: View {
    @Environment(\.navigate) private var navigate
    let entry: EntrySummary
    let update: (JSONObject) -> Void
    let edit: () -> Void
    let merge: () -> Void
    @State private var noting = false
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { navigate(.entry(id: entry.id)) } label: {
                Text(entry.title).font(.body.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            FlowLayout {
                if let d = Followups.due(entry, today: Followups.day(Date())), d != .later, let due = entry.field("due") {
                    StatusChip(text: d == .overdue ? "Overdue \(due)" : "Due today", status: .needsYou)
                }
                if let k = entry.field("kind") { Chip(text: humanize(k)) }
                ForEach(entry.tags, id: \.self) { Chip(text: "#\($0)", color: Brand.accent) }
            }
            let meta = [entry.field("owner").map { "Owner: \($0)" }, entry.field("waiting_on").map { "Waiting on: \($0)" },
                        entry.field("due").map { "Due \($0)" }].compactMap { $0 }.joined(separator: " · ")
            if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            ButtonRow {
                Button { update(jsonOf(("id", entry.id), ("status", "done"))) } label: { Label("Done", systemImage: "checkmark") }
                Button { update(jsonOf(("id", entry.id), ("status", "dropped"))) } label: { Label("Drop", systemImage: "xmark") }
                Button { noting.toggle() } label: { Label("Note", systemImage: "text.badge.plus") }
                Menu {
                    Button { edit() } label: { Label("Owner, due, tags…", systemImage: "slider.horizontal.3") }
                    Button { merge() } label: { Label("Merge into…", systemImage: "arrow.triangle.merge") }
                    Button { navigate(.entry(id: entry.id)) } label: { Label("Open", systemImage: "doc.text") }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
            .controlSize(.small)
            if noting {
                TextField("A line under Updates", text: $note, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
                FlowLayout {
                    Button("Add note") {
                        update(jsonOf(("id", entry.id), ("note", note.trimmingCharacters(in: .whitespacesAndNewlines))))
                        note = ""
                        noting = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel") { noting = false }.buttonStyle(.bordered)
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Two follow-ups that seem to say the same, and which to keep.
struct DuplicatePairRow: View {
    let pair: Followups.Pair
    let merge: (_ keep: String, _ other: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(pair.a.title, systemImage: "1.circle").fixedSize(horizontal: false, vertical: true)
            Label(pair.b.title, systemImage: "2.circle").fixedSize(horizontal: false, vertical: true)
            ButtonRow {
                Button("Keep 1, merge 2 into it") { merge(pair.a.id, pair.b.id) }
                Button("Keep 2, merge 1 into it") { merge(pair.b.id, pair.a.id) }
            }
            .controlSize(.small)
        }
        .font(.subheadline)
    }
}

/// Which follow-up to merge this one into, the most alike first.
struct MergeFollowupSheet: View {
    @Environment(\.dismiss) private var dismiss
    let entry: EntrySummary
    let all: [EntrySummary]
    let pick: (EntrySummary) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("“\(entry.title)” goes into the one you pick; its notes and updates are kept there.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section {
                    let targets = Followups.mergeTargets(for: entry, in: all)
                    if targets.isEmpty { ListEmptyState(text: "No other open follow-ups.") }
                    ForEach(targets, id: \.entry.id) { t in
                        Button {
                            dismiss()
                            pick(t.entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.entry.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                let meta = Followups.meta(t.entry)
                                if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary) }
                                if t.score >= 0.6 { Chip(text: "Likely the same", color: Brand.running) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Merge into…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Who owns a follow-up, who it waits on, when it's due, and its tags.
struct FollowupDetailsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let entry: EntrySummary
    let saved: () -> Void
    @State private var owner = ""
    @State private var waitingOn = ""
    @State private var hasDue = false
    @State private var due = Date()
    @State private var tags: [String] = []
    @State private var busy = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(entry.title).font(.headline) }
                Section("Owner") { TextField("Owner (leave empty for you)", text: $owner) }
                Section("Waiting on") { TextField("Who it waits on", text: $waitingOn) }
                Section("Due") {
                    Toggle("Has a due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                }
                Section("Tags") { TagEditor(tags: $tags) }
            }
            .navigationTitle("Follow-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(busy) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                owner = entry.field("owner") ?? ""
                waitingOn = entry.field("waiting_on") ?? ""
                if let d = entry.field("due").flatMap({ Followups.date($0) }) { due = d; hasDue = true }
                tags = entry.tags
            }
        }
    }

    private func save() {
        guard let p = Followups.detailChanges(entry, owner: owner, waitingOn: waitingOn, due: hasDue ? Followups.day(due) : "", tags: tags) else {
            dismiss()
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                _ = try await app.call("entry.save", p)
                app.done("Saved.")
                saved()
                dismiss()
            } catch {
                app.done("Not saved: \(error.userMessage)", error: true)
            }
        }
    }
}

struct NewFollowupSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let created: () -> Void
    @State private var title = ""
    @State private var kind = "action"
    @State private var owner = ""
    @State private var hasDue = false
    @State private var due = Date()
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("What needs doing or answering") {
                    TextField("Title", text: $title, axis: .vertical).lineLimit(1...5)
                    Picker("Kind", selection: $kind) {
                        Text("Action").tag("action")
                        Text("Question").tag("question")
                    }
                    .pickerStyle(.segmented)
                }
                Section("More options") {
                    TextField("Owner (leave empty for you)", text: $owner)
                    Toggle("Has a due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                }
            }
            .navigationTitle("New follow-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(busy || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func add() {
        busy = true
        let o = owner.trimmingCharacters(in: .whitespaces)
        Task {
            let r = await app.runAndReport("followup.create", jsonOf(("title", title.trimmingCharacters(in: .whitespacesAndNewlines)), ("kind", kind),
                                                                    ("owner", o.isEmpty ? nil : o), ("due", hasDue ? Followups.day(due) : nil),
                                                                    ("scope", app.currentScope)))
            busy = false
            if r?.ok == true {
                created()
                dismiss()
            }
        }
    }
}
