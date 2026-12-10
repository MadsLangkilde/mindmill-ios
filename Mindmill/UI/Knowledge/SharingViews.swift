import MindmillCore
import SwiftUI

/// Whether each kind of entry starts private or shared in a scope (`sharing.defaults`), changed with
/// `sharing.setDefault`; each change asks whether the entries already there change too.
struct SharingDefaultsView: View {
    @Environment(AppModel.self) private var app
    var scope: String?
    @State private var picked: String?
    @State private var changed: [String: Bool] = [:]
    @State private var asking: (row: SharingDefault, shared: Bool)?
    @State private var busy: String?

    private var scopeId: String? { picked ?? scope ?? app.currentScope }

    var body: some View {
        Loading(key: scopeId ?? "") {
            SharingDefaults.parse(try await app.call("sharing.defaults", jsonOf(("scope", scopeId))))
        } content: { loaded, _ in
            let d = changed.reduce(loaded) { $0.with($1.key, shared: $1.value) }
            List {
                Section {
                    Text("Private entries stay in your knowledge base on the Mac. Shared ones also get a copy in the project's repository, in its next commit and pull request.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if app.scopes.count > 1 {
                        FlowLayout {
                            ForEach(app.scopes) { s in
                                ChoicePill(Scopes.label(s), selected: s.id == scopeId) {
                                    picked = s.id
                                    changed = [:]
                                }
                            }
                        }
                    }
                    Text(d.repo.map { "Repository: \($0)" } ?? "This scope has no repository, so everything stays private.")
                        .font(.footnote)
                }
                Section {
                    if d.defaults.isEmpty { ListEmptyState(text: "The Mac lists no kinds of entries here.") }
                    ForEach(d.defaults) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.title)
                            FlowLayout {
                                ChoicePill("Private", selected: !row.shared) { if row.shared { asking = (row, false) } }
                                ChoicePill("Shared", selected: row.shared) { if !row.shared { asking = (row, true) } }
                            }
                            .disabled(!d.canShare || busy != nil)
                            .opacity(d.canShare ? 1 : 0.5)
                        }
                    }
                }
            }
            .alert(asking.map { "New \($0.row.title.lowercased()) \($0.shared ? "shared" : "private")" } ?? "",
                   isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
                if let a = asking {
                    Button("Those too") { set(a.row, a.shared, applyExisting: true) }
                    Button("Only new ones") { set(a.row, a.shared, applyExisting: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let a = asking {
                    let kind = a.row.title.lowercased()
                    Text("Also make the \(kind) already there \(a.shared ? "shared" : "private")?"
                         + (a.shared ? "" : " That removes them from \(d.repo.map { "the \($0) repository" } ?? "the repository")."))
                }
            }
        }
        .navigationTitle("Private and shared")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func set(_ row: SharingDefault, _ shared: Bool, applyExisting: Bool) {
        asking = nil
        busy = row.section
        Task {
            do {
                let r = try await app.call("sharing.setDefault", jsonOf(("scope", scopeId), ("section", row.section),
                                                                       ("visibility", SharingDefaults.visibility(shared)),
                                                                       ("applyExisting", applyExisting)))
                changed[row.section] = shared
                app.done(SharingDefaults.doneText(title: row.title, shared: shared, changed: r.int("changed") ?? 0))
            } catch {
                app.done(error.userMessage, error: true)
            }
            busy = nil
        }
    }
}
