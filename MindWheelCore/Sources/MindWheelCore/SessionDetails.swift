import Foundation

/// One option of a reply's ```choices block or a session's `asks`: its text, and whether it is the recommended one.
public struct ChoiceOption: Equatable, Sendable, Hashable {
    public var label: String
    public var recommended: Bool

    public init(label: String, recommended: Bool = false) {
        self.label = label
        self.recommended = recommended
    }

    /// "- [ ] a (Recommended)" is "a", recommended.
    public static func parse(_ line: String) -> ChoiceOption {
        let clean = cleanOption(line)
        let recommended = clean.range(of: "(recommended)", options: .caseInsensitive) != nil
        let label = clean.replacingOccurrences(of: "\\(recommended\\)", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return ChoiceOption(label: label, recommended: recommended)
    }

    /// "- [ ] a", "* a", "• a", "1. a" and "2) a" are all "a".
    public static func cleanOption(_ line: String) -> String {
        var t = line.trimmingCharacters(in: .whitespaces)
        for prefix in ["- [ ] ", "- ", "* ", "• "] where t.hasPrefix(prefix) {
            t = String(t.dropFirst(prefix.count))
            break
        }
        let digits = t.prefix { $0.isNumber }
        if !digits.isEmpty, t.count > digits.count {
            let next = t[t.index(t.startIndex, offsetBy: digits.count)]
            if next == "." || next == ")" { t = String(t.dropFirst(digits.count + 1)).trimmingCharacters(in: .whitespaces) }
        }
        return t
    }
}

/// `asks` on a session: a question it put to the overview session, which the user may answer too (`session.send`).
/// `background` on a session: its Claude Code id and name, `attach`, the command that opens it in Terminal, and while it
/// is blocked, `prompt`, what it waits for in Claude Code.
public struct SessionBackground: Equatable, Sendable, Hashable {
    public var id: String
    public var name: String
    public var attach: String
    public var prompt: BackgroundPrompt?

    public init(id: String, name: String, attach: String, prompt: BackgroundPrompt? = nil) {
        self.id = id
        self.name = name
        self.attach = attach
        self.prompt = prompt
    }

    public static func parse(_ o: JSONObject?) -> SessionBackground? {
        guard let o else { return nil }
        return SessionBackground(id: o.text("id") ?? "", name: o.string("name") ?? "", attach: o.string("attach") ?? "",
                                 prompt: BackgroundPrompt.parse(o.obj("prompt")))
    }
}

/// `background.prompt`: a permission (`permission`, with the command or file in `detail`), a new MCP server or a
/// question; answered by the option's index (`session.backgroundAnswer`).
public struct BackgroundPrompt: Equatable, Sendable, Hashable {
    public var title: String
    public var detail: String
    public var options: [String]
    public var permission: Bool

    public init(title: String, detail: String = "", options: [String], permission: Bool = false) {
        self.title = title
        self.detail = detail
        self.options = options
        self.permission = permission
    }

    public static func parse(_ o: JSONObject?) -> BackgroundPrompt? {
        guard let o else { return nil }
        let title = (o.string("title") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let options = o.strings("options")
        if title.isEmpty && options.isEmpty { return nil }
        return BackgroundPrompt(title: title, detail: (o.string("detail") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                options: options, permission: o.bool("permission") == true)
    }
}

/// `trustAsk` on a session: the folders to trust in Claude Code, and why.
public struct TrustAsk: Equatable, Sendable, Hashable {
    public var folders: [String]
    public var why: String

    public init(folders: [String], why: String = "") {
        self.folders = folders
        self.why = why
    }

    public var title: String { folders.count == 1 ? "Trust this folder in Claude Code?" : "Trust these folders in Claude Code?" }

    public var caption: String {
        (why.isEmpty ? "" : why + ". ") + "Claude Code can then run sessions there that read and change its files, as the trust prompt in a terminal allows."
    }

    public static func parse(_ o: JSONObject?) -> TrustAsk? {
        guard let o else { return nil }
        let folders = o.strings("folders").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !folders.isEmpty else { return nil }
        return TrustAsk(folders: folders, why: o.string("why")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    /// /Users/me/projects/app as ~/projects/app.
    public static func tilde(_ path: String) -> String {
        let parts = path.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[0].isEmpty, parts[1] == "Users", !parts[2].isEmpty else { return path }
        guard let slash = parts[2].firstIndex(of: "/") else { return "~" }
        return "~" + parts[2][slash...]
    }
}

public struct SessionAsk: Equatable, Sendable, Hashable {
    public var question: String
    public var options: [ChoiceOption]

    public init(question: String, options: [ChoiceOption]) {
        self.question = question
        self.options = options
    }

    public static func parse(_ o: JSONObject?) -> SessionAsk? {
        guard let q = o.string("question")?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return nil }
        return SessionAsk(question: q, options: o.strings("options").map(ChoiceOption.parse).filter { !$0.label.isEmpty })
    }
}

/// Where a Build session's or a factory card's code is: in main, in a pull request, only on a branch, or nowhere yet.
public struct Landing: Equatable, Sendable, Hashable {
    public var state: String
    public var title: String
    public var detail: String
    public var main: String
    public var branch: String?
    public var prNumber: Int?
    public var prUrl: String?
    public var prState: String?
    public var after: Int?
    public var unpushed: Int
    public var uncommitted: Bool

    public init(state: String, title: String, detail: String = "", main: String = "main", branch: String? = nil, prNumber: Int? = nil,
                prUrl: String? = nil, prState: String? = nil, after: Int? = nil, unpushed: Int = 0, uncommitted: Bool = false) {
        self.state = state
        self.title = title
        self.detail = detail
        self.main = main
        self.branch = branch
        self.prNumber = prNumber
        self.prUrl = prUrl
        self.prState = prState
        self.after = after
        self.unpushed = unpushed
        self.uncommitted = uncommitted
    }

    public var inMain: Bool { state == "main" }
    /// On a branch of its own that main doesn't have: testing it means testing its own version.
    public var testOwnVersion: Bool { ["pullRequest", "pushed", "local", "mergedElsewhere"].contains(state) }

    public static func parse(_ l: JSONObject) -> Landing {
        let pr = l.obj("pr")
        return Landing(state: l.string("state") ?? "unknown", title: l.string("title") ?? "", detail: l.string("detail") ?? "",
                       main: l.string("main") ?? "main", branch: l.string("branch"), prNumber: pr.int("number"),
                       prUrl: pr.string("url").flatMap { $0.isEmpty ? nil : $0 }, prState: pr.string("state"),
                       after: l.obj("after").int("number"), unpushed: l.int("unpushed") ?? 0, uncommitted: l.bool("uncommitted") == true)
    }
}

/// What became of a Build session's pull request once it merged or closed. While `asks`, the session offers Keep,
/// Archive and, for the user's own pull request merged into main (`cleanUp`), Archive and Clean Up
/// (`session.prAnswer`).
public struct PROutcome: Equatable, Sendable, Hashable {
    public static let archive = "archive"
    public static let cleanUpAnswer = "cleanUp"
    public static let keep = "keep"

    public var number: Int
    public var state: String
    public var text: String
    public var asks: Bool
    public var cleanUp: Bool
    public var question: String
    public var detail: String
    public var url: String?
    public var answer: String?

    public var merged: Bool { state == "merged" }

    public static func parse(_ o: JSONObject?) -> PROutcome? {
        guard let n = o.int("number") else { return nil }
        let cleanUp = o.bool("cleanUp") == true
        return PROutcome(number: n, state: o.string("state") ?? "merged", text: o.string("text") ?? "", asks: o.bool("asks") == true,
                         cleanUp: cleanUp,
                         question: o.string("question") ?? (cleanUp ? "Archive this session and clean up?" : "Archive this session?"),
                         detail: o.string("detail") ?? "", url: o.string("url").flatMap { $0.isEmpty ? nil : $0 }, answer: o.string("answer"))
    }
}

/// What `session.restore` answered: the session is back (as `sessions.list` lists it), or the Mac deleted it.
public enum RestoreOutcome: Equatable, Sendable {
    case restored(SessionInfo?)
    case gone(String)

    public static func parse(_ o: JSONObject) -> RestoreOutcome {
        if o.bool("gone") == true {
            let m = o.string("message").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            return .gone(m ?? "It couldn't be brought back: the Mac no longer has it.")
        }
        return .restored(o.obj("session").map(SessionInfo.parse))
    }
}

/// A moment as the Mac words it in limits: "14:32" today, "Tue 14:32" within the week around now, else "3 Dec 14:32".
public enum TimeText {
    public static func at(_ seconds: Double, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let t = Date(timeIntervalSince1970: seconds)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = timeZone
        if cal.isDate(t, inSameDayAs: now) { f.dateFormat = "HH:mm" }
        else if abs(t.timeIntervalSince(now)) < 6 * 86400 { f.dateFormat = "EEE HH:mm" }
        else { f.dateFormat = "d MMM HH:mm" }
        return f.string(from: t)
    }
}

/// How much of the plan's usage limits is used (`usage.get`, `usage.changed`), as Claude Code reported it with its
/// last turn, and whether a limit is reached: while `limited`, nothing can be sent to a session.
public struct Usage: Equatable, Sendable {
    public struct Limit: Equatable, Sendable {
        public var title: String?
        public var text: String
        public var resetsAt: Double?
        public var resumeAt: Double?
        /// When messages can be sent again.
        public var until: Double? { resetsAt ?? resumeAt }
    }

    /// One limit window (5-hour, weekly…): how full in percent, and when it resets.
    public struct Window: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var percent: Int?
        public var resetsAt: Double?
        public var status: String
        public var nearlyFull: Bool { status == "rejected" || (percent ?? 0) >= 90 }
    }

    public var brain: String
    public var limited: Bool
    public var limit: Limit?
    /// When it was reported, in seconds since 1970.
    public var checked: Double?
    public var windows: [Window]

    public init(brain: String = "Claude", limited: Bool = false, limit: Limit? = nil, checked: Double? = nil, windows: [Window] = []) {
        self.brain = brain
        self.limited = limited
        self.limit = limit
        self.checked = checked
        self.windows = windows
    }

    /// The limit banner's heading and the sentences after it. The Mac's text usually opens with the heading
    /// ("Claude's 5-hour limit is reached. Stopped sessions carry on…"), so it is split there instead of said twice.
    public func banner() -> (heading: String, text: String)? {
        guard let l = limit else { return nil }
        let text = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var first = text.components(separatedBy: ". ").first ?? text
        if first.hasSuffix(".") { first.removeLast() }
        if first.lowercased().hasSuffix("is reached") {
            var rest = String(text.dropFirst(first.count))
            if rest.hasPrefix(".") { rest.removeFirst() }
            return (first, rest.trimmingCharacters(in: .whitespaces))
        }
        let heading = l.title.map { "\(brain)'s \($0.prefix(1).lowercased() + $0.dropFirst()) limit is reached" } ?? "\(brain)'s limit is reached"
        return (heading, text)
    }

    /// The line above every message box while a limit holds; nil while sending works.
    public func lockLine(now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        guard limited else { return nil }
        guard let at = limit?.until else { return "You can send again when the limit resets." }
        return "You can send again when the limit resets at \(TimeText.at(at, now: now, timeZone: timeZone))."
    }

    public static func parse(_ o: JSONObject) -> Usage {
        let brain = o.string("brain").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? "Claude"
        let limit = o.obj("limit").map { l in
            Limit(title: l.string("title").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }, text: l.string("text") ?? "",
                  resetsAt: l.double("resetsAt"), resumeAt: l.double("resumeAt"))
        }
        let windows: [Window] = o.objects("windows").compactMap { w in
            guard let id = w.string("id") else { return nil }
            return Window(id: id, title: w.string("title") ?? id, percent: w.double("percent").map { Int($0.rounded()) },
                          resetsAt: w.double("resetsAt"), status: w.string("status") ?? "allowed")
        }
        return Usage(brain: brain, limited: o.bool("limited") == true, limit: limit, checked: o.double("checked"), windows: windows)
    }
}

/// The MindWheel instance open on the Mac (`hello.instance`).
public struct InstanceRef: Equatable, Sendable, Hashable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static func parse(_ o: JSONObject?) -> InstanceRef? {
        guard let id = o.text("id"), !id.isEmpty else { return nil }
        return InstanceRef(id: id, name: o.string("name") ?? id)
    }
}

/// Someone in `hello.owner` / `join`'s `owner` and `you`.
public struct PersonRef: Equatable, Sendable, Hashable {
    public var name: String
    public var email: String
    public var words: String

    public init(name: String, email: String = "", words: String = "") {
        self.name = name
        self.email = email
        self.words = words
    }

    public static func parse(_ o: JSONObject?) -> PersonRef? {
        guard let o else { return nil }
        let name = o.string("name") ?? ""
        let email = o.string("email") ?? ""
        if name.isEmpty && email.isEmpty { return nil }
        let words = o.string("words") ?? o.strings("words").joined(separator: " ")
        return PersonRef(name: name, email: email, words: words)
    }
}

/// The Mac's `features[]`: what it can do that older ones couldn't.
public enum MacFeature {
    public static let liveVoiceTranscript = "liveVoiceTranscript"
    public static let queue = "queue"
    public static let senders = "senders"
    public static let testStop = "testStop"
    public static let restart = "restart"
    public static let dismissQuestion = "dismissQuestion"
    public static let archiveAsk = "archiveAsk"
    public static let quickWork = "quickWork"
    public static let factoryReview = "factoryReview"
    public static let asking = "asking"
}

/// What a Mac from before `session.dismissQuestion` is told instead; it settles the question all the same.
public let dismissWords = "(Dismissed: that question needs no answer any more. Don't ask it again; carry on.)"
