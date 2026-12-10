import MindmillCore
import SwiftUI

/// Whether each Mac (by name and instance) has meeting notes; an older one answers `unknown_method`. Places that lead to
/// the notes stay hidden until it is known to have them.
@MainActor
@Observable
final class MeetingNotesAvailability {
    static let shared = MeetingNotesAvailability()
    private(set) var known: [String: Bool] = [:]
    @ObservationIgnored private var asking: Set<String> = []

    private func key(_ app: AppModel) -> String? {
        guard let h = app.connection.lastHello else { return nil }
        return "\(h.name)|\(h.instance?.id ?? "")"
    }

    /// nil until known for the active Mac.
    func supported(_ app: AppModel) -> Bool? { key(app).flatMap { known[$0] } }

    func learn(_ app: AppModel, _ supported: Bool) {
        if let k = key(app) { known[k] = supported }
    }

    /// Asks the active Mac once, with the smallest request it can.
    func probe(_ app: AppModel) async {
        guard app.connection.state.isConnected, let k = key(app), known[k] == nil, !asking.contains(k) else { return }
        asking.insert(k)
        defer { asking.remove(k) }
        if let yes = try? await MeetingNotesApi.supported(call: { m, p in try await app.call(m, p) }) { known[k] = yes }
    }
}

/// The way into meeting notes from Meetings, at the top; shown only when the Mac has them.
struct MeetingNotesEntry: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate

    var body: some View {
        Group {
            if MeetingNotesAvailability.shared.supported(app) == true {
                Section {
                    Button { navigate(.meetingNotes) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "note.text").font(.title3).foregroundStyle(Brand.accent).frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Meeting notes").font(.body.weight(.medium)).foregroundStyle(.primary)
                                Text("Every meeting's summary and notes, by type and date. Read and edit them.")
                                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .task(id: "\(app.connection.lastHello?.name ?? "")#\(app.connection.state.isConnected)") { await MeetingNotesAvailability.shared.probe(app) }
    }
}

/// A chip that can be picked, as the Android app's filter chips: wraps whole in a `FlowLayout`.
private struct NotesFilterChip: View {
    let title: String
    let selected: Bool
    var systemImage: String?
    var trailingImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected && systemImage == nil { Image(systemName: "checkmark").imageScale(.small) }
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                if let trailingImage { Image(systemName: trailingImage).imageScale(.small) }
            }
        }
        .buttonStyle(.bordered)
        .tint(selected ? Brand.accent : .secondary)
        .fontWeight(selected ? .semibold : .regular)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Every meeting's summary and notes, newest first by day: filtered by kind, by a day or a run of days on a calendar
/// that folds out of the Dates chip, by search, and to this project or every one.
struct MeetingNotesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var kind: String?
    @State private var range: DayRange?
    @State private var everyProject = false
    @State private var datesOpen = false
    @State private var query = ""
    @State private var sentQuery = ""
    @State private var page: Load<MeetingNotesPage?> = .loading
    @State private var shown: MeetingNotesFilter?

    private var filter: MeetingNotesFilter {
        MeetingNotesFilter(scope: everyProject ? nil : app.currentScope, kind: kind, range: range, query: sentQuery)
    }

    private var scopeTitles: [String: String] {
        Dictionary(app.scopes.map { ($0.id, Scopes.label($0)) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        List {
            Section { header }
            content
        }
        .navigationTitle("Meeting notes")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: query) {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            sentQuery = query
        }
        .task(id: "\(filter.params().encoded)#\(app.refresh)") { await reload() }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search meeting notes", text: $query).textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear the search")
            }
        }
        FlowLayout {
            NotesFilterChip(title: "All", selected: kind == nil) { kind = nil }
            ForEach(page.value??.chips(kind) ?? []) { k in
                NotesFilterChip(title: k.title, selected: kind == k.key) { kind = kind == k.key ? nil : k.key }
            }
            NotesFilterChip(title: range?.label() ?? "Dates", selected: range != nil, systemImage: "calendar",
                       trailingImage: datesOpen ? "chevron.up" : "chevron.down") {
                withAnimation(.easeInOut(duration: 0.2)) { datesOpen.toggle() }
            }
            NotesFilterChip(title: "Every project", selected: everyProject) { everyProject.toggle() }
        }
        .padding(.vertical, 2)
        if datesOpen {
            DateRangePanel(range: range) { range = $0 }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .loading:
            Section {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("A meeting title here").font(.headline)
                        Text("09:30 · Stand-up · Project").font(.caption)
                        Text("And a line of what was said and decided").font(.subheadline)
                    }
                    .redacted(reason: .placeholder)
                }
            }
        case .failed(let m):
            Section { ErrorRetry(message: m) { Task { await reload() } } }
        case .loaded(nil):
            Section {
                ListEmptyState(text: "Meeting notes need a newer Mindmill on the Mac.", systemImage: "arrow.down.circle",
                               detail: "Update Mindmill on the Mac to read and edit them here.")
            }
        case .loaded(let p?):
            if p.notes.isEmpty {
                Section { empty }
            } else {
                if p.total > p.notes.count {
                    Section {
                        Text(verbatim: "The newest \(p.notes.count) of \(p.total). Pick dates or a type to see others.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                ForEach(p.byDay(), id: \.day) { group in
                    Section(dayHeading(group.day)) {
                        ForEach(group.notes) { n in
                            Button { navigate(.meetingNote(id: n.id, title: n.title, date: n.date, scope: n.scope)) } label: {
                                MeetingNoteRow(note: n, scopeTitle: scopeTitles[n.scope] ?? n.scope)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if filter.narrowed {
            VStack(alignment: .leading, spacing: 8) {
                ListEmptyState(text: "No notes match.", systemImage: "line.3.horizontal.decrease.circle")
                Button("Clear filters") {
                    kind = nil
                    range = nil
                    query = ""
                }
                .buttonStyle(.bordered)
            }
        } else {
            ListEmptyState(text: "No meeting notes.", systemImage: "note.text",
                           detail: everyProject ? "Summaries and notes from meetings show here." : "Try Every project.")
        }
    }

    private func reload() async {
        let f = filter
        if shown != f, page.value != nil { page = .loading }
        do {
            let p = try await MeetingNotesApi.load(f) { m, params in try await app.call(m, params) }
            MeetingNotesAvailability.shared.learn(app, p != nil)
            guard f == filter else { return }
            page = .loaded(p)
            shown = f
        } catch is CancellationError {
        } catch {
            if case .loaded = page, shown == f { app.done(error.userMessage, error: true) } else { page = .failed(error.userMessage) }
        }
    }
}

private struct MeetingNoteRow: View {
    let note: MeetingNote
    let scopeTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(note.title).font(.body.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
            let meta = [note.time, note.kindTitle, scopeTitle.isEmpty ? nil : scopeTitle].compactMap { $0 }.joined(separator: " · ")
            if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary) }
            if !note.preview.isEmpty {
                Text(note.preview).font(.subheadline).foregroundStyle(.primary).lineLimit(3).multilineTextAlignment(.leading)
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}

/// The calendar under the Dates chip, with what is picked and Clear.
private struct DateRangePanel: View {
    let range: DayRange?
    let change: (DayRange?) -> Void
    @State private var month: MeetingMonth

    init(range: DayRange?, change: @escaping (DayRange?) -> Void) {
        self.range = range
        self.change = change
        _month = State(initialValue: MeetingMonth.of(range?.to ?? .today()))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonthCalendar(month: $month, range: range) { change(DayRange.tapping($0, range)) }
            HStack(alignment: .firstTextBaseline) {
                Text(caption).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                if range != nil {
                    Button("Clear") { change(nil) }.buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var caption: String {
        guard let r = range else { return "Tap a day, then another to cover the days between." }
        return r.isDay ? "\(r.label()). Tap another day for a range." : r.label()
    }
}

/// A month to pick days on: the picked run is shaded, its ends filled, today ringed.
private struct MonthCalendar: View {
    @Binding var month: MeetingMonth
    let range: DayRange?
    let tap: (MeetingDay) -> Void

    private var firstWeekday: Int { Calendar.current.firstWeekday }

    var body: some View {
        let today = MeetingDay.today()
        VStack(spacing: 2) {
            HStack {
                Button { month = month.adding(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                    .accessibilityLabel("Month before")
                Text(month.title()).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                Button { month = month.adding(1) } label: { Image(systemName: "chevron.right").padding(8) }
                    .accessibilityLabel("Month after")
            }
            .buttonStyle(.borderless)
            HStack(spacing: 0) {
                ForEach(MonthGrid.weekdays(firstWeekday: firstWeekday), id: \.self) { d in
                    Text(Calendar.current.veryShortStandaloneWeekdaySymbols[d - 1])
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 2)
            ForEach(Array(MonthGrid.weeks(month, firstWeekday: firstWeekday).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        cell(week[i], today: today).frame(maxWidth: .infinity, minHeight: 40)
                    }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ day: MeetingDay?, today: MeetingDay) -> some View {
        if let day {
            let inRange = range?.contains(day) ?? false
            let end = range.map { day == $0.from || day == $0.to } ?? false
            ZStack {
                if let r = range, inRange, !r.isDay {
                    HStack(spacing: 0) {
                        Rectangle().fill(day == r.from ? Color.clear : Brand.accent.opacity(0.15))
                        Rectangle().fill(day == r.to ? Color.clear : Brand.accent.opacity(0.15))
                    }
                    .padding(.vertical, 4)
                }
                Button { tap(day) } label: {
                    Text(verbatim: "\(day.day)")
                        .font(.subheadline.weight(day == today ? .semibold : .regular))
                        .foregroundStyle(end ? Color.white : Color.primary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(end ? Brand.accent : Color.clear))
                        .overlay(Circle().stroke(day == today && !end ? Brand.accent : Color.clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(DayRange.dayLabel(day))
                .accessibilityAddTraits(inRange ? .isSelected : [])
            }
        } else {
            Color.clear
        }
    }
}

/// One meeting's notes: its summary and the notes taken during it, as Markdown, and Edit to change them as plain text.
/// Save sends only what changed (`meeting.notes.save`); the rest of the meeting stays as it is.
struct MeetingNoteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let id: String
    let title: String
    var date: String?
    var scope: String?
    @State private var lookup: Load<MeetingNotesApi.Lookup> = .loading
    @State private var saved: MeetingNote?
    @State private var editing = false
    @State private var summary = ""
    @State private var notes = ""
    @State private var busy = false

    private var note: MeetingNote? { saved ?? lookup.value?.note }

    private var scopeTitle: String? {
        let s = note?.scope ?? scope
        return app.scopes.first { $0.id == s }.map(Scopes.label) ?? s
    }

    var body: some View {
        List {
            Section {
                Text(note?.title ?? title).font(.title2.bold())
                let day = note?.date ?? date ?? MeetingNote.dateOf(id)
                let meta = [day.map { dayHeading($0) }, note?.time, note?.kindTitle, scopeTitle.flatMap { $0.isEmpty ? nil : $0 }]
                    .compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty { Text(meta).font(.subheadline).foregroundStyle(.secondary) }
                Button("Open the meeting") { navigate(.meetingDetail(id: id, title: note?.title ?? title)) }
                    .buttonStyle(.borderless)
            }
            switch lookup {
            case .loading:
                Section { Text("Loading the summary and the notes of this meeting").redacted(reason: .placeholder) }
            case .failed(let m):
                Section { ErrorRetry(message: m) { Task { await load() } } }
            case .loaded(let l) where !l.supported:
                Section {
                    ListEmptyState(text: "Meeting notes need a newer Mindmill on the Mac.", systemImage: "arrow.down.circle",
                                   detail: "Update Mindmill on the Mac to edit them here.")
                }
            case .loaded:
                if editing { editor } else {
                    part("Summary", note?.summary ?? "", empty: "No summary yet.")
                    part("Notes", note?.notes ?? "", empty: "No notes yet.")
                }
            }
        }
        .navigationTitle(note?.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: "\(id)#\(app.refresh)") { if !editing { await load() } }
    }

    @ViewBuilder private var editor: some View {
        Section("Summary") {
            TextField("What came of the meeting", text: $summary, axis: .vertical).lineLimit(4...20).disabled(busy)
        }
        Section {
            TextField("What was noted during it", text: $notes, axis: .vertical).lineLimit(6...30).disabled(busy)
        } header: {
            Text("Notes")
        } footer: {
            Text("Markdown works: # headings, - lists, **bold**. The prep and the transcript stay as they are.")
        }
        Section {
            ButtonRow {
                Button { Task { await save() } } label: { Text(busy ? "Saving…" : "Save") }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
                Button("Cancel") { editing = false }.disabled(busy)
            }
            if busy { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private func part(_ heading: String, _ markdown: String, empty: String) -> some View {
        Section {
            if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ListEmptyState(text: empty, systemImage: "doc.text")
            } else {
                MarkdownText(text: markdown)
            }
        } header: {
            HStack {
                Text(heading)
                Spacer()
                Button("Edit") { startEditing() }.font(.subheadline).textCase(nil)
            }
        }
    }

    private func startEditing() {
        summary = note?.summary ?? ""
        notes = note?.notes ?? ""
        editing = true
    }

    private func load() async {
        do {
            let l = try await MeetingNotesApi.find(id: id, title: title, date: date, scope: scope) { m, p in try await app.call(m, p) }
            MeetingNotesAvailability.shared.learn(app, l.supported)
            lookup = .loaded(l)
            saved = nil
        } catch is CancellationError {
        } catch {
            if case .loaded = lookup { app.done(error.userMessage, error: true) } else { lookup = .failed(error.userMessage) }
        }
    }

    private func save() async {
        guard let params = MeetingNotesApi.saveParams(id: id, before: note, summary: summary, notes: notes) else {
            editing = false
            app.done("Nothing changed.")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let back = try await MeetingNotesApi.save(params) { m, p in try await app.call(m, p) }
            var updated = back ?? note ?? MeetingNote(id: id, title: title, date: date ?? "", scope: scope ?? "")
            if back == nil {
                updated.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
                updated.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            saved = updated
            editing = false
            app.done("Saved the notes of \(back?.title ?? note?.title ?? title).")
            app.bumpRefresh()
        } catch {
            app.done(error.userMessage, error: true)
        }
    }
}
