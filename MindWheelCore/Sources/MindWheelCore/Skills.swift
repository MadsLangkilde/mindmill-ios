import Foundation

private func nonBlank(_ s: String?) -> String? {
    guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return s
}

/// A skill or command the session's AI can use, as `skills.list` gives it.
public struct SkillInfo: Equatable, Sendable, Hashable, Identifiable {
    public var name: String
    public var command: String
    public var description: String
    /// plugin, user, project or command.
    public var source: String
    public var plugin: String?
    /// user: in every project; project: only in `scope`'s repository. Set for the user's own skills.
    public var location: String?
    public var scope: String?
    public var editable: Bool
    /// What goes after the command (`[on|off]`), when it takes something.
    public var argumentHint: String?

    public var id: String { command }

    public init(name: String, command: String, description: String = "", source: String = "", plugin: String? = nil,
                location: String? = nil, scope: String? = nil, editable: Bool = false, argumentHint: String? = nil) {
        self.argumentHint = argumentHint
        self.name = name
        self.command = command
        self.description = description
        self.source = source
        self.plugin = plugin
        self.location = location
        self.scope = scope
        self.editable = editable
    }

    /// The user's own skill: one they can open, change and delete.
    public var isOwn: Bool { location == "user" || location == "project" || source == "user" || source == "project" }

    /// Where it comes from, in a word or two: the plugin's name, Mine, This project or Command.
    public var sourceLabel: String {
        if location == "project" || source == "project" { return "This project" }
        if location == "user" || source == "user" { return "Mine" }
        if source == "command" { return "Command" }
        if let p = nonBlank(plugin) { return p }
        let bare = command.hasPrefix("/") ? String(command.dropFirst()) : command
        if let colon = bare.firstIndex(of: ":"), colon != bare.startIndex { return String(bare[..<colon]) }
        return "Plugin"
    }

    var bare: String { (command.hasPrefix("/") ? String(command.dropFirst()) : command).lowercased() }
    var tail: String { bare.firstIndex(of: ":").map { String(bare[bare.index(after: $0)...]) } ?? bare }

    public static func parse(_ o: JSONObject) -> SkillInfo? {
        let name = nonBlank(o.string("name"))
        guard let command = nonBlank(o.string("command")) ?? name.map({ "/\($0)" }) else { return nil }
        return SkillInfo(name: name ?? String(command.drop { $0 == "/" }), command: command.hasPrefix("/") ? command : "/\(command)",
                         description: (o.string("description") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                         source: o.string("source") ?? "", plugin: nonBlank(o.string("plugin")), location: nonBlank(o.string("location")),
                         scope: nonBlank(o.string("scope")), editable: o.bool("editable") == true,
                         argumentHint: nonBlank(o.string("argumentHint")))
    }

    public static func list(_ o: JSONObject?) -> [SkillInfo] {
        var seen = Set<String>()
        return o.objects("skills").compactMap(parse).filter { seen.insert($0.command).inserted }
    }
}

/// The slash list over a message box: what to offer for what the user typed.
public enum SlashSkills {
    /// What follows the slash while the text is a command being typed (starts with `/`, no space yet); else nil.
    public static func query(_ text: String) -> String? {
        guard text.hasPrefix("/"), !text.contains(where: \.isWhitespace) else { return nil }
        return String(text.dropFirst())
    }

    /// Exact matches first, then those that start with it (the command, or the part after `plugin:`), then those with
    /// a word that does (`rev` finds `code-review`), then those that contain it, then those with its letters in order
    /// (`cmpt` finds `compact`), then those whose description contains it; each group shortest first. An empty query
    /// lists them all as given. The Mac's `SkillCatalog.matches`.
    public static func matches(_ skills: [SkillInfo], _ query: String) -> [SkillInfo] {
        var q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.hasPrefix("/") { q.removeFirst() }
        if q.isEmpty { return skills }
        func rank(_ s: SkillInfo) -> Int? {
            if s.bare == q || s.tail == q { return 0 }
            if s.bare.hasPrefix(q) || s.tail.hasPrefix(q) { return 1 }
            if s.tail.split(whereSeparator: { "-_:.".contains($0) }).contains(where: { $0.hasPrefix(q) }) { return 2 }
            if s.bare.contains(q) { return 3 }
            if q.count >= 3, inOrder(q, in: s.tail) { return 4 }
            if q.count >= 3, s.description.lowercased().contains(q) { return 5 }
            return nil
        }
        return skills.compactMap { s in rank(s).map { ($0, s) } }
            .sorted { a, b in
                if a.0 != b.0 { return a.0 < b.0 }
                if a.1.tail.count != b.1.tail.count { return a.1.tail.count < b.1.tail.count }
                return a.1.bare < b.1.bare
            }
            .map(\.1)
    }

    static func inOrder(_ query: String, in text: String) -> Bool {
        var rest = Substring(text)
        for ch in query {
            guard let i = rest.firstIndex(of: ch) else { return false }
            rest = rest[rest.index(after: i)...]
        }
        return true
    }

    /// What picking `skill` puts in the message box.
    public static func insert(_ skill: SkillInfo) -> String { skill.command + " " }
}

/// The skills screen's groups, in order; an empty group is left out.
public enum SkillGroups {
    public struct Group: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var skills: [SkillInfo]
    }

    public static func of(_ skills: [SkillInfo]) -> [Group] {
        let mine = skills.filter { $0.location == "user" || ($0.location == nil && $0.source == "user") }
        let project = skills.filter { $0.location == "project" || ($0.location == nil && $0.source == "project") }
        let commands = skills.filter { $0.source == "command" && !mine.contains($0) && !project.contains($0) }
        let plugins = skills.filter { !mine.contains($0) && !project.contains($0) && !commands.contains($0) }
        return [Group(id: "mine", title: "Mine", skills: mine), Group(id: "project", title: "This project", skills: project),
                Group(id: "plugins", title: "From plugins", skills: plugins), Group(id: "commands", title: "Commands", skills: commands)]
            .filter { !$0.skills.isEmpty }
            .map { g in var c = g; c.skills = g.skills.sorted { $0.command.lowercased() < $1.command.lowercased() }; return c }
    }
}

public struct PluginInfo: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var marketplace: String
    public var version: String
    public var scope: String
    public var enabled: Bool
    public var description: String

    public static func parse(_ o: JSONObject) -> PluginInfo? {
        guard let id = nonBlank(o.text("id")) else { return nil }
        return PluginInfo(id: id, name: nonBlank(o.string("name")) ?? String(id.split(separator: "@").first ?? Substring(id)),
                          marketplace: o.string("marketplace") ?? "", version: o.text("version") ?? "", scope: o.string("scope") ?? "",
                          enabled: o.bool("enabled") ?? true, description: o.string("description") ?? "")
    }
}

public struct AvailablePlugin: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var marketplace: String
    public var description: String
    public var installs: Int?

    public static func parse(_ o: JSONObject) -> AvailablePlugin? {
        guard let id = nonBlank(o.text("id")) else { return nil }
        return AvailablePlugin(id: id, name: nonBlank(o.string("name")) ?? String(id.split(separator: "@").first ?? Substring(id)),
                               marketplace: o.string("marketplace") ?? "", description: o.string("description") ?? "", installs: o.int("installs"))
    }
}

/// `plugins.list`: what is installed, and what the marketplaces offer that isn't.
public struct Plugins: Equatable, Sendable {
    public var installed: [PluginInfo]
    public var available: [AvailablePlugin]

    public static func parse(_ o: JSONObject) -> Plugins {
        let installed = o.objects("plugins").compactMap(PluginInfo.parse)
        let ids = Set(installed.map(\.id))
        return Plugins(installed: installed, available: o.objects("available").compactMap(AvailablePlugin.parse).filter { !ids.contains($0.id) })
    }
}

public struct McpServer: Equatable, Sendable, Hashable, Identifiable {
    public var name: String
    public var target: String
    /// connected, needsAuth, failed or unknown.
    public var status: String
    /// user, claude.ai or plugin.
    public var origin: String
    public var removable: Bool

    public var id: String { name }

    public var statusTitle: String {
        switch status {
        case "connected": return "Connected"
        case "needsAuth": return "Needs sign-in"
        case "failed": return "Failed"
        default: return "Unknown"
        }
    }

    public var originTitle: String {
        switch origin {
        case "user": return "Added by you"
        case "claude.ai": return "Connector"
        case "plugin": return "From a plugin"
        default: return origin
        }
    }

    public static func parse(_ o: JSONObject) -> McpServer? {
        guard let name = nonBlank(o.string("name")) else { return nil }
        return McpServer(name: name, target: o.string("target") ?? "", status: o.string("status") ?? "unknown", origin: o.string("origin") ?? "",
                         removable: o.bool("removable") == true)
    }
}

public struct McpServers: Equatable, Sendable {
    public var servers: [McpServer]
    public var connectorsURL: String?

    public static func parse(_ o: JSONObject) -> McpServers {
        McpServers(servers: o.objects("servers").compactMap(McpServer.parse),
                   connectorsURL: o.string("connectorsURL").flatMap { $0.hasPrefix("http://") || $0.hasPrefix("https://") ? $0 : nil })
    }

    /// A name the Mac can add a server under, and an http(s) address: else what is wrong.
    public static func problem(name: String, url: String) -> String? {
        let u = url.trimmingCharacters(in: .whitespaces)
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Give it a name." }
        if name.contains(where: \.isWhitespace) { return "The name can't have spaces." }
        if !(u.hasPrefix("https://") || u.hasPrefix("http://")) { return "The address starts with https://." }
        return nil
    }
}
