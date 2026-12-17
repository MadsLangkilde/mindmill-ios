import Foundation

/// A session's transcript as the chat draws it: messages, and the steps Claude took between them folded into one row.
public enum ChatRow: Equatable, Sendable, Identifiable {
    case message(index: Int, item: ChatItem)
    /// Consecutive tool calls (and the app's notes among them) with no user or assistant message in between.
    case steps(first: Int, items: [ChatItem])

    /// When the row's first message was sent, if the Mac kept it.
    public var date: Date? {
        switch self {
        case .message(_, let item): return item.date
        case .steps(_, let items): return items.first?.date
        }
    }

    public var id: String {
        switch self {
        case .message(let i, _): return "m\(i)"
        case .steps(let f, _): return "s\(f)"
        }
    }
}

public enum ChatRows {
    /// Steps and the app's notes fold; the phone's own notes stay in view.
    static func quiet(_ i: ChatItem) -> Bool { !i.local && (i.role == "tool" || i.role == "status") }

    /// A reply the error or limit right after it repeats word for word: only that one shows, unless it has previews.
    static func repeated(_ items: [ChatItem], _ i: Int) -> Bool {
        guard i + 1 < items.count else { return false }
        let a = items[i], next = items[i + 1]
        return a.role == "assistant" && a.previews == nil && (next.role == "error" || next.role == "limit")
            && next.text.trimmingCharacters(in: .whitespacesAndNewlines) == a.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Folds each run of tool and status items into one `.steps`; a user, assistant, error or limit message ends it. A
    /// run of app notes alone (no tool call) stays as messages.
    public static func group(_ items: [ChatItem]) -> [ChatRow] {
        var rows: [ChatRow] = []
        var i = 0
        while i < items.count {
            if repeated(items, i) { i += 1; continue }
            if !quiet(items[i]) {
                rows.append(.message(index: i, item: items[i]))
                i += 1
                continue
            }
            var end = i
            while end < items.count && quiet(items[end]) { end += 1 }
            let run = Array(items[i..<end])
            if run.contains(where: { $0.role == "tool" }) { rows.append(.steps(first: i, items: run)) }
            else { for (k, item) in run.enumerated() { rows.append(.message(index: i + k, item: item)) } }
            i = end
        }
        return rows
    }

    /// The day separators of a chat: the id of each row that starts a new day, with its label.
    public static func days(_ rows: [ChatRow], now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> [String: String] {
        let s = MessageTimes.separators(rows.map(\.date), now: now, calendar: calendar, locale: locale)
        var out: [String: String] = [:]
        for (i, label) in s { out[rows[i].id] = label }
        return out
    }

    /// The latest step of a run, in words.
    public static func latest(_ items: [ChatItem]) -> String { items.last.map { ToolSteps.step($0).title } ?? "" }
}

/// A tool line in words, as the Mac's `ToolDescription`: `<tool>\t<summary>[\t<command>]`. A shell command keeps its
/// text as `code` for whoever opens the steps.
public enum ToolSteps {
    public struct Step: Equatable, Sendable {
        public var title: String
        public var code: String?
        public init(title: String, code: String? = nil) {
            self.title = title
            self.code = code
        }
    }

    public static func step(_ item: ChatItem) -> Step {
        item.role == "tool" ? step(item.text) : Step(title: item.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func step(_ text: String) -> Step {
        let parts = text.components(separatedBy: "\t")
        let name = parts.first ?? ""
        let summary = parts.count > 1 ? parts[1] : ""
        let code = parts.count > 2 ? parts.dropFirst(2).joined(separator: "\t") : nil
        if name == "Bash" {
            let command = code ?? summary
            let described = code != nil && summary != oneLine(command)
            return Step(title: described && !summary.trimmingCharacters(in: .whitespaces).isEmpty ? summary : bash(command), code: command)
        }
        return Step(title: describe(name, summary))
    }

    private static func oneLine(_ raw: String) -> String {
        let one = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
        return one.count > 160 ? String(one.prefix(157)) + "…" : one
    }

    public static func describe(_ name: String, _ s: String) -> String {
        switch name {
        case "Read": return s.isEmpty ? "Read a file" : "Read \(s)"
        case "Write": return s.isEmpty ? "Wrote a file" : "Wrote \(s)"
        case "Edit", "MultiEdit", "NotebookEdit": return s.isEmpty ? "Edited a file" : "Edited \(s)"
        case "Grep": return s.isEmpty ? "Searched the code" : "Searched the code for “\(s)”"
        case "Glob": return s.isEmpty ? "Looked for files" : "Looked for files: \(s)"
        case "WebFetch": return "Read " + (URL(string: s)?.host ?? "a web page")
        case "WebSearch": return s.isEmpty ? "Searched the web" : "Searched the web for “\(s)”"
        case "Agent", "Task": return s.isEmpty ? "Asked a helper" : "Helper: \(s)"
        case "Skill": return s.isEmpty ? "Used a skill" : "Used the \(s.split(separator: " ").first.map(String.init) ?? s) skill"
        case "TodoWrite": return "Updated its to-do list"
        case "ToolSearch": return "Loaded tools"
        default:
            if name.hasPrefix("mcp__") {
                let bits = name.split(separator: "_").map(String.init).filter { !$0.isEmpty }
                let server = bits.count > 1 ? bits[1] : "a connector"
                let tool = bits.dropFirst(2).joined(separator: " ")
                return "\(server): \(tool)" + (s.isEmpty ? "" : " “\(s)”")
            }
            return s.isEmpty ? name : "\(name): \(s)"
        }
    }

    private static func quoted(_ command: String) -> String? {
        guard let a = command.firstIndex(where: { $0 == "\"" || $0 == "'" }) else { return nil }
        let q = command[a]
        let rest = command[command.index(after: a)...]
        guard let b = rest.firstIndex(of: q) else { return String(rest.prefix(80)) }
        return String(rest[..<b])
    }

    private static func short(_ s: String) -> String { s.count > 70 ? String(s.prefix(70)) + "…" : s }

    /// The first command of a shell line, in words.
    public static func bash(_ command: String) -> String {
        let segments = command.components(separatedBy: "&&").flatMap { $0.components(separatedBy: ";") }.map { $0.trimmingCharacters(in: .whitespaces) }
        let c = segments.first { !$0.isEmpty && !$0.hasPrefix("cd ") } ?? command
        let words = c.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        let tool = words.first.map { String($0.split(separator: "/").last ?? "") } ?? ""
        let sub = words.count > 1 ? words[1] : ""
        let third = words.count > 2 ? words[2] : ""
        let q = quoted(c)
        switch tool {
        case "kb":
            if sub == "crew" && third == "send" { return "Messaged a session" + (q.map { ": “\(short($0))”" } ?? "") }
            if sub == "crew" && third == "status" { return "Checked the sessions" }
            if sub == "crew" && third == "start" { return "Started a session" }
            if sub == "crew" && third == "stop" { return "Stopped a session" }
            if sub == "show" { return "Read \(third.isEmpty ? "an entry" : third) in the knowledge base" }
            if sub == "search" { return "Searched the knowledge base" + (q.map { " for “\($0)”" } ?? "") }
            if sub == "list" { return "Listed the knowledge base" }
            if sub == "new" { return "Wrote a new \(third.isEmpty ? "entry" : third)" }
            if sub == "inbox" { return third == "add" ? "Proposed it in the inbox" : "Worked on the inbox" }
            if sub == "tracker" { return "Looked in Azure DevOps" + (q.map { " for “\($0)”" } ?? "") }
            if sub == "backlog" && third == "create" { return "Created the work item" }
            if sub == "followup" { return "Closed a follow-up" }
            return "Used the knowledge base (\(sub))"
        case "git":
            switch sub {
            case "status": return "Checked what changed"
            case "diff": return "Looked at the changes"
            case "log", "show": return "Read the history"
            case "worktree": return "Set up a worktree"
            case "commit": return "Committed"
            case "push": return "Pushed"
            case "fetch", "pull": return "Fetched from the server"
            case "checkout", "switch": return "Switched branch"
            case "branch": return "Looked at branches"
            default: return "Git: \(sub)"
            }
        case "gradlew":
            let tasks = words.dropFirst().filter { !$0.hasPrefix("-") }
            if tasks.contains(where: { $0.contains("test") || $0.contains("Test") }) { return "Ran the tests" }
            if tasks.contains(where: { $0.lowercased().contains("assemble") || $0 == "build" }) { return "Built the app" }
            return "Ran Gradle" + (tasks.isEmpty ? "" : ": " + tasks.prefix(3).joined(separator: ", "))
        case "swift": return sub == "test" ? "Ran the tests" : "Built with Swift"
        case "grep", "rg": return "Searched the code" + (q.map { " for “\($0)”" } ?? "")
        case "cat", "head", "tail", "sed", "less": return "Read " + (words.last.map { String($0.split(separator: "/").last ?? "") } ?? "a file")
        case "ls", "find", "tree": return "Listed files"
        case "gh", "az": return "Called " + (tool == "gh" ? "GitHub" : "Azure DevOps")
        case "curl": return "Called a web service"
        case "adb": return "Talked to the phone"
        case "python3", "python": return "Ran a script"
        case "mkdir", "cp", "mv", "rm": return "Moved files around"
        default: return tool.isEmpty ? "Ran a command" : "Ran \(tool)"
        }
    }
}
