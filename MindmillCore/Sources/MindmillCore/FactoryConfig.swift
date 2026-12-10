import Foundation

/// The checkpoints a factory can stop at, as the Mac's `FactoryCheckpoint` names them.
public struct FactoryCheckpointInfo: Equatable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
}

public enum FactoryChoices {
    public static let sprint = [("current", "Current sprint"), ("currentAndNext", "Current and next sprint"), ("any", "Any sprint")]
    public static let questions = [
        ("whenUnsure", "Ask when unsure, and at the checkpoints"),
        ("checkpointsOnly", "Ask only at the checkpoints"),
        ("never", "Never ask: decide and note the assumptions"),
    ]
    public static let newWorkItems = [
        ("never", "Don't create work items"),
        ("propose", "Propose them for my approval"),
        ("create", "Create them, assigned to me, and work on them"),
    ]
    public static let duration = [("untilStopped", "Until I stop it"), ("hours", "For a number of hours"), ("until", "Until a time")]
    public static let match = [("bug", "Bugs"), ("pbi", "PBIs"), ("tag", "Tagged"), ("title", "Title has")]
    public static let parallel = [1, 2, 3, 4, 5, 6, 8, 10]

    /// What an older Mac, without `options.delivery` or merging into main, can do with finished code.
    public static let delivery = [
        FactoryDelivery(id: "pullRequest", title: "Open a pull request; you merge it", summary: "Opens a pull request; you review and merge it.", openPRs: true),
        FactoryDelivery(id: "pullRequestCompleted", title: "Open a pull request and merge it once it's approved",
                        summary: "Opens a pull request and completes it once it's approved.", openPRs: true, completePRs: true),
        FactoryDelivery(id: "branch", title: "Push the branch only; no pull request", summary: "Pushes the branch and reports it ready; no pull request."),
    ]

    public static let checkpoints = [
        FactoryCheckpointInfo(id: "beforeStart", title: "Before starting a task", detail: "It tells you how it understood the item and waits for your go-ahead."),
        FactoryCheckpointInfo(id: "planReady", title: "When the plan is ready, before writing code", detail: "You see the steps it will take and can adjust them."),
        FactoryCheckpointInfo(id: "missingKnowledge", title: "When it needs knowledge that isn't in the facts", detail: "A business rule, a decision, how an outside system behaves: it asks instead of guessing."),
        FactoryCheckpointInfo(id: "designChoice", title: "When there are several good ways to build something", detail: "It lays out the options with its recommendation first."),
        FactoryCheckpointInfo(id: "testsFailing", title: "When tests keep failing", detail: "After a few honest attempts, it tells you what it tried."),
        FactoryCheckpointInfo(id: "beforePR", title: "Before opening a pull request", detail: "You see the title and a summary of the changes first."),
        FactoryCheckpointInfo(id: "beforeComplete", title: "Before completing (merging) a pull request", detail: "It waits for your yes before merging."),
    ]
}

/// An option the Mac offers in the factory editor (`options` of `factory.config.get`).
public struct FactoryOption: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var needsValue: Bool
    /// Rule keys that must be on for this to apply (a checkpoint's delivery settings).
    public var requires: [String]
    /// Rule keys of which none may be on for this to apply.
    public var unless: [String]

    public init(id: String, title: String, detail: String = "", needsValue: Bool = false, requires: [String] = [], unless: [String] = []) {
        self.id = id
        self.title = title
        self.detail = detail
        self.needsValue = needsValue
        self.requires = requires
        self.unless = unless
    }
}

/// One way to deliver finished code (`options.delivery`): picking it sets the three rule keys as it has them.
public struct FactoryDelivery: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var summary: String
    public var openPRs: Bool
    public var completePRs: Bool
    public var mergeToMain: Bool

    public init(id: String, title: String, summary: String = "", openPRs: Bool = false, completePRs: Bool = false, mergeToMain: Bool = false) {
        self.id = id
        self.title = title
        self.summary = summary
        self.openPRs = openPRs
        self.completePRs = completePRs
        self.mergeToMain = mergeToMain
    }

    /// What the Mac makes of the three keys: completing needs pull requests, merging into main needs none.
    var effective: [Bool] { [openPRs, openPRs && completePRs, !openPRs && mergeToMain] }
}

/// The choices of `options`, falling back to what the phone knows when an older Mac leaves some out.
public struct FactoryOptions: Equatable, Sendable {
    public var scopes: [FactoryOption]
    public var strategies: [FactoryOption]
    public var checkpoints: [FactoryOption]
    public var sprint: [FactoryOption]
    public var questions: [FactoryOption]
    public var newWorkItems: [FactoryOption]
    public var duration: [FactoryOption]
    public var strategyMatch: [FactoryOption]
    public var maxParallel: [Int]
    public var delivery: [FactoryDelivery] = FactoryChoices.delivery

    private static func pairs(_ l: [(String, String)]) -> [FactoryOption] { l.map { FactoryOption(id: $0.0, title: $0.1) } }

    private static func list(_ o: JSONObject?, _ key: String, idKey: String = "id") -> [FactoryOption] {
        (o?.objects(key) ?? []).compactMap { it in
            guard let id = it.text(idKey) else { return nil }
            return FactoryOption(id: id, title: it.string("title") ?? id, detail: it.string("detail") ?? "", needsValue: it.bool("needsValue") == true,
                                 requires: it.strings("requires"), unless: it.strings("unless"))
        }
    }

    private static func or<T>(_ l: [T], _ fallback: () -> [T]) -> [T] { l.isEmpty ? fallback() : l }

    public static func parse(_ o: JSONObject?) -> FactoryOptions {
        let parallel = (o?["maxParallel"]?.array ?? []).compactMap { v -> Int? in
            switch v {
            case .number(let n): return Int(n)
            case .string(let s): return Int(s)
            default: return nil
            }
        }
        return FactoryOptions(
            scopes: list(o, "scopes"),
            strategies: list(o, "strategies", idKey: "slug").filter { !$0.id.trimmingCharacters(in: .whitespaces).isEmpty },
            checkpoints: or(list(o, "checkpoints")) { FactoryChoices.checkpoints.map { FactoryOption(id: $0.id, title: $0.title, detail: $0.detail) } },
            sprint: or(list(o, "sprint")) { pairs(FactoryChoices.sprint) },
            questions: or(list(o, "questions")) { pairs(FactoryChoices.questions) },
            newWorkItems: or(list(o, "newWorkItems")) { pairs(FactoryChoices.newWorkItems) },
            duration: or(list(o, "duration")) { pairs(FactoryChoices.duration) },
            strategyMatch: or(list(o, "strategyMatch")) {
                FactoryChoices.match.map { FactoryOption(id: $0.0, title: $0.1, needsValue: $0.0 == "tag" || $0.0 == "title") }
            },
            maxParallel: or(parallel) { FactoryChoices.parallel },
            delivery: or((o?.objects("delivery") ?? []).compactMap { d in
                guard let id = d.text("id") else { return nil }
                return FactoryDelivery(id: id, title: d.string("title") ?? id, summary: d.string("summary") ?? "",
                                       openPRs: d.bool("openPRs") == true, completePRs: d.bool("completePRs") == true,
                                       mergeToMain: d.bool("mergeToMain") == true)
            }) { FactoryChoices.delivery }
        )
    }
}

/// What `factory.config.get` answers: the factory (nil id for a new one), its rules, what stops it, and the choices.
public struct FactoryConfig: Equatable, Sendable {
    public var draft: FactoryDraft
    public var status: String?
    public var running: Bool
    public var problems: [String]
    public var options: FactoryOptions

    public static func parse(_ r: JSONObject) -> FactoryConfig {
        let f = r.obj("factory")
        let id = f.text("id").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        return FactoryConfig(
            draft: FactoryDraft(id: id, name: f.string("name") ?? r.string("name") ?? "", rules: r.obj("rules") ?? JSONObject()),
            status: f.string("status"),
            running: f.bool("running") == true,
            problems: parseProblems(r),
            options: FactoryOptions.parse(r.obj("options"))
        )
    }
}

/// A factory being edited: its id (nil until saved), name and `rules`. Edits change only the keys they are about, so
/// rules the phone doesn't know go back to the Mac as they came.
public struct FactoryDraft: Equatable, Sendable {
    public var id: String?
    public var name: String
    public var rules: JSONObject

    public init(id: String?, name: String, rules: JSONObject) {
        self.id = id
        self.name = name
        self.rules = rules
    }

    public func withName(_ name: String) -> FactoryDraft { var d = self; d.name = name; return d }

    private func rule(_ key: String, _ value: JSON?) -> FactoryDraft { var d = self; d.rules[key] = value; return d }

    public func bool(_ key: String, _ fallback: Bool) -> Bool { rules.bool(key) ?? fallback }

    /// The Mac's defaults for a new factory's switches.
    private static let boolDefaults: [String: Bool] = [
        "assignedToMe": true, "unassigned": false, "pbis": true, "bugs": true,
        "resumeStarted": false, "openPRs": true, "completePRs": false, "mergeToMain": false,
    ]

    public func setBool(_ key: String, _ on: Bool) -> FactoryDraft { rule(key, .bool(on)) }

    public func choice(_ key: String, _ fallback: String) -> String { rules.string(key) ?? fallback }
    public func setChoice(_ key: String, _ value: String) -> FactoryDraft { rule(key, .string(value)) }

    public var scopes: [String] { rules.strings("scopes") }
    public func withScopes(_ s: [String]) -> FactoryDraft {
        var seen = Set<String>()
        return rule("scopes", .array(s.filter { seen.insert($0).inserted }.map(JSON.string)))
    }

    public var assignedToMe: Bool { bool("assignedToMe", true) }
    public var unassigned: Bool { bool("unassigned", false) }
    public var pbis: Bool { bool("pbis", true) }
    public var bugs: Bool { bool("bugs", true) }
    public var resumeStarted: Bool { bool("resumeStarted", false) }
    public var openPRs: Bool { bool("openPRs", true) }
    public var completePRs: Bool { bool("completePRs", false) }
    public var mergeToMain: Bool { bool("mergeToMain", false) }

    /// The way of `options` that delivers as the rules say: the one with the same three keys, else the one that does
    /// the same (completing without pull requests does nothing, nor does merging into main with them).
    public func delivery(_ options: [FactoryDelivery]) -> FactoryDelivery? {
        let now = FactoryDelivery(id: "", title: "", openPRs: openPRs, completePRs: completePRs, mergeToMain: mergeToMain)
        return options.first { $0.openPRs == openPRs && $0.completePRs == completePRs && $0.mergeToMain == mergeToMain }
            ?? options.first { $0.effective == now.effective }
    }

    public func withDelivery(_ d: FactoryDelivery) -> FactoryDraft {
        setBool("openPRs", d.openPRs).setBool("completePRs", d.completePRs).setBool("mergeToMain", d.mergeToMain)
    }
    public var sprint: String { choice("sprint", "current") }
    public var newWorkItems: String { choice("newWorkItems", "propose") }
    public var questions: String { choice("questions", "whenUnsure") }
    public var duration: String { choice("duration", "untilStopped") }
    public var defaultStrategy: String { choice("defaultStrategy", "") }

    public var maxParallel: Int { rules.int("maxParallel") ?? 3 }
    public func withMaxParallel(_ n: Int) -> FactoryDraft { rule("maxParallel", .number(Double(max(n, 1)))) }

    public var hours: Double { rules.double("hours") ?? 4 }
    public func withHours(_ h: Double) -> FactoryDraft { rule("hours", .number(h)) }

    /// When it stops for duration "until": ISO 8601 text (seconds since 2001, Swift's default, is read too).
    public var until: Date? { FactoryDates.read(rules["until"]) }
    public func withUntil(_ t: Date) -> FactoryDraft { rule("until", FactoryDates.write(t, like: rules["until"])) }

    public var checkpoints: Set<String> {
        guard let a = rules["checkpoints"]?.array else { return ["missingKnowledge", "beforePR"] }
        return Set(a.compactMap(\.text))
    }

    public func withCheckpoint(_ id: String, _ on: Bool) -> FactoryDraft {
        var next = checkpoints
        if on { next.insert(id) } else { next.remove(id) }
        return rule("checkpoints", .array(next.sorted().map(JSON.string)))
    }

    /// Whether a checkpoint applies with the delivery settings as they are: all its `requires` keys on and none of its
    /// `unless` keys. A checkpoint from an older Mac that says neither falls back to what the phone knows of it.
    public func checkpointFits(_ id: String, requires: [String] = [], unless: [String] = []) -> Bool {
        func on(_ key: String) -> Bool { bool(key, FactoryDraft.boolDefaults[key] ?? false) }
        if id == "newWorkItems" { return false }
        if !requires.isEmpty || !unless.isEmpty { return requires.allSatisfy(on) && !unless.contains(where: on) }
        if id == "beforePR" { return openPRs }
        if id == "beforeComplete" { return openPRs && completePRs }
        return true
    }

    /// The checkpoints to offer: the Mac's (with what each requires), else the ones the phone knows, that fit the
    /// delivery settings as they are now.
    public func askableCheckpoints(_ fromMac: [FactoryOption]) -> [FactoryOption] {
        let all = fromMac.isEmpty ? FactoryChoices.checkpoints.map { FactoryOption(id: $0.id, title: $0.title, detail: $0.detail) } : fromMac
        return all.filter { checkpointFits($0.id, requires: $0.requires, unless: $0.unless) }
    }

    /// Whether any moment to ask is on: "when unsure", a checkpoint that fits, or one of the user's own.
    public func hasActiveAsk(_ fromMac: [FactoryOption] = []) -> Bool {
        questions == "whenUnsure"
            || askableCheckpoints(fromMac).contains { checkpoints.contains($0.id) }
            || customAsks.contains { $0.on && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    public var askTexts: [String: String] {
        guard let o = rules.obj("askTexts") else { return [:] }
        var out: [String: String] = [:]
        for (k, _) in o { out[k] = o.text(k) ?? "" }
        return out
    }

    public func withAskText(_ id: String, _ text: String) -> FactoryDraft {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var current = rules.obj("askTexts") ?? JSONObject()
        current[id] = t.isEmpty ? nil : .string(t)
        return rule("askTexts", .object(current))
    }

    public struct StrategyRule: Equatable, Sendable, Identifiable {
        public var raw: JSONObject
        public init(_ raw: JSONObject) { self.raw = raw }

        public var id: String { raw.text("id") ?? "" }
        public var match: String { raw.string("match") ?? "bug" }
        public var value: String { raw.string("value") ?? "" }
        public var strategy: String { raw.string("strategy") ?? "" }
        public var needsValue: Bool { match == "tag" || match == "title" }

        public func with(match: String? = nil, value: String? = nil, strategy: String? = nil) -> StrategyRule {
            var o = raw
            if let match { o["match"] = .string(match) }
            if let value { o["value"] = .string(value) }
            if let strategy { o["strategy"] = .string(strategy) }
            return StrategyRule(o)
        }

        public static func new(_ match: String = "bug") -> StrategyRule {
            StrategyRule(jsonOf(("id", FactoryDraft.newId()), ("match", match), ("value", ""), ("strategy", "")))
        }
    }

    public var strategyRules: [StrategyRule] { rules.objects("strategyRules").map(StrategyRule.init) }
    public func withStrategyRules(_ list: [StrategyRule]) -> FactoryDraft { rule("strategyRules", .array(list.map { .object($0.raw) })) }

    public struct CustomAsk: Equatable, Sendable, Identifiable {
        public var raw: JSONObject
        public init(_ raw: JSONObject) { self.raw = raw }

        public var id: String { raw.text("id") ?? "" }
        public var title: String { raw.string("title") ?? "" }
        public var instruction: String { raw.string("instruction") ?? "" }
        public var on: Bool { raw.bool("on") ?? true }

        public func with(title: String? = nil, instruction: String? = nil, on: Bool? = nil) -> CustomAsk {
            var o = raw
            if let title { o["title"] = .string(title) }
            if let instruction { o["instruction"] = .string(instruction) }
            if let on { o["on"] = .bool(on) }
            return CustomAsk(o)
        }

        public static func new(_ title: String) -> CustomAsk {
            CustomAsk(jsonOf(("id", FactoryDraft.newId()), ("title", title), ("instruction", ""), ("on", true)))
        }
    }

    /// Older Macs stored custom asks as plain titles; they come back as objects.
    public var customAsks: [CustomAsk] {
        (rules["customCheckpoints"]?.array ?? []).compactMap { v in
            switch v {
            case .object(let o): return CustomAsk(o)
            case .null: return nil
            case .array: return nil
            default: return v.text.map(CustomAsk.new)
            }
        }
    }

    public func withCustomAsks(_ list: [CustomAsk]) -> FactoryDraft { rule("customCheckpoints", .array(list.map { .object($0.raw) })) }

    /// A copy to save as a new factory.
    public func duplicate(_ newName: String) -> FactoryDraft { FactoryDraft(id: nil, name: newName, rules: rules) }

    /// What `factory.config.save` gets.
    public func forSave() -> JSONObject {
        jsonOf(("id", id), ("name", name.trimmingCharacters(in: .whitespacesAndNewlines)), ("rules", rules))
    }

    /// Problems the phone can see before asking the Mac (the Mac checks the same and more on save).
    public func localProblems(_ checkpointOptions: [FactoryOption] = []) -> [String] {
        var out: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Give the factory a name.") }
        if scopes.isEmpty { out.append("Choose at least one project.") }
        if questions != "never" && !hasActiveAsk(checkpointOptions) { out.append("Tick at least one moment to ask, or turn asking off.") }
        if !pbis && !bugs { out.append("Pick PBIs, bugs or both.") }
        if !assignedToMe && !unassigned { out.append("Pick items assigned to you, unassigned ones or both.") }
        if duration == "hours" && hours <= 0 { out.append("The number of hours must be more than 0.") }
        for (i, r) in strategyRules.enumerated() where r.needsValue && r.value.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append("Rule \(i + 1) needs a value.")
        }
        for (i, a) in customAsks.enumerated() where a.title.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append("Your ask \(i + 1) needs a title.")
        }
        return out
    }

    public static func newId() -> String { UUID().uuidString.uppercased() }
}

/// What the Mac said about a factory: blocking problems and warnings, from `problems[]` (strings or `{message}`).
public func parseProblems(_ result: JSONObject?, key: String = "problems") -> [String] {
    (result?[key]?.array ?? []).compactMap { v in
        switch v {
        case .string(let s): return s.trimmingCharacters(in: .whitespaces).isEmpty ? nil : s
        case .number, .bool: return v.text
        case .object(let o): return o.string("message") ?? o.string("text") ?? o.string("title")
        default: return nil
        }
    }
}

public enum FactoryDates {
    /// Seconds between 1970 and 2001-01-01, Swift's reference date.
    public static let referenceOffset: Double = 978_307_200

    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return f
    }

    public static func read(_ v: JSON?) -> Date? {
        switch v {
        case .string(let s)?:
            return formatter(fractional: false).date(from: s) ?? formatter(fractional: true).date(from: s)
        case .number(let n)?:
            return n < 1.5e9 ? Date(timeIntervalSince1970: n + referenceOffset) : Date(timeIntervalSince1970: n)
        default:
            return nil
        }
    }

    /// Writes `t` as ISO 8601, or as seconds the way an older Mac sent the old value.
    public static func write(_ t: Date, like: JSON?) -> JSON {
        let seconds = floor(t.timeIntervalSince1970)
        guard case .number(let n)? = like else { return .string(formatter(fractional: false).string(from: Date(timeIntervalSince1970: seconds))) }
        return .number(n >= 1.5e9 ? seconds : seconds - referenceOffset)
    }
}
