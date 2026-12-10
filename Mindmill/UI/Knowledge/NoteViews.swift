import MindmillCore
import SwiftUI

/// A note's own buttons: talk it through out loud (`note.discuss`, then its session), have it sorted (`note.sort`, then
/// its session), and mark it filed or open again (`note.status`).
struct NoteActions: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let id: String
    let title: String
    let status: String?
    var changed: () async -> Void = {}
    @State private var busy: String?

    private var filed: Bool { status == "filed" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout {
                if filed { StatusChip(text: NoteText.statusTitle(status), status: .done) } else { Chip(text: NoteText.statusTitle(status)) }
            }
            FlowLayout {
                Button {
                    Task { if let s = await session("note.discuss", spoken: true) { navigate(.sessionChat(id: s, title: title)) } }
                } label: { Label(busy == "note.discuss" ? "Starting…" : "Talk it through", systemImage: "mic") }
                .buttonStyle(.borderedProminent)
                Button(busy == "note.sort" ? "Sorting…" : "Sort it") {
                    Task { if let s = await session("note.sort", spoken: false) { navigate(.sessionChat(id: s, title: title)) } }
                }
                .buttonStyle(.bordered)
                Button(filed ? "Open it again" : "Mark filed") {
                    busy = "note.status"
                    Task {
                        await app.runAndReport("note.status", jsonOf(("id", id), ("status", filed ? "open" : "filed")))
                        busy = nil
                        await changed()
                    }
                }
                .buttonStyle(.borderless)
            }
            .disabled(busy != nil)
        }
    }

    private func session(_ action: String, spoken: Bool) async -> String? {
        busy = action
        defer { busy = nil }
        do {
            let o = try await app.runAction(action, jsonOf(("id", id), ("spoken", spoken ? true : nil)))
            let session = o.data.text("session")
            switch o.status {
            case .cancelled, .needsConfirmation: return nil
            case .done where session != nil: return session
            default: app.done(o.speech.isEmpty ? "That didn't work." : o.speech, error: true)
            }
        } catch {
            app.done(error.userMessage, error: true)
        }
        return nil
    }
}

/// Writing a note: just the text, a title if you like. `note.add` makes it; a Mac without that action gets
/// `entry.new` with a title from the first line.
struct NewNoteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.replaceScreen) private var replaceScreen
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var title = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var dictation = Dictation()

    var body: some View {
        Form {
            Section {
                Text("Write it down as it comes. Later, talk it through or have it sorted into facts, decisions, ideas and follow-ups.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Note") {
                TextField("Note", text: $text, axis: .vertical).lineLimit(8...40)
                if dictation.listening {
                    Text(dictation.partial.isEmpty ? "Listening…" : dictation.partial).font(.footnote).foregroundStyle(Brand.accent)
                }
            }
            Section { TextField("Title (optional)", text: $title) }
            if let problem {
                Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou) }
            }
            Section {
                FlowLayout {
                    Button(busy ? "Saving…" : "Save note") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button { toggleDictation() } label: {
                        Label(dictation.listening ? "Stop dictating" : "Dictate", systemImage: "mic")
                    }
                    .buttonStyle(.bordered)
                    Button("Cancel") { dismiss() }.buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("New note")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { dictation.stop() }
    }

    private func toggleDictation() {
        if dictation.listening { dictation.stop(); return }
        if app.voice.active {
            app.done("End the voice conversation first: both need the microphone.", error: true)
            return
        }
        Task {
            await dictation.start(locale: .current) { heard in
                let now = text.trimmingCharacters(in: .whitespacesAndNewlines)
                text = now.isEmpty ? heard : now + " " + heard
            } problem: { app.done($0, error: true) }
        }
    }

    private func save() {
        busy = true
        problem = nil
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { busy = false }
            do {
                let id: String?
                if await KnowledgeCalls.hasAction(app, "note.add") {
                    let o = try await app.runAction("note.add", jsonOf(("text", body), ("title", t.isEmpty ? nil : t), ("scope", app.currentScope)))
                    switch o.status {
                    case .failed: throw RemoteError(ErrorCode.failed, o.speech.isEmpty ? "The note wasn't saved." : o.speech)
                    case .cancelled, .needsConfirmation: return
                    case .done: id = o.data.text("id")
                    }
                } else {
                    id = try await app.call("entry.new", jsonOf(("scope", app.currentScope), ("section", "notes"),
                                                                ("title", t.isEmpty ? NoteText.titleFrom(body) : t), ("body", body))).text("id")
                }
                app.done("Noted.")
                if let id, !id.isEmpty { replaceScreen(.entry(id: id)) } else { dismiss() }
            } catch {
                problem = error.userMessage
            }
        }
    }
}
