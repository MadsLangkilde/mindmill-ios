import MindWheelCore
import SwiftUI

/// Every knowledge section, and search across them.
struct KnowledgeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var query = ""
    @State private var searched = ""
    @State private var found: Load<[EntrySummary]>?

    var body: some View {
        List {
            if !searched.isEmpty {
                Section {
                    switch found {
                    case .loading?, nil: HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
                    case .failed(let m)?: ErrorRetry(message: m) { Task { await search() } }
                    case .loaded(let list)?:
                        if list.isEmpty { ListEmptyState(text: "Nothing found.", systemImage: "magnifyingglass", detail: "Try other words, or ask MindWheel.") }
                        ForEach(list) { EntrySummaryRow(entry: $0, showSection: true) }
                    }
                } header: {
                    Text("Found for “\(searched)”")
                }
            }
            Section {
                Button { navigate(.factsToApprove) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "lightbulb").foregroundStyle(Brand.teal).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Facts to approve").foregroundStyle(.primary)
                            Text(app.factsToApprove == 0 ? "Nothing waits for you" : "New facts and changes waiting for your yes or no")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        AttentionBadge(count: app.factsToApprove)
                    }
                }
            }
            Section("Sections") {
                ForEach(KnowledgeSections.shown(macSections: app.connection.lastHello?.sections ?? []), id: \.id) { s in
                    row(sectionTitle(s.id), s.about, symbol(s.id), route(s.id))
                }
            }
            Section("Facts") {
                row("Proposed facts", "New facts to approve", "checkmark.seal", .facts(section: "facts", proposed: true))
                row("Fact graph", "How the facts link to each other", "point.3.connected.trianglepath.dotted", .factGraph(id: nil))
                row("Facts quiz", "Check what you remember", "questionmark.bubble", .quiz)
            }
            Section {
                row("Tags", "Everything with a tag", "tag", .tags)
                row("People", "Colleagues and people added by name", "person.crop.circle", .people)
            }
        }
        .searchable(text: $query, prompt: "Search everything")
        .onSubmit(of: .search) {
            searched = query.trimmingCharacters(in: .whitespaces)
            Task { await search() }
        }
        .onChange(of: query) { _, q in if q.isEmpty { searched = ""; found = nil } }
        .refreshable { if !searched.isEmpty { await search() } }
        .navigationTitle("Knowledge")
    }

    private func search() async {
        let q = searched
        guard !q.isEmpty else { return }
        found = .loading
        do {
            let list = EntrySummary.list(try await app.call("entries.search", jsonOf(("query", q), ("scope", app.currentScope))))
            if q == searched { found = .loaded(list) }
        } catch {
            if q == searched { found = .failed(error.userMessage) }
        }
    }

    private func route(_ s: String) -> Route {
        switch s {
        case "discussions": return .discussions
        case "meetings": return .meetings
        case "followups": return .followups(filter: "mine")
        default: return .facts(section: s, proposed: false)
        }
    }

    private func symbol(_ s: String) -> String { s == "notes" ? "note.text" : sectionSymbol(NavSection(id: s, title: sectionTitle(s))) }

    private func row(_ title: String, _ about: String, _ symbol: String, _ route: Route) -> some View {
        Button { navigate(route) } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(about).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
            } icon: {
                Image(systemName: symbol)
            }
        }
    }
}

/// Every tag in the project's knowledge, most used first; pick one to see what has it.
struct TagsView: View {
    @Environment(AppModel.self) private var app
    @State private var picked: String?
    @State private var expanded = false

    var body: some View {
        Loading(key: app.currentScope ?? "") {
            let sections = KnowledgeSections.tagged(macSections: app.connection.lastHello?.sections ?? [])
            var all: [EntrySummary] = []
            await withTaskGroup(of: [EntrySummary].self) { group in
                for s in sections {
                    group.addTask { @MainActor in
                        (try? await app.call("entries.list", jsonOf(("scope", app.currentScope), ("section", s), ("limit", 500))))
                            .map { EntrySummary.list($0) } ?? []
                    }
                }
                for await list in group { all += list }
            }
            var seen = Set<String>()
            return all.filter { seen.insert($0.id).inserted }
        } content: { entries, _ in
            let counts = Tags.counts(entries)
            let names = counts.map(\.tag)
            let shown = Tags.visible(names, picked: picked.map { [$0] } ?? [], expanded: expanded, limit: 30)
            let n = Dictionary(counts.map { ($0.tag, $0.count) }, uniquingKeysWith: { a, _ in a })
            List {
                Section {
                    if counts.isEmpty { ListEmptyState(text: "Nothing in this project has a tag yet.", systemImage: "tag") }
                    FlowLayout {
                        ForEach(shown, id: \.self) { t in
                            ChoicePill("#\(t) \(n[t] ?? 0)", selected: picked == t) { picked = picked == t ? nil : t }
                        }
                        if names.count > 30 {
                            Button(expanded ? "Fewer" : "\(names.count - shown.count) more") { expanded.toggle() }
                                .buttonStyle(.borderless).font(.subheadline).padding(.vertical, 6)
                        }
                    }
                }
                if let p = picked {
                    let tagged = entries.filter { $0.tags.contains(p) }
                    Section {
                        ForEach(tagged) { EntrySummaryRow(entry: $0, showSection: true) }
                    } header: {
                        SectionTitle(text: "Tagged #\(p)", count: tagged.count)
                    }
                }
            }
        }
        .navigationTitle("Tags")
    }
}

/// People MindWheel knows: colleagues from the directory and people added by name.
struct PeopleView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        Loading(key: app.currentScope ?? "") {
            Person.list(try await KnowledgeCalls.read(app, "people.list") {
                try await KnowledgeCalls.kbJSON(app, ["people", "list", "--json"])
            })
        } content: { people, _ in
            let shown = people.filter { $0.matches(query) }
            List {
                Section {
                    if shown.isEmpty { ListEmptyState(text: query.isEmpty ? "No people yet." : "No one matches “\(query)”.", systemImage: "person.crop.circle") }
                    ForEach(shown) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                            if !p.subtitle.isEmpty { Text(p.subtitle).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled) }
                        }
                    }
                }
                Section {
                    Button { Task { await app.runAndReport("people.refresh") } } label: {
                        Label("Read the directory again", systemImage: "arrow.clockwise")
                    }
                }
            }
            .searchable(text: $query, prompt: "Find someone")
        }
        .navigationTitle("People")
    }
}

/// Email threads and chats being followed: open ones, or all.
struct DiscussionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var all = false

    var body: some View {
        Loading(key: "\(app.currentScope ?? "")#\(all)") {
            var args = ["discussion", "list"]
            if let s = app.currentScope { args += ["--project", s] }
            if all { args.append("--all") }
            args.append("--json")
            return Discussion.list(try await KnowledgeCalls.kbJSON(app, args))
        } content: { list, reload in
            List {
                Section {
                    FlowLayout {
                        ChoicePill("Open", selected: !all) { all = false }
                        ChoicePill("All", selected: all) { all = true }
                    }
                }
                Section {
                    if list.isEmpty {
                        ListEmptyState(text: all ? "No discussions." : "No open discussions.", systemImage: "text.bubble",
                                       detail: "Email threads and chats you follow show here.")
                    }
                    ForEach(list) { d in
                        Button { navigate(.entry(id: d.id)) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(d.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                if !d.subtitle.isEmpty { Text(d.subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                            }
                        }
                        .swipeActions {
                            if d.status == "open" {
                                Button("Park") { act("discussion.status", d, [("status", "parked")], reload) }.tint(.gray)
                            } else {
                                Button("Reopen") { act("discussion.status", d, [("status", "open")], reload) }.tint(Brand.running)
                            }
                        }
                        .contextMenu {
                            Button("Open") { navigate(.entry(id: d.id)) }
                            Button("Check for new replies") { act("discussion.refresh", d, [], reload) }
                            Menu("Waiting on") {
                                Button("Me") { act("discussion.waiting", d, [("on", "me")], reload) }
                                Button("Others") { act("discussion.waiting", d, [("on", "others")], reload) }
                                Button("Nobody") { act("discussion.waiting", d, [("on", "nobody")], reload) }
                            }
                            if d.status == "open" {
                                Button("Park") { act("discussion.status", d, [("status", "parked")], reload) }
                                Button("Conclude") { act("discussion.status", d, [("status", "concluded")], reload) }
                            } else {
                                Button("Reopen") { act("discussion.status", d, [("status", "open")], reload) }
                            }
                            Button("File what it found") { act("discussion.file", d, [], reload) }
                        }
                    }
                }
                KnowledgeRelatedActions(prefix: "discussion.")
            }
        }
        .navigationTitle("Discussions")
    }

    private func act(_ name: String, _ d: Discussion, _ extra: [(String, String)], _ reload: @escaping () async -> Void) {
        Task {
            var p = jsonOf(("id", d.id))
            for (k, v) in extra { p[k] = .string(v) }
            if await app.runAndReport(name, p)?.ok == true { await reload() }
        }
    }
}
