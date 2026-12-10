import Foundation

/// A scope from `hello`: part of a project (a Mac older than projects sends none), or the project-wide one when `wide`.
public struct Scope: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var project: String?
    public var projectTitle: String?
    public var wide: Bool

    public init(id: String, title: String, project: String? = nil, projectTitle: String? = nil, wide: Bool = false) {
        self.id = id
        self.title = title
        self.project = project
        self.projectTitle = projectTitle
        self.wide = wide
    }

    public static func parse(_ o: JSONObject) -> Scope? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let project = o.text("project").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        return Scope(id: id, title: o.string("title") ?? id, project: project, projectTitle: o.string("projectTitle"), wide: o.bool("wide") == true)
    }
}

/// One project's scopes for a picker: the project-wide scope first. `title` is nil for scopes of no project.
public struct ScopeGroup: Equatable, Sendable, Identifiable {
    public var project: String?
    public var title: String?
    public var scopes: [Scope]
    public var id: String { project ?? "-" }
}

public enum Scopes {
    /// The Mac's scopes by project, projects in the order they first appear, each with its project-wide scope first.
    public static func grouped(_ scopes: [Scope]) -> [ScopeGroup] {
        var order: [String?] = []
        var by: [String: [Scope]] = [:]
        for s in scopes {
            let k = s.project ?? "\u{0}"
            if by[k] == nil { order.append(s.project); by[k] = [] }
            by[k]!.append(s)
        }
        return order.map { project in
            let list = by[project ?? "\u{0}"]!
            let title = project.map { p in
                list.compactMap { $0.projectTitle?.isEmpty == false ? $0.projectTitle : nil }.first ?? list.first { $0.wide }?.title ?? p
            }
            return ScopeGroup(project: project, title: title, scopes: list.filter(\.wide) + list.filter { !$0.wide })
        }
    }

    /// The scope the phone works in: its own choice while the Mac still has it, else the Mac's current one. Without a
    /// list from the Mac (not connected yet), the choice as it is.
    public static func resolve(chosen: String?, macCurrent: String?, scopes: [Scope]?) -> String? {
        guard let scopes else { return chosen ?? macCurrent }
        if let chosen, scopes.contains(where: { $0.id == chosen }) { return chosen }
        if let macCurrent, scopes.isEmpty || scopes.contains(where: { $0.id == macCurrent }) { return macCurrent }
        return scopes.first?.id ?? chosen
    }

    /// How a scope reads on its own, outside its group ("Acme Go · Android").
    public static func label(_ s: Scope) -> String {
        guard let p = s.projectTitle, !p.isEmpty, p != s.title else { return s.title }
        return "\(p) · \(s.title)"
    }
}
