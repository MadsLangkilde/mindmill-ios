import MindmillCore
import SwiftUI

/// A knowledge section (Facts, Decisions…), searchable and filtered by tags; for Facts also the proposed facts
/// waiting for a yes or no.
struct EntriesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let section: String
    let proposed: Bool
    @State private var showProposed: Bool?
    @State private var query = ""
    @State private var searched = ""
    @State private var picked: Set<String> = []
    @State private var deciding: Set<String> = []

    private var isProposed: Bool { showProposed ?? proposed }

    var body: some View {
        Loading(key: "\(section)#\(isProposed)#\(searched)#\(app.currentScope ?? "")") {
            if isProposed {
                return EntrySummary.list(try await app.call("facts.proposed", jsonOf(("scope", app.currentScope))))
            }
            return EntrySummary.list(try await app.call("entries.list", jsonOf(("scope", app.currentScope), ("section", section),
                                                                              ("query", searched.isEmpty ? nil : searched), ("limit", 200))))
        } content: { entries, reload in
            let typed = query.trimmingCharacters(in: .whitespaces)
            let matching = entries.filter { typed.isEmpty || $0.title.localizedCaseInsensitiveContains(typed) || $0.summary.localizedCaseInsensitiveContains(typed) || !searched.isEmpty }
            let shown = Tags.filter(matching, picked: picked)
            List {
                Section {
                    if section == "facts" {
                        FlowLayout {
                            ChoicePill("Facts", selected: !isProposed) { showProposed = false }
                            ChoicePill("Proposed", selected: isProposed) { showProposed = true }
                        }
                    }
                    if !isProposed {
                        ButtonRow {
                            Button { navigate(.newEntry(section: section)) } label: { Label(section == "notes" ? "Write a note" : "New", systemImage: "plus") }
                            if section == "facts" {
                                Button { navigate(.factGraph(id: nil)) } label: { Label("Graph", systemImage: "point.3.connected.trianglepath.dotted") }
                                Button { navigate(.quiz) } label: { Label("Quiz", systemImage: "questionmark.bubble") }
                            }
                            Button("Other sections") { navigate(.knowledge) }
                        }
                        let counts = Tags.counts(entries)
                        if !counts.isEmpty { TagFilterRow(counts: counts, picked: $picked) }
                    }
                }
                Section {
                    if shown.isEmpty { empty(typed: typed, hasEntries: !entries.isEmpty) }
                    ForEach(shown) { e in
                        if isProposed {
                            ProposedFactRow(entry: e, busy: deciding.contains(e.id)) { approve in decide(e, approve, reload) }
                        } else {
                            EntrySummaryRow(entry: e, status: section == "notes" ? NoteText.statusTitle(e.field("status")) : nil)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: isProposed ? "Find a proposed fact" : "Search \(sectionTitle(section).lowercased())")
            .onSubmit(of: .search) { searched = isProposed ? "" : query.trimmingCharacters(in: .whitespaces) }
            .onChange(of: query) { _, q in if q.trimmingCharacters(in: .whitespaces).isEmpty { searched = "" } }
        }
        .navigationTitle(isProposed ? "Proposed facts" : sectionTitle(section))
    }

    @ViewBuilder private func empty(typed: String, hasEntries: Bool) -> some View {
        if isProposed && typed.isEmpty {
            ListEmptyState(text: "No proposed facts are waiting.", systemImage: "checkmark.seal",
                           detail: "Sessions and meetings propose facts; they show here for your yes or no.")
        } else if !typed.isEmpty {
            ListEmptyState(text: "Nothing matches “\(typed)”.", systemImage: "magnifyingglass")
        } else if hasEntries {
            ListEmptyState(text: "Nothing has every picked tag.", systemImage: "tag")
        } else if section == "notes" {
            ListEmptyState(text: "No notes yet.", systemImage: "note.text", detail: "Jot down what doesn't fit anywhere else yet; Mindmill helps sort it later.")
            Button("Write a note") { navigate(.newEntry(section: section)) }
        } else {
            ListEmptyState(text: "Nothing here yet.")
            Button("Add one") { navigate(.newEntry(section: section)) }
        }
    }

    private func decide(_ e: EntrySummary, _ approve: Bool, _ reload: @escaping () async -> Void) {
        deciding.insert(e.id)
        Task {
            do {
                _ = try await app.call(approve ? "inbox.approve" : "inbox.reject", jsonOf(("ids", [e.id])))
                app.done(approve ? "Approved “\(e.title)”." : "Declined “\(e.title)”.")
            } catch {
                app.done(error.userMessage, error: true)
            }
            await reload()
            deciding.remove(e.id)
        }
    }
}

struct ProposedFactRow: View {
    @Environment(\.navigate) private var navigate
    let entry: EntrySummary
    let busy: Bool
    let decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            EntrySummaryRow(entry: entry)
            if let reason = entry.field("reason") {
                Text("Why: \(reason)").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let by = entry.field("proposed_by") {
                Text("Proposed by \(by)").font(.caption).foregroundStyle(.secondary)
            }
            FlowLayout {
                Button("Approve") { decide(true) }.buttonStyle(.borderedProminent)
                Button("Decline") { decide(false) }.buttonStyle(.bordered)
            }
            .disabled(busy)
        }
    }
}

/// One entry: what it says, its tags, and for a fact its connections to other facts. Edit changes the title, summary,
/// tags and text.
struct EntryView: View {
    @Environment(AppModel.self) private var app
    let id: String

    var body: some View {
        Loading(key: id) {
            EntryDoc.parse(try await app.call("entry.get", jsonOf(("id", id))), id: id)
        } content: { doc, reload in
            EntryDetail(doc: doc, reload: reload)
        }
        .navigationTitle(entryKind)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var entryKind: String {
        let parts = id.split(separator: "/")
        guard parts.count >= 2 else { return "Entry" }
        return sectionTitle(String(parts[parts.count - 2]))
    }
}

private struct EntryDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let doc: EntryDoc
    let reload: () async -> Void
    @State private var editing = false
    @State private var saving = false
    @State private var title = ""
    @State private var summary = ""
    @State private var tags: [String] = []
    @State private var text = ""
    @State private var linking = false
    @State private var busy: Set<String> = []
    @State private var sharingNow: EntrySharing?

    var body: some View {
        Form {
            if editing { editor } else { reader }
        }
        .sheet(isPresented: $linking) {
            LinkFactSheet(fact: doc.id, linked: Set(doc.linked.map(\.id))) { other in link(other, remove: false) }
        }
    }

    @ViewBuilder private var reader: some View {
        Section {
            Text(heading).font(.title3.bold()).textSelection(.enabled)
            if !doc.summary.isEmpty { Text(doc.summary).textSelection(.enabled) }
            let chips = doc.infoChips
            if !chips.isEmpty || !doc.tags.isEmpty {
                FlowLayout {
                    ForEach(chips, id: \.self) { Chip(text: $0) }
                    ForEach(doc.tags, id: \.self) { Chip(text: "#\($0)", color: Brand.accent) }
                }
            }
            if let sharing = sharingNow ?? doc.sharing {
                SharingRow(entryId: doc.id, sharing: sharing) { sharingNow = $0 }
            }
            if doc.isNote {
                NoteActions(id: doc.id, title: heading, status: doc.fm("status").isEmpty ? nil : doc.fm("status"), changed: reload)
            }
            ButtonRow {
                Button { startEditing() } label: { Label("Edit", systemImage: "pencil") }
                if doc.isFact {
                    Button { navigate(.factGraph(id: doc.id)) } label: { Label("Graph", systemImage: "point.3.connected.trianglepath.dotted") }
                }
                Button { Task { await app.runAndReport("app.show", jsonOf(("screen", "entry"), ("id", doc.id))) } } label: {
                    Label("Show on the Mac", systemImage: "macbook")
                }
            }
        }
        if !doc.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Section { MarkdownWithDiagrams(markdown: doc.body, title: heading, large: doc.isNote) }
        }
        if !doc.suggestions.isEmpty {
            Section {
                SuggestionCards(suggestions: doc.suggestions, title: doc.isNote ? "Where its parts could go" : "Suggested from this", changed: reload)
            }
        }
        if doc.isFact {
            Section {
                if doc.linked.isEmpty {
                    ListEmptyState(text: "No connections yet.", systemImage: "point.3.connected.trianglepath.dotted",
                                   detail: "Link facts that explain or depend on each other.")
                }
                ForEach(doc.linked) { l in
                    EntrySummaryRow(entry: l)
                        .disabled(busy.contains(l.id))
                        .swipeActions { Button("Unlink", role: .destructive) { link(l.id, remove: true) } }
                        .contextMenu {
                            Button("Open") { navigate(.entry(id: l.id)) }
                            Button("Show in the graph") { navigate(.factGraph(id: l.id)) }
                            Button("Unlink", role: .destructive) { link(l.id, remove: true) }
                        }
                }
                ButtonRow {
                    Button { linking = true } label: { Label("Link a fact", systemImage: "link") }
                    Button { Task { await app.runAndReport("fact.links.suggest", jsonOf(("id", doc.id))) } } label: {
                        Label("Suggest links", systemImage: "sparkles")
                    }
                }
            } header: {
                SectionTitle(text: "Connections", count: doc.linked.isEmpty ? nil : doc.linked.count)
            }
        } else if !doc.linked.isEmpty {
            Section("Linked facts") { ForEach(doc.linked) { EntrySummaryRow(entry: $0) } }
        }
    }

    @ViewBuilder private var editor: some View {
        Section("Title") { TextField("Title", text: $title, axis: .vertical).lineLimit(1...4) }
        Section("Summary") { TextField("Summary", text: $summary, axis: .vertical).lineLimit(1...6) }
        Section("Tags") { TagEditor(tags: $tags) }
        Section("Text") { TextField("Text", text: $text, axis: .vertical).lineLimit(8...40).font(.body) }
        Section {
            FlowLayout {
                Button { save() } label: { HStack { if saving { ProgressView() }; Text(saving ? "Saving…" : "Save") } }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel") { editing = false }.buttonStyle(.bordered)
            }
        }
    }

    private var heading: String { doc.fm("title").isEmpty ? (doc.isNote ? "Note" : doc.id) : doc.fm("title") }

    private func startEditing() {
        title = doc.fm("title")
        summary = doc.summary
        tags = doc.tags
        text = doc.body
        editing = true
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                _ = try await app.call("entry.save", doc.changes(title: title, summary: summary, tags: tags, body: text))
                editing = false
                app.done("Saved.")
                await reload()
            } catch {
                app.done("Not saved: \(error.userMessage)", error: true)
            }
        }
    }

    private func link(_ other: String, remove: Bool) {
        busy.insert(other)
        Task {
            let o = await app.runAndReport("fact.link", jsonOf(("id", doc.id), ("other", other), ("remove", remove ? true : nil)))
            if o?.ok == true { await reload() }
            busy.remove(other)
        }
    }
}

/// Pick a fact to link to this one.
struct LinkFactSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let fact: String
    let linked: Set<String>
    let pick: (String) -> Void
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Loading(key: app.currentScope ?? "") {
                EntrySummary.list(try await app.call("entries.list", jsonOf(("scope", app.currentScope), ("section", "facts"), ("limit", 500))))
            } content: { facts, _ in
                let q = query.trimmingCharacters(in: .whitespaces)
                let shown = facts.filter { $0.id != fact && !linked.contains($0.id) && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.summary.localizedCaseInsensitiveContains(q)) }
                List {
                    if shown.isEmpty { ListEmptyState(text: q.isEmpty ? "No other facts to link." : "No fact matches “\(q)”.") }
                    ForEach(shown) { f in
                        Button {
                            pick(f.id)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                if !f.summary.isEmpty { Text(f.summary).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                            }
                        }
                    }
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a fact")
            }
            .navigationTitle("Link a fact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// A new entry in a section of the current project.
struct NewEntryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.dismiss) private var dismiss
    let section: String
    @State private var title = ""
    @State private var summary = ""
    @State private var tags: [String] = []
    @State private var text = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        if section == "notes" { NewNoteView() } else { form }
    }

    private var form: some View {
        Form {
            Section {
                Text("In \(sectionTitle(section)), in \(app.currentScopeTitle).").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Title") { TextField("Title (required)", text: $title, axis: .vertical).lineLimit(1...4) }
            Section("Summary") { TextField("Summary", text: $summary, axis: .vertical).lineLimit(1...6) }
            Section("Tags") { TagEditor(tags: $tags) }
            Section("Text") { TextField("Text", text: $text, axis: .vertical).lineLimit(6...30) }
            if let problem {
                Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
            }
            Section {
                FlowLayout {
                    Button { add() } label: { HStack { if busy { ProgressView() }; Text(busy ? "Adding…" : "Add") } }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Cancel") { dismiss() }.buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle(KnowledgeSections.newTitle(section))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        busy = true
        problem = nil
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { busy = false }
            do {
                let r = try await app.call("entry.new", jsonOf(("scope", app.currentScope), ("section", section), ("title", t),
                                                               ("summary", s.isEmpty ? nil : s), ("tags", tags.isEmpty ? nil : tags),
                                                               ("body", text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text)))
                app.done("Added “\(t)”.")
                dismiss()
                if let id = r.text("id"), !id.isEmpty {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    navigate(.entry(id: id))
                }
            } catch {
                problem = error.userMessage
            }
        }
    }
}
