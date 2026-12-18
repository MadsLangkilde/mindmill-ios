import Foundation

/// A question that can be answered yes or no gets Yes and No buttons (beside the box for an answer of one's own), even
/// when the Mac sent no options: never only a field.
public enum YesNo {
    private static let openers = [
        "should", "shall", "do", "does", "did", "can", "could", "would", "will", "is", "are", "was", "were", "have", "has",
        "may", "want", "ok", "okay",
    ]

    public static func isYesNo(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return false }
        if t.contains("(yes/no)") || t.contains("yes or no") || t.contains("(y/n)") { return true }
        guard let last = t.split(whereSeparator: { $0 == "\n" }).last.map(String.init) ?? Optional(t), last.hasSuffix("?") else { return false }
        let sentence = last.split(whereSeparator: { ".!:".contains($0) }).last.map(String.init) ?? last
        let first = sentence.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let word = first.trimmingCharacters(in: .punctuationCharacters)
        guard openers.contains(word) else { return false }
        return !sentence.contains(" or ") || sentence.contains(" or not")
    }

    /// The options to show: the Mac's, else Yes and No for a yes-or-no question, else none (a text box only).
    public static func options(_ text: String, given: [String]) -> [String] {
        let g = given.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if !g.isEmpty { return g }
        return isYesNo(text) ? ["Yes", "No"] : []
    }
}

/// A session asks whether to move its work item on the board (`trackerAsk`), answered with `session.tracker`.
public struct TrackerAsk: Equatable, Sendable, Hashable {
    public struct State: Equatable, Sendable, Hashable {
        public var name: String
        public var category: String
    }

    public struct Remember: Equatable, Sendable, Hashable {
        public var title: String
        public var tag: String?
    }

    /// A column of the item's board and the state it keeps this type in (Azure DevOps boards).
    public struct Column: Equatable, Sendable, Hashable {
        public var name: String
        public var state: String

        public init(name: String, state: String) {
            self.name = name
            self.state = state
        }
    }

    /// Where an answer moves the item: a board column (which may keep the state) or a state.
    public enum Target: Equatable, Sendable, Hashable {
        case column(String)
        case state(String)
    }

    public var workItem: Int
    public var title: String
    public var type: String
    public var event: String
    public var current: String
    public var suggested: String?
    public var states: [State]
    public var question: String
    public var remember: [Remember]
    public var reason: String?
    public var tracker: String
    /// The item's board column when asked; the board's columns in order; the column the primary action moves it to.
    public var column: String?
    public var columns: [Column] = []
    public var suggestedColumn: String?

    public init(workItem: Int, title: String = "", type: String = "", event: String = "start", current: String = "",
                suggested: String? = nil, states: [State] = [], question: String, remember: [Remember] = [], reason: String? = nil,
                tracker: String = "") {
        self.workItem = workItem
        self.title = title
        self.type = type
        self.event = event
        self.current = current
        self.suggested = suggested
        self.states = states
        self.question = question
        self.remember = remember
        self.reason = reason
        self.tracker = tracker
    }

    public static func parse(_ o: JSONObject?) -> TrackerAsk? {
        guard let o, let item = o.int("workItem") else { return nil }
        func blank(_ s: String?) -> String? {
            guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return s
        }
        let title = o.string("title") ?? ""
        let question = blank(o.string("question")) ?? "Move #\(item) “\(title)” on the board?"
        return TrackerAsk(workItem: item, title: title, type: o.string("type") ?? "", event: o.string("event") ?? "start",
                          current: o.string("current") ?? "", suggested: blank(o.string("suggested")),
                          states: o.objects("states").compactMap { s in blank(s.string("name")).map { State(name: $0, category: s.string("category") ?? "") } },
                          question: question,
                          remember: o.objects("remember").compactMap { r in blank(r.string("title")).map { Remember(title: $0, tag: blank(r.string("tag"))) } },
                          reason: blank(o.string("reason")), tracker: o.string("tracker") ?? "")
            .with(column: blank(o.string("column")),
                  columns: o.objects("columns").compactMap { c in blank(c.string("name")).map { Column(name: $0, state: c.string("state") ?? "") } },
                  suggestedColumn: blank(o.string("suggestedColumn")))
    }

    func with(column: String?, columns: [Column], suggestedColumn: String?) -> TrackerAsk {
        var t = self
        t.column = column
        t.columns = columns
        t.suggestedColumn = suggestedColumn
        return t
    }

    /// "Move #4211 on the board?"
    public var header: String { "Move #\(workItem) on the board?" }

    /// "Bug · In Progress · column Active · Azure DevOps"
    public var context: String {
        [type, current, column.map { "column \($0)" } ?? "", tracker].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A line for a board card or a Needs you row: "Move #7311 on the board? · Login fails · Bug · In Progress · column
    /// Active".
    public var line: String {
        [header, title, type, current, column.map { "column \($0)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What happened that it asks about.
    public var happened: String {
        switch event {
        case "pr": return "A pull request was made"
        case "merged": return "The pull request was merged"
        default: return "Implementation started"
        }
    }

    /// What the primary button does: the suggested column, else the suggested state.
    public var primary: Target? {
        if let c = suggestedColumn { return .column(c) }
        return suggested.map { .state($0) }
    }

    /// "Move to In PR (stays In Progress)", "Move to Resolved", "Set to Active".
    public func title(_ t: Target) -> String {
        switch t {
        case .column(let c):
            let keeps = columns.first { $0.name == c }.map { $0.state == current && !current.isEmpty } ?? false
            return "Move to \(c)" + (keeps ? " (stays \(current))" : "")
        case .state(let st):
            return "Set to \(st)"
        }
    }

    /// What "Another column or state…" lists under Columns: every column but the one it is in.
    public var otherColumns: [String] { columns.map(\.name).filter { $0 != column } }

    /// What "Another state…" lists: every state but the current one and Removed. Empty: a text field instead.
    public var otherStates: [String] {
        states.filter { $0.name != current && $0.category != "Removed" && $0.name != "Removed" }.map(\.name)
    }

    /// "Just this once" first, then the rules it could remember.
    public var rememberChoices: [String] { ["Just this once"] + remember.map(\.title) }

    /// `session.tracker`'s params: `state` (or leave it), and what to remember (`choice` indexes `rememberChoices`).
    public static func params(session: String, state: String?, choice: Int, ask: TrackerAsk) -> JSONObject {
        params(session: session, target: state.map { .state($0) }, choice: choice, ask: ask)
    }

    /// `session.tracker`'s params: a `column` or `state` (nil leaves it), and what to remember.
    public static func params(session: String, target: Target?, choice: Int, ask: TrackerAsk) -> JSONObject {
        let r = choice > 0 && choice <= ask.remember.count ? ask.remember[choice - 1] : nil
        var column: String?, state: String?
        switch target {
        case .column(let c): column = c
        case .state(let st): state = st
        case nil: break
        }
        return jsonOf(("id", session), ("column", column), ("state", state), ("leave", target == nil ? true : nil),
                      ("remember", r == nil ? "once" : "always"), ("tag", r?.tag))
    }

    /// Closes the ask without moving anything or saving a rule (the X).
    public static func dismiss(session: String) -> JSONObject { jsonOf(("id", session), ("dismiss", true)) }
}

/// What a session that needs the user shows to answer, so a "needs you" never opens onto nothing.
public enum NeedsYouAnswer: Equatable, Sendable {
    /// Something on its screen answers it already (a reply with options, a refusal, a card).
    case shown
    /// Nothing does: show this question, with these options (Yes and No for a yes-or-no question) and a box.
    case question(text: String, options: [String])
    /// It needs nothing now.
    case none

    /// `answerable`: the screen already shows a way to answer (the reply it waits on, a refusal, an ask card…).
    public static func of(_ session: SessionInfo?, answerable: Bool, lastReply: String?) -> NeedsYouAnswer {
        guard let s = session, s.needsYou, !s.working else { return .none }
        if answerable { return .shown }
        let q = s.question
        let text = [q?.text, s.waitsFor.map(waitsText), lastReply.map(NeedsYouText.question)]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let fallback = "It waits for you. Say how it should go on."
        let t = text ?? fallback
        return .question(text: t, options: YesNo.options(t, given: q?.options ?? []))
    }

    private static func waitsText(_ w: String) -> String {
        w.hasPrefix("Asks: ") ? String(w.dropFirst(6)) : w
    }
}

extension Landing {
    /// The landing to show: nil when where the code landed wasn't worked out (`unknown`, "Not known"), so no chip says so.
    public static func known(_ o: JSONObject?) -> Landing? {
        guard let o else { return nil }
        let l = Landing.parse(o)
        let title = l.title.trimmingCharacters(in: .whitespaces)
        if l.state == "unknown" || l.state.isEmpty || title.isEmpty || title.lowercased() == "not known" { return nil }
        return l
    }
}
