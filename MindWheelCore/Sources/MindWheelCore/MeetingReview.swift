import Foundation

/// What the Mac suggests after a meeting, from `meeting.get`'s `review`: the notes, what the conversation added, and the
/// entries to create. Nothing is saved until the user files it, and then only what is accepted.
public struct MeetingReview: Equatable, Sendable {
    public struct Suggestion: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var text: String
        public var accepted: Bool
    }

    public struct Proposal: Equatable, Sendable, Identifiable {
        public var id: String
        public var section: String
        public var kind: String?
        public var title: String
        public var summary: String
        public var reason: String?
        public var fromTranscript: Bool
        public var accepted: Bool

        public var label: String {
            switch section {
            case "backlog": return kind == "bug" ? "Bug" : "PBI"
            case "decisions": return "Decision"
            case "facts": return "Fact"
            case "followups": return "Follow-up"
            case "ideas": return "Idea"
            case "architecture": return "Architecture"
            case "references": return "Reference"
            case "notes": return "Note"
            default: return section.prefix(1).uppercased() + section.dropFirst()
            }
        }
    }

    public var summary: Suggestion?
    public var parts: [Suggestion]
    public var proposals: [Proposal]
    public var keepTranscript: Bool
    public var looking: Bool
    public var reply: String?

    public var items: [String] { (summary.map { [$0.id] } ?? []) + parts.map(\.id) + proposals.map(\.id) }

    public var acceptedCount: Int {
        (summary?.accepted == true ? 1 : 0) + parts.filter(\.accepted).count + proposals.filter(\.accepted).count
    }

    public var isEmpty: Bool { items.isEmpty }

    public func accepted(_ item: String) -> Bool {
        if let s = summary, s.id == item { return s.accepted }
        return parts.first { $0.id == item }?.accepted ?? proposals.first { $0.id == item }?.accepted ?? false
    }

    /// The review with one suggestion accepted or rejected, shown at once while the Mac saves it.
    public func with(_ item: String, accepted: Bool) -> MeetingReview {
        var r = self
        if r.summary?.id == item { r.summary?.accepted = accepted }
        r.parts = parts.map { var p = $0; if p.id == item { p.accepted = accepted }; return p }
        r.proposals = proposals.map { var p = $0; if p.id == item { p.accepted = accepted }; return p }
        return r
    }

    /// nil when the meeting isn't waiting for review.
    public static func parse(_ meeting: JSONObject?) -> MeetingReview? {
        guard let r = meeting.obj("review") else { return nil }
        func suggestion(_ o: JSONObject) -> Suggestion? {
            guard let id = o.string("id") else { return nil }
            return Suggestion(id: id, title: o.string("title") ?? "", text: o.string("text") ?? "", accepted: o.bool("accepted") ?? true)
        }
        let proposals: [Proposal] = r.objects("proposals").compactMap { o in
            guard let id = o.string("id") else { return nil }
            let reason = o.string("reason").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            return Proposal(id: id, section: o.string("section") ?? "", kind: o.string("kind"), title: o.string("title") ?? "",
                            summary: o.string("summary") ?? "", reason: reason, fromTranscript: o.bool("fromTranscript") ?? false,
                            accepted: o.bool("accepted") ?? true)
        }
        return MeetingReview(summary: r.obj("summary").flatMap(suggestion), parts: r.objects("parts").compactMap(suggestion),
                             proposals: proposals, keepTranscript: r.bool("keepTranscript") ?? true, looking: r.bool("looking") ?? false,
                             reply: r.string("reply").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }
}

public extension TranscriptLine {
    /// The lines that have `query` in what was said or who said it; every line for an empty query.
    static func filter(_ lines: [TranscriptLine], _ query: String) -> [TranscriptLine] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return lines }
        return lines.filter { $0.text.localizedCaseInsensitiveContains(q) || $0.speaker.localizedCaseInsensitiveContains(q) }
    }

    /// "10:01 · Room", leaving out what's missing.
    var label: String { [time, speaker].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " · ") }
}
