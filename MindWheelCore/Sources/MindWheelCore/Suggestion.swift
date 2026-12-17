import Foundation

/// What a session, note or review suggests adding to the knowledge base: an inbox entry waiting for the user, added
/// with `inbox.approve` and dismissed with `inbox.reject`. `section` is where it goes when added.
public struct Suggestion: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var section: String
    public var title: String
    public var summary: String
    public var reason: String

    public init(id: String, section: String, title: String, summary: String = "", reason: String = "") {
        self.id = id
        self.section = section
        self.title = title
        self.summary = summary
        self.reason = reason
    }

    public static func parse(_ o: JSONObject) -> Suggestion? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let title = o.string("title").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? id
        return Suggestion(id: id, section: o.string("section") ?? "", title: title, summary: o.string("summary") ?? "", reason: o.string("reason") ?? "")
    }

    /// `suggestions[]` of `session.get` or `entry.get`; none from a Mac that doesn't send them.
    public static func list(_ o: JSONObject?) -> [Suggestion] {
        var seen = Set<String>()
        return o.objects("suggestions").compactMap(parse).filter { seen.insert($0.id).inserted }
    }
}

/// Adding suggestions: `inbox.approve` with `ids[]`, and for one suggestion a note Claude works in before it is added
/// (which takes a while on the Mac). Dismissing: `inbox.reject` with `ids[]`.
public enum SuggestionDecision {
    /// Long enough for Claude to rewrite a suggestion with a note.
    public static let noteTimeout: TimeInterval = 300

    public static func note(_ text: String?) -> String? {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    public static func addTitle(note text: String?) -> String { note(text) == nil ? "Add" : "Add with Note" }

    /// A note goes only with a single suggestion.
    public static func approveParams(ids: [String], note text: String? = nil) -> JSONObject {
        jsonOf(("ids", ids), ("note", ids.count == 1 ? note(text) : nil))
    }

    public static func rejectParams(ids: [String]) -> JSONObject { jsonOf(("ids", ids)) }
}
