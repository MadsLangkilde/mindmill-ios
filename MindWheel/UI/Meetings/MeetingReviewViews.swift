import MindWheelCore
import SwiftUI

/// The review after a meeting: every suggestion the Mac made, each accepted, edited or rejected here, a way to ask it to
/// look again for something it missed, and filing, which creates only what is accepted.
struct MeetingReviewSection: View {
    @Environment(AppModel.self) private var app
    let meeting: String
    let review: MeetingReview
    let changed: () -> Void
    @State private var local: MeetingReview
    @State private var error: String?
    @State private var busy = false
    @State private var ask = ""
    @State private var keepTranscript: Bool

    init(meeting: String, review: MeetingReview, changed: @escaping () -> Void) {
        self.meeting = meeting
        self.review = review
        self.changed = changed
        _local = State(initialValue: review)
        _keepTranscript = State(initialValue: review.keepTranscript)
    }

    var body: some View {
        Group {
            Section {
                Text("Nothing is saved until you file it, and then only what is ticked. Check the transcript below for anything missed.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let error {
                    HStack(alignment: .firstTextBaseline) {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Brand.needsYou)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { self.error = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Dismiss")
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Missed something?").font(.caption).foregroundStyle(.secondary)
                    TextField("Add what we said about pricing", text: $ask, axis: .vertical).lineLimit(1...4).disabled(local.looking)
                }
                ButtonRow {
                    Button { call("meeting.review.ask", ("text", ask.trimmingCharacters(in: .whitespacesAndNewlines))) { ask = "" } } label: {
                        Label("Look again", systemImage: "magnifyingglass")
                    }
                    .disabled(busy || local.looking || ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if local.looking {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("The Mac is looking again…").font(.subheadline)
                    }
                } else if let reply = local.reply {
                    Text(reply).font(.subheadline)
                }
            } header: {
                Text("Review")
            }
            if let s = local.summary {
                Section {
                    SuggestionRow(label: "Suggested notes", title: nil, text: s.text, accepted: s.accepted, editTitle: false,
                                  accept: { accept(s.id, $0) },
                                  save: { _, text in call("meeting.review.edit", ("item", s.id), ("text", text)) })
                }
            }
            if !local.parts.isEmpty {
                Section {
                    ForEach(local.parts) { p in
                        SuggestionRow(label: nil, title: p.title, text: p.text, accepted: p.accepted, editTitle: true,
                                      accept: { accept(p.id, $0) },
                                      save: { title, text in call("meeting.review.edit", ("item", p.id), ("title", title), ("text", text)) })
                    }
                } header: {
                    Text("From the conversation")
                } footer: {
                    Text("What was said that the notes don't have. Ticked parts are added to the summary; the transcript itself never is.")
                }
            }
            Section("Suggested entries") {
                if local.proposals.isEmpty {
                    ListEmptyState(text: "Nothing suggested. Ask the Mac to look again above if something is missing.", systemImage: "tray")
                }
                ForEach(local.proposals) { p in
                    SuggestionRow(label: p.label + (p.fromTranscript ? " · from the transcript" : ""), title: p.title, text: p.summary,
                                  detail: p.reason, accepted: p.accepted, editTitle: true,
                                  accept: { accept(p.id, $0) },
                                  save: { title, text in call("meeting.review.edit", ("item", p.id), ("title", title), ("summary", text)) })
                }
            }
            Section {
                Toggle(isOn: $keepTranscript) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep the transcript")
                        Text("Kept apart from the notes. Off deletes it when you file.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if busy { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
                Button { call("meeting.file", ("keepTranscript", keepTranscript)) } label: {
                    Text(verbatim: "File \(local.acceptedCount) accepted").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || local.looking)
            }
        }
        .onChange(of: review) { _, r in local = r }
    }

    private func accept(_ item: String, _ on: Bool) {
        local = local.with(item, accepted: on)
        call("meeting.review.set", ("item", item), ("accept", on))
    }

    private func call(_ method: String, _ params: (String, JSONConvertible?)..., after: @escaping () -> Void = {}) {
        var p = jsonOf(("meeting", meeting))
        for (k, v) in params { if let v { p[k] = v.json } }
        busy = true
        error = nil
        Task {
            do {
                _ = try await app.call(method, p)
                after()
                changed()
            } catch {
                self.error = error.userMessage
            }
            busy = false
        }
    }
}

/// One suggestion: ticked to keep it, its text, and Edit.
private struct SuggestionRow: View {
    let label: String?
    let title: String?
    let text: String
    var detail: String?
    let accepted: Bool
    let editTitle: Bool
    let accept: (Bool) -> Void
    let save: (String, String) -> Void
    @State private var editing = false
    @State private var draftTitle = ""
    @State private var draftText = ""

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { accept(!accepted) } label: {
                Image(systemName: accepted ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(accepted ? Brand.accent : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(accepted ? "Accepted" : "Left out")
            .accessibilityHint("Tick to file it, untick to leave it out")
            VStack(alignment: .leading, spacing: 4) {
                if let label { Text(label).font(.caption.weight(.semibold)).foregroundStyle(Brand.accent) }
                if editing {
                    if editTitle {
                        TextField("Title", text: $draftTitle).textFieldStyle(.roundedBorder)
                    }
                    TextField(editTitle && label != nil ? "Summary" : "Text", text: $draftText, axis: .vertical)
                        .lineLimit(3...12)
                        .textFieldStyle(.roundedBorder)
                    ButtonRow {
                        Button("Cancel") { editing = false }
                        Button("Save") {
                            save(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines), draftText.trimmingCharacters(in: .whitespacesAndNewlines))
                            editing = false
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(accepted ? .primary : .secondary)
                            .onTapGesture { accept(!accepted) }
                    }
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        MarkdownText(text: text).foregroundStyle(accepted ? .primary : .secondary)
                    }
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                    if !accepted { Text("Left out").font(.caption).foregroundStyle(.secondary) }
                    Button("Edit") {
                        draftTitle = title ?? ""
                        draftText = text
                        editing = true
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
    }
}
