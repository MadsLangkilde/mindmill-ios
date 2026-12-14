import Foundation

/// The answer of `action.run` / `action.confirm` / `action.cancel`.
public struct ActionOutcome: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case done, needsConfirmation, failed, cancelled }

    public var status: Status
    public var speech: String
    public var data: JSONObject
    public var token: String?
    /// The whole `data`, which may also be a list or a plain value.
    public var dataValue: JSON?

    public init(status: Status, speech: String, data: JSONObject = JSONObject(), token: String? = nil, dataValue: JSON? = nil) {
        self.status = status
        self.speech = speech
        self.data = data
        self.token = token
        self.dataValue = dataValue
    }

    public var ok: Bool { status == .done }

    public static func parse(_ o: JSONObject) -> ActionOutcome {
        let status: Status
        switch o.string("status") {
        case "done": status = .done
        case "needs_confirmation": status = .needsConfirmation
        case "cancelled": status = .cancelled
        default: status = .failed
        }
        let raw = o["data"].flatMap { $0.isNull ? nil : $0 }
        return ActionOutcome(status: status, speech: o.string("speech") ?? "", data: o.obj("data") ?? JSONObject(), token: o.string("token"), dataValue: raw)
    }
}

/// Runs an action through the Mac's action layer. When the Mac asks for confirmation, `ask` gets the question (a
/// dialog, or the voice screen) and its yes or no becomes `action.confirm` or `action.cancel`.
@MainActor
public final class ActionRunner {
    public typealias Call = @MainActor (String, JSONObject) async throws -> JSONObject
    private let call: Call
    private let ask: @MainActor (String) async -> Bool

    public init(call: @escaping Call, ask: @escaping @MainActor (String) async -> Bool) {
        self.call = call
        self.ask = ask
    }

    public func run(_ name: String, _ params: JSONObject = JSONObject(), voice: Bool = false) async throws -> ActionOutcome {
        let first = ActionOutcome.parse(try await call("action.run", jsonOf(("name", name), ("params", params), ("voice", voice ? true : nil))))
        guard first.status == .needsConfirmation else { return first }
        guard let token = first.token else { var f = first; f.status = .failed; return f }
        if await ask(first.speech) {
            return ActionOutcome.parse(try await call("action.confirm", jsonOf(("token", token))))
        }
        _ = try? await call("action.cancel", jsonOf(("token", token)))
        return ActionOutcome(status: .cancelled, speech: "Cancelled.")
    }
}

/// One parameter of an action, from the JSON schema in `actions.list`.
public struct ActionParamSpec: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case string, integer, number, boolean, strings }

    public var name: String
    public var type: Kind
    public var about: String
    public var required: Bool
    public var choices: [String]

    public var id: String { name }
    /// "max_parallel" → "Max parallel".
    public var label: String { humanize(name) }

    public init(name: String, type: Kind, about: String = "", required: Bool = false, choices: [String] = []) {
        self.name = name
        self.type = type
        self.about = about
        self.required = required
        self.choices = choices
    }

    public static func parse(_ name: String, _ schema: JSONObject?, required: Bool) -> ActionParamSpec {
        let type: Kind
        switch schema.string("type") {
        case "integer": type = .integer
        case "number": type = .number
        case "boolean": type = .boolean
        case "array": type = .strings
        default: type = .string
        }
        let choices = schema?["enum"]?.array?.compactMap(\.text) ?? []
        return ActionParamSpec(name: name, type: type, about: schema.string("description") ?? "", required: required, choices: choices)
    }
}

/// One action of `actions.list`: what voice, the Mac's buttons and the phone can all run.
public struct ActionInfo: Equatable, Sendable, Identifiable, Hashable {
    public var name: String
    public var about: String
    public var risk: String
    public var area: String
    public var params: [ActionParamSpec]

    public var id: String { name }
    public static func == (a: ActionInfo, b: ActionInfo) -> Bool { a.name == b.name && a.about == b.about && a.risk == b.risk && a.area == b.area && a.params == b.params }
    public func hash(into h: inout Hasher) { h.combine(name) }

    /// "factory.start" → "Factory start".
    public var title: String { humanize(name.replacingOccurrences(of: ".", with: " ")) }
    public var areaTitle: String { ActionInfo.areaTitle(area) }
    public var isRisky: Bool { risk == "destructive" || risk == "external" }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        return [name, title, about, areaTitle].contains { $0.lowercased().contains(q) }
    }

    public static func parse(_ o: JSONObject) -> ActionInfo? {
        guard let name = o.string("name"), !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let input = o.obj("input")
        let required = Set(input.strings("required"))
        let props = input.obj("properties")
        var params: [ActionParamSpec] = []
        for (k, v) in props ?? JSONObject() { params.append(.parse(k, v.object, required: required.contains(k))) }
        let ordered = params.enumerated().sorted { a, b in
            let ka = (a.element.required ? 0 : 1, a.element.name == "scope" ? 1 : 0, a.offset)
            let kb = (b.element.required ? 0 : 1, b.element.name == "scope" ? 1 : 0, b.offset)
            return ka < kb
        }.map(\.element)
        return ActionInfo(name: name, about: o.string("about") ?? "", risk: o.string("risk") ?? "read", area: o.string("area") ?? areaFor(name), params: ordered)
    }

    public static func list(_ result: JSONObject) -> [ActionInfo] { result.objects("actions").compactMap(parse) }

    /// The Mac's `areas[]`: the area titles in display order.
    public static func areaOrder(_ result: JSONObject) -> [String] { result.strings("areas") }

    /// Grouped by area: in the Mac's order, then any others alphabetically, with "general" last.
    public static func grouped(_ actions: [ActionInfo], order: [String] = []) -> [(area: String, actions: [ActionInfo])] {
        var keys: [String] = []
        var by: [String: [ActionInfo]] = [:]
        for a in actions {
            if by[a.area] == nil { keys.append(a.area) }
            by[a.area, default: []].append(a)
        }
        let sorted = keys.sorted { a, b in
            let ia = order.firstIndex(of: a) ?? Int.max, ib = order.firstIndex(of: b) ?? Int.max
            if ia != ib { return ia < ib }
            if (a == "general") != (b == "general") { return b == "general" }
            return areaTitle(a).lowercased() < areaTitle(b).lowercased()
        }
        return sorted.map { ($0, by[$0]!.sorted { $0.name < $1.name }) }
    }

    /// For a Mac that doesn't send `area` yet: the area from the name's first part.
    public static func areaFor(_ name: String) -> String {
        let first = name.split(separator: ".").first.map(String.init) ?? name
        switch first {
        case "overview", "projects": return "general"
        case "knowledge", "entry", "facts", "fact": return "knowledge"
        case "meetings", "meeting", "calendar": return "meetings"
        case "followups", "followup": return "followups"
        case "backlog", "workitem": return "backlog"
        case "factories", "factory": return "factories"
        case "sessions", "session": return "sessions"
        case "test": return "test"
        case "prs", "pr": return "prs"
        default: return first
        }
    }

    public static func areaTitle(_ area: String) -> String {
        if area.contains(where: \.isUppercase) { return area }
        switch area.lowercased() {
        case "general": return "General"
        case "knowledge": return "Knowledge"
        case "followups": return "Follow-ups"
        case "backlog": return "Backlog"
        case "prs", "pullrequests", "pull_requests": return "Pull requests"
        case "test", "testing": return "Test"
        default: return humanize(area)
        }
    }
}

/// A form for an action's parameters: every value is kept as the text the user typed (booleans as "true"/"false",
/// lists one item per line or comma) and turned into typed JSON only when it runs.
public enum ActionForm {
    public static func initial(_ params: [ActionParamSpec], defaults: [String: String] = [:]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: params.map { p in (p.name, defaults[p.name] ?? (p.type == .boolean && p.required ? "false" : "")) })
    }

    /// Problems by parameter name; empty when it can run.
    public static func problems(_ params: [ActionParamSpec], _ values: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for p in params {
            let v = (values[p.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty {
                if p.required && p.type != .boolean { out[p.name] = "Needed" }
                continue
            }
            switch p.type {
            case .integer: if Int(v) == nil { out[p.name] = "A whole number" }
            case .number: if Double(v.replacingOccurrences(of: ",", with: ".")) == nil { out[p.name] = "A number" }
            case .string: if !p.choices.isEmpty && !p.choices.contains(v) { out[p.name] = "One of \(p.choices.joined(separator: ", "))" }
            default: break
            }
        }
        return out
    }

    public static func toParams(_ params: [ActionParamSpec], _ values: [String: String]) -> JSONObject {
        var out = JSONObject()
        for p in params {
            let v = (values[p.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { continue }
            switch p.type {
            case .string: out[p.name] = .string(v)
            case .integer: if let n = Int(v) { out[p.name] = .number(Double(n)) }
            case .number: if let n = Double(v.replacingOccurrences(of: ",", with: ".")) { out[p.name] = .number(n) }
            case .boolean: out[p.name] = .bool(v == "true")
            case .strings: out[p.name] = .array(splitList(v).map(JSON.string))
            }
        }
        return out
    }

    public static func splitList(_ v: String) -> [String] {
        v.split(whereSeparator: { $0 == "\n" || $0 == "," }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// How to show an action's `data` (or any JSON from the Mac) on a phone.
public enum DataBlock: Equatable, Sendable {
    case text(label: String?, text: String)
    case fields(label: String?, fields: [Field])
    case rows(label: String?, rows: [DataRow])

    public struct Field: Equatable, Sendable, Hashable {
        public var key: String
        public var value: String
        public init(_ key: String, _ value: String) { self.key = key; self.value = value }
    }
}

public struct DataRow: Equatable, Sendable, Identifiable {
    public enum Link: Equatable, Sendable, Hashable {
        case entry(id: String)
        case session(id: String, title: String)
        case workItem(id: Int)
    }

    public var id = UUID()
    public var title: String
    public var subtitle: String
    public var details: [DataBlock.Field]
    public var link: Link?
    public var raw: JSONObject

    public static func == (a: DataRow, b: DataRow) -> Bool { a.title == b.title && a.subtitle == b.subtitle && a.details == b.details && a.link == b.link && a.raw == b.raw }
}

public enum DataView {
    static let titleKeys = ["title", "name", "text", "question", "id"]
    static let subtitleKeys = ["summary", "about", "state", "status", "speech", "detail", "date"]
    static let longTextKeys: Set<String> = ["body", "text", "output", "notes", "summary", "description"]

    public static func blocks(_ data: JSON?) -> [DataBlock] {
        switch data {
        case nil, .null?: return []
        case .array(let a)?: return arrayBlock(nil, a).map { [$0] } ?? []
        case .object(let o)?: return objectBlocks(o)
        case let v?: return [.text(label: nil, text: v.text ?? "")]
        }
    }

    static func objectBlocks(_ o: JSONObject) -> [DataBlock] {
        var out: [DataBlock] = []
        var fields: [DataBlock.Field] = []
        for (k, v) in o {
            switch v {
            case .array(let a): if let b = arrayBlock(humanize(k), a) { out.append(b) }
            case .object(let inner):
                let s = scalars(inner)
                if !s.isEmpty { out.append(.fields(label: humanize(k), fields: s)) }
            case .null: break
            default:
                guard let t = v.text, !t.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                if longTextKeys.contains(k) && (t.count > 80 || t.contains("\n")) { out.append(.text(label: humanize(k), text: t)) }
                else { fields.append(.init(humanize(k), t)) }
            }
        }
        if !fields.isEmpty { out.insert(.fields(label: nil, fields: fields), at: 0) }
        return out
    }

    static func arrayBlock(_ label: String?, _ a: [JSON]) -> DataBlock? {
        if a.isEmpty { return nil }
        let objects = a.compactMap(\.object)
        if objects.count == a.count { return .rows(label: label, rows: objects.map(row)) }
        let text = a.compactMap { $0.isNull ? nil : $0.text }
        return .text(label: label, text: text.map { "• \($0)" }.joined(separator: "\n"))
    }

    static func scalars(_ o: JSONObject) -> [DataBlock.Field] {
        o.compactMap { kv in
            switch kv.value {
            case .array(let a):
                let items = a.compactMap(\.text)
                return items.isEmpty ? nil : .init(humanize(kv.key), items.joined(separator: ", "))
            case .object, .null: return nil
            default:
                guard let t = kv.value.text, !t.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return .init(humanize(kv.key), t)
            }
        }
    }

    public static func row(_ o: JSONObject) -> DataRow {
        func has(_ k: String) -> Bool { !(o.text(k) ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        let titleKey = titleKeys.first { has($0) }
        var title = titleKey.flatMap { o.text($0) } ?? ""
        if case .number(let n)? = o["id"], titleKey != "id", has("state") || has("type") { title = "#\(Int(n)) \(title)" }
        let subtitleKey = subtitleKeys.first { $0 != titleKey && has($0) }
        let subtitle = subtitleKey.flatMap { o.text($0) } ?? ""
        let shown = Set([titleKey, subtitleKey, "id"].compactMap { $0 })
        let details: [DataBlock.Field] = o.filter { !shown.contains($0.key) }.compactMap { kv -> DataBlock.Field? in
            switch kv.value {
            case .null: return nil
            case .array(let a):
                let items = a.compactMap(\.text)
                return items.isEmpty ? nil : .init(humanize(kv.key), items.joined(separator: ", "))
            case .object(let inner):
                let s = scalars(inner)
                return s.isEmpty ? nil : .init(humanize(kv.key), s.map { "\($0.key): \($0.value)" }.joined(separator: " · "))
            default:
                guard let t = kv.value.text, !t.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                return .init(humanize(kv.key), t)
            }
        }.prefix(8).map { $0 }
        return DataRow(title: title.isEmpty ? "Item" : title, subtitle: subtitle, details: details, link: link(o), raw: o)
    }

    public static func link(_ o: JSONObject) -> DataRow.Link? {
        guard let id = o.text("id") else { return nil }
        func has(_ k: String) -> Bool { !(o.text(k) ?? "").isEmpty }
        if has("section") { return .entry(id: id) }
        if has("space") { return .session(id: id, title: o.string("title") ?? "Session") }
        if has("state") || has("type"), let n = Int(id) { return .workItem(id: n) }
        return nil
    }
}

/// "max_parallel" or "maxParallel" → "Max parallel".
public func humanize(_ key: String) -> String {
    var spaced = key.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    spaced = spaced.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
    spaced = spaced.trimmingCharacters(in: .whitespaces).lowercased()
    guard let first = spaced.first else { return spaced }
    var out = first.uppercased() + spaced.dropFirst()
    for (pattern, word) in [("\\bprs\\b", "PRs"), ("\\bpr\\b", "PR"), ("\\bpbis\\b", "PBIs")] {
        out = out.replacingOccurrences(of: pattern, with: word, options: [.regularExpression, .caseInsensitive])
    }
    return out
}
