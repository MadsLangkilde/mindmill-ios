import MindmillCore
import SwiftUI

/// What a session or an entry suggests adding to the knowledge base, as cards in the layout: where each would go, what
/// it is and why, with Add (`inbox.approve`) and Dismiss (`inbox.reject`), and Add all when there are several.
/// `changed` loads again after a decision.
struct SuggestionCards: View {
    @Environment(AppModel.self) private var app
    let suggestions: [Suggestion]
    var title = "Suggested for your knowledge base"
    var changed: () async -> Void = {}
    @State private var gone: Set<String> = []
    @State private var busy: Set<String> = []

    private var shown: [Suggestion] { suggestions.filter { !gone.contains($0.id) } }

    var body: some View {
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if shown.count > 1 {
                        Button("Add all") { decide(shown, add: true) }
                            .buttonStyle(.borderless)
                            .disabled(shown.contains { busy.contains($0.id) })
                    }
                }
                ForEach(shown) { s in
                    SuggestionCard(suggestion: s, busy: busy.contains(s.id),
                                   add: { decide([s], add: true) }, dismiss: { decide([s], add: false) })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func decide(_ list: [Suggestion], add: Bool) {
        let ids = list.map(\.id)
        busy.formUnion(ids)
        Task {
            do {
                _ = try await app.call(add ? "inbox.approve" : "inbox.reject", jsonOf(("ids", ids)))
                gone.formUnion(ids)
                app.done(Suggestion.doneText(list, added: add))
            } catch {
                app.done(error.userMessage, error: true)
            }
            busy.subtract(ids)
            await changed()
        }
    }
}

private struct SuggestionCard: View {
    let suggestion: Suggestion
    let busy: Bool
    let add: () -> Void
    let dismiss: () -> Void

    var body: some View {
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
            FlowLayout {
                Button("Add", action: add).buttonStyle(.borderedProminent)
                Button("Dismiss", action: dismiss).buttonStyle(.bordered)
            }
            .disabled(busy)
            .padding(.top, 4)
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
                app.done(shared ? "Shared: it goes into the project's next commit." : "Private now.")
            } catch {
                app.done(error.userMessage, error: true)
            }
            busy = false
        }
    }
}
