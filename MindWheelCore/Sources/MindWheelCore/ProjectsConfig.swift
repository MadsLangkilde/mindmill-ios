import Foundation

/// A folder on the Mac a project's code lives in. Paths start with `~` for the Mac user's home folder.
public struct ProjectLocation: Equatable, Sendable, Hashable {
    public var name: String
    public var path: String
    public var exists: Bool
    public var repository: Bool

    public init(name: String, path: String, exists: Bool = true, repository: Bool = false) {
        self.name = name
        self.path = path
        self.exists = exists
        self.repository = repository
    }

    public static func parse(_ o: JSONObject) -> ProjectLocation? {
        guard let path = o.text("path"), !path.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ProjectLocation(name: o.string("name") ?? lastSegment(path), path: path, exists: o.bool("exists") ?? true, repository: o.bool("repository") == true)
    }

    public static func lastSegment(_ path: String) -> String {
        var p = Substring(path)
        while p.hasSuffix("/") { p = p.dropLast() }
        let last = p.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        return last.trimmingCharacters(in: .whitespaces).isEmpty ? path : last
    }
}

/// One scope of a project. `key` tells scopes apart on the phone, also new ones that have no `id` until the Mac saves
/// them. `paths` are the project's locations it works on, `includes` other scopes of the project it also shows,
/// `related` scopes whose knowledge it reads.
public struct ProjectScope: Equatable, Sendable, Hashable, Identifiable {
    public var key: String
    public var id: String?
    public var title: String
    public var wide: Bool
    public var paths: [String]
    public var remotes: [String]
    public var includes: [String]
    public var related: [String]
    /// How many entries it holds, as the Mac counted them; they move to the project-wide scope when it is deleted.
    public var entries: Int?

    public init(key: String, id: String?, title: String, wide: Bool = false, paths: [String] = [], remotes: [String] = [],
                includes: [String] = [], related: [String] = [], entries: Int? = nil) {
        self.key = key
        self.id = id
        self.title = title
        self.wide = wide
        self.paths = paths
        self.remotes = remotes
        self.includes = includes
        self.related = related
        self.entries = entries
    }

    public static func parse(_ o: JSONObject) -> ProjectScope? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ProjectScope(key: keyOf(id), id: id, title: o.string("title") ?? id, wide: o.bool("wide") == true,
                            paths: o.strings("paths"), remotes: o.strings("remotes"), includes: o.strings("includes"),
                            related: o.strings("related"), entries: o.int("entries"))
    }

    public static func keyOf(_ id: String) -> String { "id:\(id)" }
}

public struct ProjectInfo: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var locations: [ProjectLocation]
    public var scopes: [ProjectScope]

    public var wideScope: ProjectScope? { scopes.first { $0.wide } }

    public static func parse(_ o: JSONObject) -> ProjectInfo? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ProjectInfo(id: id, title: o.string("title") ?? id, locations: o.objects("locations").compactMap(ProjectLocation.parse),
                           scopes: o.objects("scopes").compactMap(ProjectScope.parse))
    }
}

/// A scope another scope can read knowledge from, with its project's title for telling them apart.
public struct ScopeRef: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var project: String
    public var projectTitle: String
}

/// What `projects.config.get` answers.
public struct ProjectsConfig: Equatable, Sendable {
    public var current: String?
    public var home: String?
    public var projects: [ProjectInfo]

    public func project(_ id: String?) -> ProjectInfo? { projects.first { $0.id == id } }

    /// Every saved scope of every project, in the Mac's order.
    public var allScopes: [ScopeRef] {
        projects.flatMap { p in p.scopes.compactMap { s in s.id.map { ScopeRef(id: $0, title: s.title, project: p.id, projectTitle: p.title) } } }
    }

    public func scopeTitle(_ id: String?) -> String? { allScopes.first { $0.id == id }?.title }

    public static func parse(_ o: JSONObject) -> ProjectsConfig {
        ProjectsConfig(current: o.text("current").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }, home: o.string("home"),
                       projects: o.objects("projects").compactMap(ProjectInfo.parse))
    }
}

/// What `folders.list` answers: the folders in `path`; `parent` is nil at the Mac user's home folder.
public struct FolderListing: Equatable, Sendable {
    public struct Folder: Equatable, Sendable, Hashable, Identifiable {
        public var name: String
        public var path: String
        public var repository: Bool
        public var id: String { path }

        public init(name: String, path: String, repository: Bool) {
            self.name = name
            self.path = path
            self.repository = repository
        }
    }

    public var path: String
    public var parent: String?
    public var folders: [Folder]

    public var name: String { ProjectLocation.lastSegment(path) }

    public static func parse(_ o: JSONObject) -> FolderListing {
        FolderListing(
            path: o.text("path") ?? "~",
            parent: o.text("parent").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
            folders: o.objects("folders").compactMap { f in
                guard let path = f.text("path"), !path.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return Folder(name: f.string("name") ?? ProjectLocation.lastSegment(path), path: path, repository: f.bool("repository") == true)
            }
        )
    }
}

/// A project being made or changed on the phone. Every edit returns a new draft; `problems` are what the phone can
/// see before asking the Mac, and `forSave` is the `projects.config.save` request.
public struct ProjectDraft: Equatable, Sendable {
    /// The saved project's id; nil for a new one.
    public var id: String?
    public var title: String
    /// A new project's folder id; blank lets the Mac make it from the title.
    public var newId: String
    public var locations: [ProjectLocation]
    public var scopes: [ProjectScope]
    private var nextKey: Int

    public init(id: String?, title: String, newId: String = "", locations: [ProjectLocation] = [], scopes: [ProjectScope] = []) {
        self.id = id
        self.title = title
        self.newId = newId
        self.locations = locations
        self.scopes = scopes
        nextKey = 1
    }

    public var isNew: Bool { id == nil }

    public var wideScope: ProjectScope? { scopes.first { $0.wide } }

    public func scope(_ key: String) -> ProjectScope? { scopes.first { $0.key == key } }

    public func withTitle(_ t: String) -> ProjectDraft { var d = self; d.title = t; return d }
    public func withNewId(_ t: String) -> ProjectDraft { var d = self; d.newId = t; return d }

    /// Adds the folder at `path` as a location (once). The project-wide scope covers everything without paths of its own.
    public func addLocation(_ path: String, name: String? = nil, repository: Bool = false) -> ProjectDraft {
        if locations.contains(where: { $0.path == path }) { return self }
        var d = self
        d.locations.append(ProjectLocation(name: name ?? ProjectLocation.lastSegment(path), path: path, exists: true, repository: repository))
        return d
    }

    public func renameLocation(_ path: String, _ name: String) -> ProjectDraft {
        var d = self
        d.locations = locations.map { var l = $0; if l.path == path { l.name = name }; return l }
        return d
    }

    /// Removes a location and stops every scope working on it.
    public func removeLocation(_ path: String) -> ProjectDraft {
        var d = self
        d.locations = locations.filter { $0.path != path }
        d.scopes = scopes.map { var s = $0; s.paths.removeAll { $0 == path }; return s }
        return d
    }

    /// A new scope, which gets its id from its title when saved. The first scope of a project is the project-wide one.
    public func addScope(_ title: String = "") -> ProjectDraft {
        var d = self
        d.scopes.append(ProjectScope(key: "new:\(nextKey)", id: nil, title: title, wide: scopes.isEmpty))
        d.nextKey += 1
        return d
    }

    private func change(_ key: String, _ f: (inout ProjectScope) -> Void) -> ProjectDraft {
        var d = self
        d.scopes = scopes.map { var s = $0; if s.key == key { f(&s) }; return s }
        return d
    }

    public func renameScope(_ key: String, _ title: String) -> ProjectDraft { change(key) { $0.title = title } }

    /// The project-wide scope can't be removed while it is the only place other scopes' entries could move to.
    public func canRemove(_ key: String) -> Bool { scope(key)?.wide != true || scopes.count == 1 }

    /// Removes a scope; scopes that included or read it stop doing so. A saved one is deleted on save (`removedScopes`).
    public func removeScope(_ key: String) -> ProjectDraft {
        guard let gone = scope(key), canRemove(key) else { return self }
        var d = self
        d.scopes = scopes.filter { $0.key != key }.map { s in
            guard let id = gone.id else { return s }
            var s = s
            s.includes.removeAll { $0 == id }
            s.related.removeAll { $0 == id }
            return s
        }
        return d
    }

    /// Makes `key` the one project-wide scope. It shows everything, so it no longer needs to include others.
    public func setWide(_ key: String) -> ProjectDraft {
        var d = self
        d.scopes = scopes.map { s in
            var s = s
            s.wide = s.key == key
            if s.wide { s.includes = [] }
            return s
        }
        return d
    }

    public func togglePath(_ key: String, _ path: String) -> ProjectDraft { change(key) { $0.paths = Self.toggled($0.paths, path) } }
    public func toggleInclude(_ key: String, _ otherId: String) -> ProjectDraft { change(key) { $0.includes = Self.toggled($0.includes, otherId) } }
    public func toggleRelated(_ key: String, _ otherId: String) -> ProjectDraft { change(key) { $0.related = Self.toggled($0.related, otherId) } }

    /// Saved scopes of this project that `key` can also show: the others, not the project-wide one.
    public func includable(_ key: String) -> [ProjectScope] { scopes.filter { $0.key != key && $0.id != nil && !$0.wide } }

    /// Scopes `key` can read knowledge from: every other saved scope, of this project and the others.
    public func readable(_ key: String, all: [ScopeRef]) -> [ScopeRef] {
        let me = scope(key)?.id
        let here = scopes.compactMap { s in s.id.map { ScopeRef(id: $0, title: s.title, project: id ?? "", projectTitle: title) } }
        return (here + all.filter { r in !here.contains { $0.id == r.id } }).filter { $0.id != me }
    }

    /// Saved scopes of `original` that saving this draft deletes.
    public func removedScopes(_ original: ProjectInfo?) -> [ProjectScope] {
        let kept = Set(scopes.compactMap(\.id))
        return (original?.scopes ?? []).filter { s in s.id.map { !kept.contains($0) } ?? false }
    }

    public func problems() -> [String] {
        var out: [String] = []
        if title.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Give the project a title.") }
        let nid = newId.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNew && !nid.isEmpty && nid.contains(where: { $0.isWhitespace || $0 == "/" }) { out.append("The id can't have spaces or slashes.") }
        if locations.isEmpty { out.append("Add at least one location: a folder on the Mac the project's code is in.") }
        if locations.contains(where: { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }) { out.append("Every location needs a name.") }
        for n in Self.duplicates(locations.map(\.name)) { out.append("Two locations are called “\(n)”.") }
        if scopes.contains(where: { $0.title.trimmingCharacters(in: .whitespaces).isEmpty }) { out.append("Every scope needs a title.") }
        for n in Self.duplicates(scopes.map(\.title)) { out.append("Two scopes are called “\(n)”.") }
        return out
    }

    /// What `projects.config.save` gets.
    public func forSave() -> JSONObject {
        let nid = newId.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = jsonOf(
            ("title", title.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("newId", isNew && !nid.isEmpty ? nid : nil),
            ("locations", locations.map { jsonOf(("name", $0.name.trimmingCharacters(in: .whitespacesAndNewlines)), ("path", $0.path)) }),
            ("scopes", scopes.map { s in
                jsonOf(("id", s.id), ("title", s.title.trimmingCharacters(in: .whitespacesAndNewlines)), ("wide", s.wide),
                       ("paths", s.paths.filter { p in locations.contains { $0.path == p } }),
                       ("remotes", s.remotes), ("includes", s.includes), ("related", s.related))
            })
        )
        return jsonOf(("id", id ?? ""), ("project", project))
    }

    public static func from(_ p: ProjectInfo) -> ProjectDraft { ProjectDraft(id: p.id, title: p.title, locations: p.locations, scopes: p.scopes) }

    public static func new() -> ProjectDraft { ProjectDraft(id: nil, title: "") }

    private static func toggled(_ list: [String], _ v: String) -> [String] { list.contains(v) ? list.filter { $0 != v } : list + [v] }

    private static func duplicates(_ names: [String]) -> [String] {
        var order: [String] = []
        var groups: [String: [String]] = [:]
        for n in names.map({ $0.trimmingCharacters(in: .whitespaces) }) where !n.isEmpty {
            let k = n.lowercased()
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(n)
        }
        return order.compactMap { k in groups[k]!.count > 1 ? groups[k]!.first : nil }
    }
}
