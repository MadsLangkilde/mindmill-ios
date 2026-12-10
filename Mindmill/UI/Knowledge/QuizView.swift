import MindmillCore
import SwiftUI

/// Practise the facts: a question, the answer on request, and whether you knew it. Weak and new facts come up most.
struct QuizView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @AppStorage("quizCount") private var count = 5
    @State private var round: QuizRound?
    @State private var loading = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Writing questions…").foregroundStyle(.secondary)
                    }
                } else if let r = round, r.finished {
                    summary(r)
                } else if let r = round, let q = r.current {
                    card(r, q)
                } else {
                    start
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Facts quiz")
    }

    @ViewBuilder private var start: some View {
        Text("Practise your facts").font(.title3.weight(.semibold))
        Text("Questions favour facts you got wrong, facts added lately and facts due again.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        Picker("Questions", selection: $count) {
            Text("5 questions").tag(5)
            Text("10 questions").tag(10)
        }
        .pickerStyle(.segmented)
        FlowLayout {
            Button("Start") { begin() }.buttonStyle(.borderedProminent)
            Button { navigate(.facts(section: "facts", proposed: false)) } label: { Text("See the facts") }.buttonStyle(.bordered)
        }
        if let problem {
            Label(problem, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Brand.needsYou)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func card(_ r: QuizRound, _ q: QuizQuestion) -> some View {
        Text(r.progress).font(.caption).foregroundStyle(.secondary)
        ProgressView(value: Double(r.position), total: Double(max(r.questions.count, 1)))
        Text(q.question).font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        if r.revealed {
            VStack(alignment: .leading, spacing: 8) {
                Text(q.answer).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Button { navigate(.entry(id: q.fact)) } label: { Label("Open the fact", systemImage: "book.closed") }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 12))
            FlowLayout(spacing: 10) {
                Button { answer(true) } label: { Label("I knew it", systemImage: "checkmark") }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.done)
                Button { answer(false) } label: { Label("I didn't", systemImage: "xmark") }
                    .buttonStyle(.bordered)
            }
        } else {
            Button("Show answer") { round?.reveal() }.buttonStyle(.borderedProminent)
            Text("Answer in your head, then check.").font(.caption).foregroundStyle(.secondary)
        }
        Button("Stop") { round = nil }.buttonStyle(.borderless).font(.subheadline)
    }

    @ViewBuilder private func summary(_ r: QuizRound) -> some View {
        Text(r.score).font(.title2.weight(.semibold))
        Text(r.verdict).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        FlowLayout(spacing: 10) {
            Button("Another round") { begin() }.buttonStyle(.borderedProminent)
            Button("Done") { round = nil }.buttonStyle(.bordered)
        }
    }

    private func begin() {
        round = nil
        problem = nil
        loading = true
        Task {
            defer { loading = false }
            do {
                let o = try await app.runAction("quiz.round", jsonOf(("count", count), ("scope", app.currentScope)))
                let qs = QuizQuestion.list(o.data)
                if qs.isEmpty {
                    problem = o.speech.isEmpty ? "No questions came back. Try again in a moment." : o.speech
                } else {
                    round = QuizRound(qs)
                }
            } catch {
                problem = error.userMessage
            }
        }
    }

    private func answer(_ knew: Bool) {
        guard let q = round?.answer(knew) else { return }
        Task {
            do {
                let o = try await app.runAction("quiz.answer", jsonOf(("fact", q.fact), ("correct", knew)))
                if o.status == .failed { app.done(o.speech.isEmpty ? "The answer wasn't saved." : o.speech, error: true) }
            } catch {
                app.done(error.userMessage, error: true)
            }
        }
    }
}
