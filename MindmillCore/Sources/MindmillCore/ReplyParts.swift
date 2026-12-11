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
