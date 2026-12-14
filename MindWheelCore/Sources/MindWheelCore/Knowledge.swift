import Foundation

/// The knowledge sections the phone lists, with what each holds (as the Android app's Knowledge screen).
public enum KnowledgeSections {
    public static let all: [(id: String, about: String)] = [
        ("notes", "Your notes that don't fit anywhere else yet"),
        ("facts", "What's true about the project, confirmed"),
        ("decisions", "What was decided, and why"),
        ("architecture", "How it is built"),
        ("ideas", "Ideas being explored"),
        ("research", "Research and findings"),
        ("references", "Links and documents"),
        ("discussions", "Open email threads and chats"),
        ("meetings", "Meeting notes"),
        ("followups", "Actions and questions"),
    ]

    /// The sections the Mac has (`hello.sections`), in the phone's order; all of them when the Mac sent none.
    public static func shown(macSections: [String]) -> [(id: String, about: String)] {
        guard !macSections.isEmpty else { return all }
        let have = Set(macSections)
        return all.filter { have.contains($0.id) }
    }

    /// The sections Tags looks through.
    public static func tagged(macSections: [String]) -> [String] { shown(macSections: macSections).map(\.id) }

    /// "New fact", "New decision", "New reference"…
    public static func newTitle(_ section: String) -> String {
        var s = sectionTitle(section).lowercased()
        if s.hasSuffix("s") { s.removeLast() }
        return "New \(s)"
    }
}

/// One entry as `entry.get` gives it: its frontmatter, Markdown body, and for facts the facts linked to it.
public struct EntryDoc: Equatable, Sendable {
    public var id: String
    public var frontmatter: JSONObject
    public var body: String
    public var linked: [EntrySummary]
    /// Private or shared, when the Mac says (`entry.get` `sharing`).
    public var sharing: EntrySharing?
    /// What it suggests for the knowledge base (a note, an idea, a research).
    public var suggestions: [Suggestion]

    public init(id: String, frontmatter: JSONObject = JSONObject(), body: String = "", linked: [EntrySummary] = [],
                sharing: EntrySharing? = nil, suggestions: [Suggestion] = []) {
        self.id = id
        self.frontmatter = frontmatter
        self.body = body
        self.linked = linked
        self.sharing = sharing
        self.suggestions = suggestions
    }

    public static func parse(_ o: JSONObject, id: String) -> EntryDoc {
        EntryDoc(id: o.text("id") ?? id, frontmatter: o.obj("frontmatter") ?? JSONObject(), body: o.string("body") ?? "",
                 linked: EntrySummary.list(o.obj("extra") ?? JSONObject(), key: "linked"),
                 sharing: EntrySharing.parse(o.obj("sharing")), suggestions: Suggestion.list(o))
    }

    /// A note: written as plain text, with its own buttons.
    public var isNote: Bool { section == "notes" || EntryIds.section(id) == "notes" }

    /// A frontmatter value as text: lists joined with ", ", missing as "".
    public func fm(_ key: String) -> String {
        switch frontmatter[key] {
        case .array(let a)?: return a.compactMap(\.text).joined(separator: ", ")
        case let v?: return v.text ?? ""
        case nil: return ""
        }
    }

    public var title: String { fm("title").isEmpty ? id : fm("title") }
    public var summary: String { fm("summary") }
    public var tags: [String] { frontmatter.strings("tags") }
    public var section: String {
        if let s = frontmatter.string("section"), !s.isEmpty { return s }
        let parts = id.split(separator: "/")
        return parts.count >= 2 ? String(parts[parts.count - 2]) : ""
    }
    public var isFact: Bool { section == "facts" }

    /// The entry as a list row.
    public var asSummary: EntrySummary {
        EntrySummary(id: id, section: section, title: title, date: fm("date"), summary: summary, tags: tags, fields: [:])
    }

    /// What shows as chips under the title: "status: open", "waiting on: Sam"…
    public var infoChips: [String] {
        ["status", "kind", "owner", "due", "waiting_on", "date"].filter { !(isNote && $0 == "status") }.compactMap { k in
            let v = fm(k).trimmingCharacters(in: .whitespaces)
            return v.isEmpty ? nil : "\(k.replacingOccurrences(of: "_", with: " ")): \(v)"
        }
    }

    /// `entry.save`'s params for what the user changed: only the keys that differ, and the body only when it does.
    public func changes(title: String, summary: String, tags: [String], body: String) -> JSONObject {
        var fm = JSONObject()
        if title.trimmingCharacters(in: .whitespacesAndNewlines) != self.fm("title") { fm["title"] = .string(title.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if summary.trimmingCharacters(in: .whitespacesAndNewlines) != self.fm("summary") { fm["summary"] = .string(summary.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if Tags.clean(tags) != self.tags { fm["tags"] = .array(Tags.clean(tags).map(JSON.string)) }
        var p = jsonOf(("id", id), ("frontmatter", fm))
        if body != self.body { p["body"] = .string(body) }
        return p
    }
}

public enum Tags {
    /// Tags as typed: split on commas (and spaces after a #), without the #, trimmed, each once.
    public static func parse(_ text: String) -> [String] {
        clean(text.split(whereSeparator: { $0 == "," || $0 == "\n" }).map(String.init))
    }

    public static func clean(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { raw in
            var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while t.hasPrefix("#") { t.removeFirst() }
            t = t.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, seen.insert(t.lowercased()).inserted else { return nil }
            return t
        }
    }

    /// Every tag with how many entries have it, most used first, then by name.
    public static func counts(_ entries: [EntrySummary]) -> [(tag: String, count: Int)] {
        var n: [String: Int] = [:]
        for e in entries { for t in Set(e.tags) { n[t, default: 0] += 1 } }
        return n.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    /// The tags to show in a filter row: the first `limit` unless expanded, but always the picked ones.
    public static func visible(_ all: [String], picked: Set<String>, expanded: Bool, limit: Int = 12) -> [String] {
        if expanded || all.count <= limit { return all }
        let head = Array(all.prefix(limit))
        return head + all.dropFirst(limit).filter { picked.contains($0) }
    }

    /// Entries that have every picked tag.
    public static func filter(_ entries: [EntrySummary], picked: Set<String>) -> [EntrySummary] {
        guard !picked.isEmpty else { return entries }
        return entries.filter { picked.isSubset(of: Set($0.tags)) }
    }
}

/// A line of an entry's Markdown, as the phone shows it: headings bold, bullets as •, code in mono (the Android app's
/// `markdownish`).
public struct MarkdownLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case text, heading, bullet, code, blank }
    public var kind: Kind
    public var text: String
    public var indent: Int

    public init(_ kind: Kind, _ text: String, indent: Int = 0) {
        self.kind = kind
        self.text = text
        self.indent = indent
    }

    public static func lines(_ md: String) -> [MarkdownLine] {
        var out: [MarkdownLine] = []
        var inCode = false
        for raw in md.components(separatedBy: "\n") {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inCode.toggle(); continue }
            if inCode { out.append(MarkdownLine(.code, raw)); continue }
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if out.last?.kind != .blank, !out.isEmpty { out.append(MarkdownLine(.blank, "")) }
                continue
            }
            if let r = trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                out.append(MarkdownLine(.heading, String(trimmed[r.upperBound...])))
                continue
            }
            let lead = raw.prefix { $0 == " " || $0 == "\t" }.count
            if let r = trimmed.range(of: #"^([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
                let marker = trimmed[r].trimmingCharacters(in: .whitespaces)
                let rest = String(trimmed[r.upperBound...])
                let bullet = marker.first?.isNumber == true ? "\(marker) \(rest)" : rest
                out.append(MarkdownLine(.bullet, bullet.replacingOccurrences(of: "[ ] ", with: "☐ ").replacingOccurrences(of: "[x] ", with: "☑ "),
                                        indent: lead / 2))
                continue
            }
            out.append(MarkdownLine(.text, trimmed))
        }
        while out.last?.kind == .blank { out.removeLast() }
        return out
    }
}

/// A discussion as `kb discussion list --json` gives it.
public struct Discussion: Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var status: String
    public var waitingOn: String
    public var updated: String
    public var channel: String

    public static func parse(_ o: JSONObject) -> Discussion {
        Discussion(id: o.text("id") ?? "", title: o.string("title") ?? o.text("id") ?? "", status: o.string("status") ?? "",
                   waitingOn: o.string("waiting_on") ?? "", updated: o.text("updated") ?? "", channel: o.string("channel") ?? "")
    }

    public static func list(_ v: JSON?) -> [Discussion] {
        let objects = v?.array?.compactMap(\.object) ?? v?.object?.objects("discussions") ?? []
        return objects.map(parse).filter { !$0.id.isEmpty }
    }

    public var subtitle: String {
        [status, waitingOn.isEmpty ? "" : "waiting on \(waitingOn)", updated, channel].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Someone MindWheel knows, from `people.list` (or `kb people list --json`).
public struct Person: Equatable, Sendable, Identifiable, Hashable {
    public var name: String
    public var email: String
    public var initials: String
    public var known: Bool

    public var id: String { email.isEmpty ? name : email }

    public static func list(_ v: JSON?) -> [Person] {
        let objects = v?.array?.compactMap(\.object) ?? v?.object?.objects("people") ?? []
        var seen = Set<String>()
        return objects.map {
            Person(name: $0.string("name") ?? "", email: $0.string("email") ?? "", initials: $0.string("initials") ?? "", known: $0.bool("known") ?? false)
        }.filter { !$0.name.isEmpty && seen.insert($0.id).inserted }
    }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || [name, email, initials].contains { $0.localizedCaseInsensitiveContains(q) }
    }

    public var subtitle: String {
        [initials, email, known ? "added by you" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
