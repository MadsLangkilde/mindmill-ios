import Foundation

extension Suggestion {
    /// What the bar says after a decision: “Title” for one, "3 suggestions" for several.
    public static func doneText(_ list: [Suggestion], added: Bool) -> String {
        let what = list.count == 1 ? "“\(list[0].title)”" : "\(list.count) suggestions"
        return added ? "Added \(what)." : "Dismissed \(what)."
    }
}

/// Whether an entry is private (only in the knowledge base on the Mac) or shared (a copy in the project's
/// repository), as `entry.get` and `entry.share` say it. `title` says it in words.
public struct EntrySharing: Equatable, Sendable, Hashable {
    public var state: String
    public var title: String
    public var shared: Bool
    public var canChange: Bool
    public var repo: String?

    public init(state: String, title: String, shared: Bool, canChange: Bool, repo: String? = nil) {
        self.state = state
        self.title = title
        self.shared = shared
        self.canChange = canChange
        self.repo = repo
    }

    /// What to ask before making a shared entry private: it leaves the repository.
    public func privateQuestion() -> String {
        "Making it private removes it from " + (repo.map { "the \($0) repository" } ?? "the project's repository") +
            ". It stays in your knowledge base on the Mac."
    }

    public static func parse(_ o: JSONObject?) -> EntrySharing? {
        guard let o else { return nil }
        let state = o.string("state") ?? ""
        let shared = o.bool("shared") ?? ["uncommitted", "unpushed", "pushed"].contains(state)
        let title = o.string("title").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? (shared ? "Shared" : "Private")
        return EntrySharing(state: state, title: title, shared: shared, canChange: o.bool("canChange") == true,
                            repo: o.string("repo").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }

    /// `entry.share`'s answer: its `sharing`, or the answer itself when it is one; else this one switched.
    public func after(_ r: JSONObject, shared: Bool) -> EntrySharing {
        if let s = EntrySharing.parse(r.obj("sharing")) { return s }
        if r["state"] != nil, let s = EntrySharing.parse(r) { return s }
        var c = self
        c.shared = shared
        return c
    }
}

/// Whether a kind of entry is private or shared when it is made (`sharing.defaults`).
public struct SharingDefault: Equatable, Sendable, Hashable, Identifiable {
    public var section: String
    public var title: String
    public var shared: Bool
    public var id: String { section }
}

public struct SharingDefaults: Equatable, Sendable {
    public var scope: String?
    public var repo: String?
    public var defaults: [SharingDefault]

    /// Without a repository everything stays private and nothing can change.
    public var canShare: Bool { repo != nil }

    public func with(_ section: String, shared: Bool) -> SharingDefaults {
        var c = self
        c.defaults = defaults.map { d in var x = d; if d.section == section { x.shared = shared }; return x }
        return c
    }

    public static func parse(_ o: JSONObject) -> SharingDefaults {
        SharingDefaults(
            scope: o.string("scope"),
            repo: o.string("repo").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
            defaults: o.objects("defaults").compactMap { d in
                guard let section = d.string("section"), !section.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return SharingDefault(section: section, title: d.string("title") ?? (section.prefix(1).uppercased() + section.dropFirst()),
                                      shared: d.string("visibility") == "shared")
            })
    }

    public static func visibility(_ shared: Bool) -> String { shared ? "shared" : "private" }

    /// What the bar says after `sharing.setDefault`.
    public static func doneText(title: String, shared: Bool, changed: Int) -> String {
        "New \(title.lowercased()) are \(shared ? "shared" : "private") from now on." + (changed > 0 ? " \(changed) already there changed too." : "")
    }
}

/// What an entry id (`scope/section/2026-11-20-name`) says about the entry.
public enum EntryIds {
    /// The section an id is in, or nil for an id without one.
    public static func section(_ id: String) -> String? {
        let parts = id.split(separator: "/").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return parts.count >= 3 ? parts[parts.count - 2] : nil
    }
}

/// A note is written as plain text; its title is optional.
public enum NoteText {
    public static let titleLength = 60

    /// A title for a note that has none: its first line, cut at a word near `titleLength`.
    public static func titleFrom(_ text: String) -> String {
        let strip = CharacterSet(charactersIn: "#-* ")
        guard let line = text.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            .map({ String($0.unicodeScalars.drop { strip.contains($0) }.map(Character.init)) })
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return "Note" }
        if line.count <= titleLength { return line }
        let cut = String(line.prefix(titleLength))
        let kept: String
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= titleLength / 2 {
            kept = String(cut[..<space])
        } else {
            kept = cut
        }
        var trimmed = kept
        while let last = trimmed.last, [",", ".", ";", ":"].contains(last) { trimmed.removeLast() }
        return trimmed + "…"
    }

    public static func statusTitle(_ status: String?) -> String { status == "filed" ? "Filed" : "Open" }
}
