import MindWheelCore
import SwiftUI

/// What a session or an entry suggests adding to the knowledge base, as cards in the layout: where each would go, what
/// it is and why, with Add (`inbox.approve`) and Dismiss (`inbox.reject`), and Add All and Dismiss All when there are
/// several. Each has a note field: with a note, Add with Note has Claude work it in first, which takes a while, so that
/// card shows it is busy until the Mac answers, and says why in the card when it fails. `changed` loads again after a
/// decision.
struct SuggestionCards: View {
    @Environment(AppModel.self) private var app
    let suggestions: [Suggestion]
    var title = "Suggested for your knowledge base"
    var changed: () async -> Void = {}
    @State private var gone: Set<String> = []
    @State private var busy: Set<String> = []
    @State private var notes: [String: String] = [:]
    @State private var failures: [String: String] = [:]

    private var shown: [Suggestion] { suggestions.filter { !gone.contains($0.id) } }

    var body: some View {
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if shown.count > 1 {
                    FlowLayout(spacing: 8) {
                        Button("Add All") { decide(shown, add: true) }.buttonStyle(.bordered).controlSize(.small)
                        Button("Dismiss All") { decide(shown, add: false) }.buttonStyle(.bordered).controlSize(.small)
                    }
                    .disabled(!busy.isEmpty)
                }
                ForEach(shown) { s in
                    SuggestionCard(suggestion: s, busy: busy.contains(s.id),
                                   note: Binding(get: { notes[s.id, default: ""] }, set: { notes[s.id] = $0 }),
                                   failure: failures[s.id],
                                   add: { decide([s], add: true, note: notes[s.id]) }, dismiss: { decide([s], add: false) })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func decide(_ list: [Suggestion], add: Bool, note: String? = nil) {
        let ids = list.map(\.id)
        let note = add ? SuggestionDecision.note(note) : nil
        busy.formUnion(ids)
        ids.forEach { failures[$0] = nil }
        Task {
            do {
                if add {
                    _ = try await app.call("inbox.approve", SuggestionDecision.approveParams(ids: ids, note: note),
                                           timeout: note == nil ? 30 : SuggestionDecision.noteTimeout)
                } else {
                    _ = try await app.call("inbox.reject", SuggestionDecision.rejectParams(ids: ids))
                }
                gone.formUnion(ids)
                ids.forEach { notes[$0] = nil }
            } catch {
                if ids.count == 1, let id = ids.first {
                    if !error.isCancellation { failures[id] = (add ? "Not added: " : "Not dismissed: ") + error.userMessage }
                } else {
                    app.problem(error)
                }
            }
            busy.subtract(ids)
            await changed()
        }
    }
}

private struct SuggestionCard: View {
    let suggestion: Suggestion
    let busy: Bool
    @Binding var note: String
    let failure: String?
    let add: () -> Void
    let dismiss: () -> Void

    var body: some View {
        let hasNote = SuggestionDecision.note(note) != nil
        VStack(alignment: .leading, spacing: 4) {
            if !suggestion.section.isEmpty {
                Text("To \(sectionTitle(suggestion.section))").font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
            }
            Text(suggestion.title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if !suggestion.summary.isEmpty {
                Text(suggestion.summary).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            if !suggestion.reason.isEmpty {
                Text(suggestion.reason).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Note to work in when adding (optional)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            TextField("Note", text: $note, axis: .vertical)
                .lineLimit(1...6)
                .textFieldStyle(.roundedBorder)
                .font(.subheadline)
                .disabled(busy)
                .accessibilityLabel("Note to work in when adding (optional)")
            FlowLayout(spacing: 8) {
                Button(SuggestionDecision.addTitle(note: note), action: add).buttonStyle(.borderedProminent)
                Button("Dismiss", action: dismiss).buttonStyle(.bordered)
                if busy && hasNote {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Working your note in…").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 30)
                } else if busy {
                    ProgressView().controlSize(.small).frame(minHeight: 30)
                }
            }
            .disabled(busy)
            .padding(.top, 4)
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Brand.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Whether an entry is private or shared, with a lock or people icon and the Mac's words, and the switch to the other
/// when it can change (`entry.share`). Making a shared entry private asks first: it leaves the repository.
struct SharingRow: View {
    @Environment(AppModel.self) private var app
    let entryId: String
    let sharing: EntrySharing
    let changed: (EntrySharing) -> Void
    @State private var busy = false
    @State private var confirming = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: sharing.shared ? "person.2" : "lock").foregroundStyle(.secondary)
            Text(sharing.title).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if sharing.canChange {
                Button(sharing.shared ? "Make private" : "Share") {
                    if sharing.shared { confirming = true } else { change(true) }
                }
                .buttonStyle(.borderless)
                .disabled(busy)
            }
        }
        .alert("Make it private?", isPresented: $confirming) {
            Button("Make private", role: .destructive) { change(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(sharing.privateQuestion())
        }
    }

    private func change(_ shared: Bool) {
        busy = true
        Task {
            do {
                let r = try await app.call("entry.share", jsonOf(("id", entryId), ("shared", shared)))
                changed(sharing.after(r, shared: shared))
            } catch {
                app.problem(error)
            }
            busy = false
        }
    }
}
