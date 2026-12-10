import Foundation

public struct QuizQuestion: Equatable, Sendable, Identifiable {
    public var fact: String
    public var question: String
    public var answer: String
    public var id: String { fact + "#" + question }

    /// `quiz.round`'s `questions[]`; ones without a question or a fact are left out.
    public static func list(_ data: JSONObject) -> [QuizQuestion] {
        data.objects("questions").compactMap { o in
            guard let f = o.string("fact"), !f.isEmpty, let q = o.string("question"), !q.isEmpty else { return nil }
            return QuizQuestion(fact: f, question: q, answer: o.string("answer") ?? "")
        }
    }
}

/// A round of the facts quiz: a question, the answer on request, whether the user knew it, then how it went.
public struct QuizRound: Equatable, Sendable {
    public private(set) var questions: [QuizQuestion]
    public private(set) var position = 0
    public private(set) var revealed = false
    public private(set) var results: [Bool] = []

    public init(_ questions: [QuizQuestion]) { self.questions = questions }

    public var current: QuizQuestion? { position < questions.count ? questions[position] : nil }
    public var finished: Bool { !questions.isEmpty && position >= questions.count }
    public var progress: String { "Question \(min(position + 1, questions.count)) of \(questions.count)" }
    public var right: Int { results.filter { $0 }.count }

    public mutating func reveal() { if current != nil { revealed = true } }

    /// Records the answer to the current question and moves on; the question answered, for `quiz.answer`.
    @discardableResult
    public mutating func answer(_ knew: Bool) -> QuizQuestion? {
        guard revealed, let q = current else { return nil }
        results.append(knew)
        revealed = false
        position += 1
        return q
    }

    public var score: String { "\(right) of \(results.count) right" }
    public var verdict: String {
        right == results.count ? "All of them. Those facts come up less often now." : "The ones you missed come back tomorrow."
    }
}
