import MindWheelCore
import SwiftUI

/// A session works in a repository that isn't a project in MindWheel (`foreignFolder`): add it as a project, also to
/// the scope selected on the phone, or not, answered with `session.folder`.
struct ForeignFolderCard: View {
    @Environment(AppModel.self) private var app
    let session: String
    let folder: String
    var answered: () async -> Void = {}
    @State private var working: ForeignFolderAnswer?
    @State private var failure: String?

    var body: some View {
        let scope = app.currentScope
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(ForeignFolderAnswer.text(folder)).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "folder.badge.plus").foregroundStyle(Brand.accent)
            }
            .font(.subheadline)
            FlowLayout(spacing: 8) {
                Button(title(.addProject, "Add as a Project")) { answer(.addProject) }
                    .buttonStyle(.borderedProminent)
                if let scope {
                    Button(title(.addTo(scope: scope), "Add to \(app.currentScopeTitle)")) { answer(.addTo(scope: scope)) }
                        .buttonStyle(.bordered)
                }
                Button(title(.notNow, "Not Now")) { answer(.notNow) }.buttonStyle(.bordered)
                Button(title(.never, "Never for This Folder")) { answer(.never) }.buttonStyle(.bordered)
                if working != nil { ProgressView().controlSize(.small) }
            }
            .disabled(working != nil)
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Brand.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func title(_ a: ForeignFolderAnswer, _ text: String) -> String {
        guard working == a else { return text }
        return a.adds ? "Adding…" : "Saving…"
    }

    private func answer(_ a: ForeignFolderAnswer) {
        working = a
        failure = nil
        Task {
            do {
                let o = try await app.runAction("session.folder", a.params(session: session))
                if o.status == .failed {
                    failure = o.speech.isEmpty ? "That didn't work." : o.speech
                } else {
                    if !o.speech.isEmpty { app.show(o.speech) }
                    await answered()
                }
            } catch {
                if !error.isCancellation { failure = error.userMessage }
            }
            working = nil
        }
    }
}
