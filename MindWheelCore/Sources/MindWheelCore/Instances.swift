import Foundation

/// A knowledge base of its own on the Mac, with its own projects. `path` starts with `~` for the home folder; `exists`
/// is false when its folder is gone; `projects` is how many projects it has.
public struct InstanceInfo: Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var path: String
    public var exists: Bool
    public var projects: Int?

    public init(id: String, name: String, path: String, exists: Bool = true, projects: Int? = nil) {
        self.id = id
        self.name = name
        self.path = path
        self.exists = exists
        self.projects = projects
    }

    public static func parse(_ o: JSONObject) -> InstanceInfo? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let name = o.string("name").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? id
        return InstanceInfo(id: id, name: name, path: o.text("path") ?? "", exists: o.bool("exists") ?? true, projects: o.int("projects"))
    }

    /// "~/MindWheel/Work · 3 projects", or that its folder is gone.
    public var detail: String {
        if !exists { return "\(path) · its folder is gone" }
        guard let n = projects else { return path }
        return "\(path) · \(n == 1 ? "1 project" : "\(n) projects")"
    }
}

/// What `instances.list` answers.
public struct InstanceList: Equatable, Sendable {
    public var current: String?
    public var instances: [InstanceInfo]

    public init(current: String?, instances: [InstanceInfo]) {
        self.current = current
        self.instances = instances
    }

    public var open: InstanceInfo? { instances.first { $0.id == current } }
    public func find(_ id: String?) -> InstanceInfo? { instances.first { $0.id == id } }

    /// Choosing where a new project goes only makes sense with somewhere else to put it.
    public var hasChoice: Bool { instances.count > 1 }

    public static func parse(_ o: JSONObject) -> InstanceList {
        InstanceList(current: o.text("current").flatMap { $0.isEmpty ? nil : $0 }, instances: o.objects("instances").compactMap(InstanceInfo.parse))
    }

    /// `instance.create`: a new instance called `name` in the Mac folder `path`, opened at once with `open`.
    public static func createParams(name: String, path: String, open: Bool) -> JSONObject {
        jsonOf(("name", name.trimmingCharacters(in: .whitespacesAndNewlines)), ("path", path), ("open", open ? true : nil))
    }

    /// Why the new-instance form can't be sent yet, or nil when it can.
    public static func createProblem(name: String, path: String?) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give the instance a name." }
        if (path ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return "Choose a folder on the Mac for it." }
        return nil
    }
}

/// What `instance.switch` and `instance.create` answer: `switching` is true when MindWheel now restarts on the Mac.
public struct InstanceSwitchAnswer: Equatable, Sendable {
    public var id: String?
    public var switching: Bool

    public init(id: String?, switching: Bool) {
        self.id = id
        self.switching = switching
    }

    public static func parse(_ o: JSONObject) -> InstanceSwitchAnswer {
        InstanceSwitchAnswer(id: o.text("id").flatMap { $0.isEmpty ? nil : $0 }, switching: o.bool("switching") == true)
    }
}
