import Foundation

/// A ```choices block (```choices multi: several answers), or a ```strategy block of strategy slugs.
public struct ReplyChoices: Equatable, Sendable, Hashable {
    public var multi: Bool
    public var options: [ChoiceOption]
    public var strategies: Bool

    public init(multi: Bool = false, options: [ChoiceOption], strategies: Bool = false) {
        self.multi = multi
        self.options = options
        self.strategies = strategies
    }

    /// The buttons to offer: a strategy choice always has "No strategy".
    public var buttons: [ChoiceOption] {
        if strategies && !options.contains(where: { $0.label.caseInsensitiveCompare("No strategy") == .orderedSame }) {
            return options + [ChoiceOption(label: "No strategy")]
        }
        return options
    }
}

/// A Claude reply cut into what the phone draws differently: Markdown text, and the options to answer with.
public enum ReplyPart: Equatable, Sendable {
    case text(String)
    case choices(ReplyChoices)
    /// A ```capture block: pages Claude can't open, one URL per line, for the user to open on the phone and share
    /// (`session.capture`).
    case capture([String])
    /// A ```meters block: amounts against a whole, drawn as bars (`Label | 42% | detail`, or `3/10`).
    case meters([Meter])
}

/// One bar of a ```meters block: `fraction` from 0 to 1, `amount` as written. The Mac's `Meter` in KBCore.
public struct Meter: Equatable, Sendable {
    public var label: String
    public var fraction: Double
    public var amount: String
    public var detail: String?

    public init(label: String, fraction: Double, amount: String, detail: String? = nil) {
        self.label = label
        self.fraction = fraction
        self.amount = amount
        self.detail = detail
    }

    /// `label | amount | detail`; the amount a percentage or `part/whole` (numbers may end in k, m or b).
    public static func parse(_ line: String) -> Meter? {
        let cells = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count >= 2, !cells[0].isEmpty, let f = fraction(of: cells[1]) else { return nil }
        let detail = cells.dropFirst(2).joined(separator: " | ").trimmingCharacters(in: .whitespaces)
        return Meter(label: cells[0], fraction: f, amount: cells[1], detail: detail.isEmpty ? nil : detail)
    }

    public static func fraction(of amount: String) -> Double? {
        let t = amount.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%"), let v = Double(t.dropLast().trimmingCharacters(in: .whitespaces)) { return min(max(v / 100, 0), 1) }
        let parts = t.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let a = number(parts[0]), let b = number(parts[1]), b > 0 else { return nil }
        return min(max(a / b, 0), 1)
    }

    static func number(_ s: String) -> Double? {
        var t = s.lowercased().replacingOccurrences(of: ",", with: "")
        var scale = 1.0
        if let last = t.last, let m = ["k": 1e3, "m": 1e6, "b": 1e9][String(last)] {
            scale = m
            t.removeLast()
        }
        return Double(t).map { $0 * scale }
    }
}

/// A message that starts with a slash command (`/usage`, `/mindwheel:calendar now`): the command and the rest. A path
/// such as `/Users/me` is not one.
public enum SlashCommand {
    public static func leading(_ text: String) -> (command: String, rest: String)? {
        guard text.hasPrefix("/") else { return nil }
        let token = text.prefix { !$0.isWhitespace }
        let name = token.dropFirst()
        guard let first = name.first, first.isLetter || first.isNumber,
              name.allSatisfy({ $0.isLetter || $0.isNumber || "-_:.".contains($0) }),
              !name.hasSuffix(":"), !name.hasSuffix(".") else { return nil }
        return (String(token), String(text.dropFirst(token.count)))
    }
}

/// Claude asks the user with a fenced ```choices block, one option per line, the recommended one first and marked
/// "(Recommended)"; the Mac shows them as buttons. This is the phone's reading of the same text, as `session.get`
/// sends it. A ```previews block (`title | path` per line) is for the Mac: the phone shows the previews from the
/// item's `previews`, so the block itself is left out.
public enum ReplyParts {
    static func isFence(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("```") }

    public static func parse(_ markdown: String) -> [ReplyPart] {
        var parts: [ReplyPart] = []
        var text: [String] = []
        func flush() {
            let t = text.joined(separator: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(.text(t)) }
            text = []
        }
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if !isFence(line) { text.append(line); i += 1; continue }
            var head = line.trimmingCharacters(in: .whitespaces)
            head.removeFirst(3)
            let words = head.trimmingCharacters(in: .whitespaces).lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var end = i + 1
            while end < lines.count && !isFence(lines[end]) { end += 1 }
            let body = i + 1 < min(end, lines.count) ? Array(lines[(i + 1)..<min(end, lines.count)]) : []
            let kind = words.first
            if kind == "choices" || kind == "strategy" || kind == "strategies" {
                let options = body.map(ChoiceOption.parse).filter { !$0.label.isEmpty }
                if !options.isEmpty {
                    flush()
                    parts.append(.choices(ReplyChoices(multi: kind == "choices" && words.contains("multi"), options: options, strategies: kind != "choices")))
                }
            } else if kind == "meters" || kind == "meter" {
                let meters = body.compactMap(Meter.parse)
                if !meters.isEmpty {
                    flush()
                    parts.append(.meters(meters))
                }
            } else if kind == "capture" {
                let urls = body.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.lowercased().hasPrefix("http") }
                if !urls.isEmpty {
                    flush()
                    parts.append(.capture(urls))
                }
            } else if kind != "previews" && kind != "preview" {
                text.append(contentsOf: lines[i..<min(end + 1, lines.count)])
            }
            i = end + 1
        }
        flush()
        return parts
    }

    /// The options of a reply that ends by asking: its last choices block, with only plain paragraphs after it (as the
    /// Mac's `trailingChoices`). Nil when the reply doesn't end with one.
    public static func trailing(_ markdown: String) -> ReplyChoices? {
        let parts = parse(markdown)
        guard let at = parts.lastIndex(where: { if case .choices = $0 { return true }; return false }),
              case .choices(let c) = parts[at] else { return nil }
        let after = parts[(at + 1)...].flatMap { p -> [String] in
            if case .text(let t) = p { return t.components(separatedBy: "\n") }
            return []
        }
        return after.allSatisfy(isPlainLine) ? c : nil
    }

    static func isPlainLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return true }
        if t.hasPrefix("#") || t.hasPrefix("```") || t.hasPrefix("|") || t.hasPrefix(">") || ["---", "***", "___"].contains(t) { return false }
        return t.range(of: "^([-*+]|\\d{1,3}[.)])\\s", options: .regularExpression) == nil
    }

    /// What a tap sends: the option itself (several joined with ", "); a strategy as the Mac words it.
    public static func answer(_ choices: ReplyChoices, picked: [ChoiceOption]) -> String {
        if choices.strategies {
            guard let o = picked.first else { return "No strategy." }
            if o.label.caseInsensitiveCompare("No strategy") == .orderedSame { return "No strategy." }
            return "Use the “\(o.label)” strategy (\(o.label))."
        }
        return picked.map(\.label).joined(separator: ", ")
    }

    private static func lastMessage(_ items: [ChatItem]) -> Int? { items.lastIndex { $0.role != "tool" && $0.role != "status" } }

    /// The last reply, when it is the last thing in the session (steps and app notes aside) and the session isn't
    /// working: the reply the session waits on the user for, with or without options.
    /// A reply as one quiet block: its text, then its options as "• label" lines.
    public static func condensed(_ markdown: String) -> String {
        parse(markdown).map { part -> String in
            switch part {
            case .text(let t): return t.trimmingCharacters(in: .whitespacesAndNewlines)
            case .choices(let c): return c.options.map { "• " + $0.label }.joined(separator: "\n")
            case .capture(let urls): return urls.joined(separator: "\n")
            case .meters(let meters): return meters.map { "\($0.label): \($0.amount)" }.joined(separator: "\n")
            }
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func waitingIndex(_ items: [ChatItem], busy: Bool) -> Int? {
        if busy { return nil }
        guard let at = lastMessage(items) else { return nil }
        return items[at].role == "assistant" && !items[at].pending ? at : nil
    }

    /// Which message's options can be answered now: the last reply, when it is the last thing in the session, ends with
    /// options, and the session isn't working. Older replies' options are history, and so are the last reply's when
    /// the Mac says the user has left that question behind.
    public static func activeIndex(_ items: [ChatItem], busy: Bool, leftBehind: Bool = false) -> Int? {
        if busy || leftBehind { return nil }
        guard let at = lastMessage(items), items[at].role == "assistant", !items[at].pending else { return nil }
        return trailing(items[at].text) != nil ? at : nil
    }
}
