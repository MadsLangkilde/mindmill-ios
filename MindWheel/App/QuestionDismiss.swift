import MindWheelCore
import SwiftUI

extension AppModel {
    /// Dismisses what a session waits on the user for: its question, or its ask to be archived (then it stays open).
    /// A Mac from before dismissing is told in words.
    func dismissQuestion(session: String) async throws {
        if hasFeature(MacFeature.dismissQuestion) {
            _ = try await call("session.dismissQuestion", jsonOf(("id", session)))
        } else {
            _ = try await call("session.send", jsonOf(("id", session), ("text", dismissWords)))
        }
    }
}

/// The cross that dismisses a question that waits: the session stops waiting for the user.
struct DismissQuestionButton: View {
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(minWidth: 28, minHeight: 28) }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(!enabled)
            .accessibilityLabel("Dismiss question")
    }
}

/// A session that tried to archive itself without the user's word: nothing is archived until they say so.
struct ArchiveAskCard: View {
    var enabled = true
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Archive this session?").font(.subheadline.weight(.semibold))
            Text("It thinks its work is done. Nothing is archived until you say so.").font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout {
                Button("Archive") { answer(true) }.buttonStyle(.borderedProminent)
                Button("Keep it open") { answer(false) }.buttonStyle(.bordered)
            }
            .disabled(!enabled)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Brand.needsYou.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A session asks to have folders trusted in Claude Code (`claude --bg` refuses the others): one tap answers.
struct TrustAskCard: View {
    let ask: TrustAsk
    var enabled = true
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ask.title).font(.subheadline.weight(.semibold))
            ForEach(ask.folders, id: \.self) { f in
                Text(TrustAsk.tilde(f)).font(.footnote.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(ask.caption).font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout {
                Button("Trust") { answer(true) }.buttonStyle(.borderedProminent)
                Button("Not Now") { answer(false) }.buttonStyle(.bordered)
            }
            .disabled(!enabled)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Brand.needsYou.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A question the user dismissed: kept in the conversation, small and greyed out, so it doesn't take focus.
struct DismissedQuestion: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("You dismissed this question").font(.caption2)
            Text(ReplyParts.condensed(text)).font(.footnote).lineLimit(6)
        }
        .foregroundStyle(.secondary.opacity(0.6))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
