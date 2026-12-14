import MindWheelCore
import SwiftUI

/// Meetings by day with their notes and summaries, starting one on the Mac or on this phone, and what's coming up.
struct MeetingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var day = MeetingDay.today()
    @State private var list: Load<(day: MeetingDay, entries: [EntrySummary])> = .loading
    @State private var upcoming: [CalendarEvent] = []
    private var recorder: LiveMeetingRecorder { .shared }

    var body: some View {
        List {
            MeetingNotesEntry()
            Section {
                Text("On the Mac, it records the Mac's microphone and the call's audio and writes the notes there. On this phone, the phone listens to the room.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ButtonRow {
                    Button { navigate(.macMeeting) } label: { Label("On the Mac", systemImage: "desktopcomputer") }
                        .buttonStyle(.borderedProminent)
                    Button { navigate(.liveMeeting) } label: {
                        Label(recorder.state.isLive ? "Back to the phone meeting" : "On this phone", systemImage: "waveform")
                    }
                }
            } header: {
                Text("Start a meeting")
            }
            Section {
                dayPicker
                dayList
            }
            if !upcoming.isEmpty {
                Section {
                    ForEach(upcoming.prefix(3)) { MeetingRow(event: $0) }
                } header: {
                    HStack {
                        Text("Coming up")
                        Spacer()
                        Button("All") { navigate(.macMeeting) }.font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Meetings")
        .refreshable { await reload() }
        .task(id: "\(day.string)#\(app.currentScope ?? "")#\(app.refresh)") { await reload() }
    }

    private var dayPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Button { day = day.adding(-1) } label: { Image(systemName: "chevron.left").padding(6) }
                    .accessibilityLabel("Day before")
                Text(day.title())
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Button { day = day.adding(1) } label: { Image(systemName: "chevron.right").padding(6) }
                    .accessibilityLabel("Day after")
            }
            .buttonStyle(.borderless)
            let today = MeetingDay.today()
            FlowLayout {
                ForEach([-1, 0, 1], id: \.self) { offset in
                    let d = today.adding(offset)
                    Button { day = d } label: { Text(d.relative(to: today) ?? d.string) }
                        .buttonStyle(.bordered)
                        .tint(d == day ? Brand.accent : .secondary)
                        .fontWeight(d == day ? .semibold : .regular)
                        .accessibilityAddTraits(d == day ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var dayList: some View {
        switch list {
        case .loading:
            placeholder
        case .failed(let m):
            ErrorRetry(message: m) { Task { await reload() } }
        case .loaded(let v):
            if v.day != day {
                placeholder
            } else if v.entries.isEmpty {
                ListEmptyState(text: "No meetings on this day.", systemImage: "calendar")
            } else {
                ForEach(v.entries) { e in
                    Button { navigate(.meetingDetail(id: e.id, title: e.title)) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            let sub = MeetingList.subtitle(e)
                            if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                        }
                    }
                }
            }
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("A meeting title here").font(.headline)
            Text("14:00–14:30 · and its summary").font(.subheadline)
        }
        .redacted(reason: .placeholder)
    }

    private func reload() async {
        let d = day
        let scope = app.currentScope
        async let up = try? app.runAction("calendar.upcoming", jsonOf(("days", 2), ("scope", scope)))
        do {
            let o = try await app.runAction("meetings.list", jsonOf(("day", d.string), ("scope", scope)))
            guard o.ok else { throw RemoteError(ErrorCode.failed, o.speech.isEmpty ? "Couldn't load the meetings." : o.speech) }
            if d == day { list = .loaded((d, EntrySummary.list(o.data))) }
        } catch is CancellationError {
        } catch {
            if d == day { list = .failed(error.userMessage) }
        }
        if let ev = await up, ev.ok { upcoming = MeetingList.comingUp(ev.data.objects("events").map(CalendarEvent.parse)) }
    }
}

/// One meeting: its summary, notes and transcript, from `meeting.get`, or the entry when the Mac has no meeting by
/// that id. Follows the meeting while the Mac works on it; after it stops, the Mac's suggestions to review and file.
struct MeetingDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let id: String
    let title: String
    @State private var tick = 0

    var body: some View {
        Loading(key: "\(id)", trigger: tick) {
            do {
                return MeetingDetail.meeting(try await app.call("meeting.get", jsonOf(("meeting", id))))
            } catch let e where MeetingDetail.fallsBackToEntry(e) {
                return MeetingDetail.entry(try await app.call("entry.get", jsonOf(("id", id))))
            }
        } content: { d, _ in
            List {
                Section {
                    Text(d.title ?? title).font(.title2.bold())
                    if d.canEditNotes(id: id, notesSupported: MeetingNotesAvailability.shared.supported(app) == true) {
                        ButtonRow {
                            Button { navigate(.meetingNote(id: id, title: d.title ?? title)) } label: { Label("Edit notes", systemImage: "square.and.pencil") }
                        }
                    }
                    if let n = d.stateNotice {
                        Label(n, systemImage: d.state == "live" ? "record.circle" : "hourglass")
                            .foregroundStyle(d.state == "live" ? Brand.needsYou : Brand.running)
                    }
                }
                if let body = d.body {
                    Section { MarkdownText(text: body) }
                } else {
                    if !d.summary.isEmpty { Section("Summary") { MarkdownText(text: d.summary) } }
                    if !d.notes.isEmpty { Section("Notes") { Text(d.notes).textSelection(.enabled) } }
                    if let review = d.review {
                        MeetingReviewSection(meeting: id, review: review) { tick += 1 }
                    }
                    TranscriptSection(lines: d.transcript)
                }
                if d.isEmpty {
                    Section { ListEmptyState(text: "Nothing written for this meeting yet.", systemImage: "doc.text") }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) {
            for await (name, data) in app.events.stream() where name == "meeting.changed" && data.text("meeting") == id { tick += 1 }
        }
        .task { await MeetingNotesAvailability.shared.probe(app) }
    }
}

/// The transcript, kept apart from the notes: folded until asked for, with a search to find what was said.
struct TranscriptSection: View {
    let lines: [TranscriptLine]
    @State private var open = false
    @State private var query = ""

    var body: some View {
        if !lines.isEmpty {
            Section {
                if open {
                    TextField("Find in the transcript", text: $query).textInputAutocapitalization(.never)
                    let shown = TranscriptLine.filter(lines, query)
                    if shown.isEmpty {
                        ListEmptyState(text: "No line has “\(query.trimmingCharacters(in: .whitespaces))”.", systemImage: "magnifyingglass")
                    }
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, l in
                        VStack(alignment: .leading, spacing: 2) {
                            if !l.label.isEmpty { Text(l.label).font(.caption).foregroundStyle(.secondary) }
                            Text(l.text).font(.subheadline).textSelection(.enabled)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Transcript")
                    Spacer()
                    Button(open ? "Hide" : "Show \(lines.count) lines") { open.toggle() }.font(.subheadline).textCase(nil)
                }
            }
        }
    }
}

enum MeetingText {
    static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
