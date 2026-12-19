import Foundation

/// A long text pasted into a message box. In the box it is a token where it was pasted, `[Pasted text #1 · 23 lines]`,
/// numbered per message. Sent, each token becomes a block of its own lines in its place:
///
///     <pasted-text lines="23">
///     …the text as pasted…
///     </pasted-text>
///
/// with `</pasted-text>` inside the text written `<\/pasted-text>`. Every app shows a message's blocks where they are,
/// collapsed, and opens them on a tap (`segments(of:)`). Kept the same as KBCore's, Android's and Windows'.
public struct PastedText: Equatable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var text: String
    /// Its number in the message being written: `#1` in the token.
    public var number: Int

    public init(_ text: String, number: Int = 1, id: UUID = UUID()) {
        self.id = id
        self.text = text
        self.number = number
    }

    /// Pastes this long become a token.
    public static let minLines = 8
    public static let minCharacters = 800

    public static func isLong(_ text: String) -> Bool {
        lineCount(text) >= minLines || text.count >= minCharacters
    }

    public static func lineCount(_ text: String) -> Int {
        let trimmed = text.trimmingCharacters(in: .newlines)
        return trimmed.isEmpty ? 0 : trimmed.split(separator: "\n", omittingEmptySubsequences: false).count
    }

    public var lines: Int { Self.lineCount(text) }

    public static func label(lines: Int) -> String { lines == 1 ? "Pasted text · 1 line" : "Pasted text · \(lines) lines" }

    public var label: String { Self.label(lines: lines) }

    /// What stands for it in the message box.
    public var token: String { "[Pasted text #\(number) · \(lines == 1 ? "1 line" : "\(lines) lines")]" }

    /// A new paste for a message that holds `pastes`: numbered one past the highest.
    public static func next(_ text: String, after pastes: [PastedText]) -> PastedText {
        PastedText(text, number: (pastes.map(\.number).max() ?? 0) + 1)
    }

    /// The pastes whose token is still in `text`: deleting a token removes its paste.
    public static func kept(_ pastes: [PastedText], in text: String) -> [PastedText] {
        pastes.filter { text.contains($0.token) }
    }

    public static let open = "<pasted-text lines=\""
    public static let close = "</pasted-text>"
    static let escapedClose = "<\\/pasted-text>"

    /// The block sent for it: the opening tag, the text (trailing new lines left off), the closing tag, each on lines
    /// of their own.
    public var block: String {
        var body = text
        while body.hasSuffix("\n") || body.hasSuffix("\r") { body.removeLast() }
        return Self.open + "\(lines)\">\n" + body.replacingOccurrences(of: Self.close, with: Self.escapedClose) + "\n" + Self.close
    }

    /// The message to send: `text` with every paste's token replaced in place by its block, on lines of its own
    /// (spaces beside the token go).
    /// Tokens deleted from the text drop their pastes.
    public static func message(withTokens text: String, pastes: [PastedText]) -> String {
        var out = text
        for p in pastes {
            guard let r = out.range(of: p.token) else { continue }
            var before = out[..<r.lowerBound], after = out[r.upperBound...]
            while before.hasSuffix(" ") || before.hasSuffix("\t") { before.removeLast() }
            while after.hasPrefix(" ") || after.hasPrefix("\t") { after.removeFirst() }
            let lead = before.isEmpty || before.hasSuffix("\n") ? "" : "\n"
            let trail = after.isEmpty || after.hasPrefix("\n") ? "" : "\n"
            out = String(before) + lead + p.block + trail + String(after)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A part of a message: text, or a pasted block with its text as pasted.
    public enum Segment: Equatable, Sendable {
        case text(String)
        case paste(text: String, lines: Int)
    }

    /// A message's text and pasted blocks in order. Text beside a block is trimmed at the block's edges, and empty
    /// text is left out. A message without blocks is one text part.
    public static func segments(of message: String) -> [Segment] {
        var out: [Segment] = []
        var rest = Substring(message)
        func addText(_ s: Substring) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.text(t)) }
        }
        while let start = rest.range(of: open) {
            let afterOpen = rest[start.upperBound...]
            guard let quote = afterOpen.range(of: "\">\n"),
                  let lines = Int(afterOpen[..<quote.lowerBound]),
                  let end = afterOpen[quote.upperBound...].range(of: "\n" + close) else { break }
            let next = afterOpen[end.upperBound...]
            guard next.isEmpty || next.hasPrefix("\n") || next.hasPrefix("\r") else { break }
            addText(rest[..<start.lowerBound])
            let body = String(afterOpen[quote.upperBound..<end.lowerBound]).replacingOccurrences(of: escapedClose, with: close)
            out.append(.paste(text: body, lines: lines))
            rest = next
        }
        if out.isEmpty { return message.isEmpty ? [] : [.text(message)] }
        addText(rest)
        return out
    }

    /// Whether a message holds a pasted block.
    public static func hasBlocks(_ message: String) -> Bool {
        segments(of: message).contains { if case .paste = $0 { true } else { false } }
    }

    /// The message with each block as its label, for a line that can't show it collapsed (a title, a preview).
    public static func plain(_ message: String) -> String {
        guard hasBlocks(message) else { return message }
        return segments(of: message).map { s in
            switch s {
            case .text(let t): t
            case .paste(_, let lines): "[\(label(lines: lines))]"
            }
        }.joined(separator: "\n")
    }

    /// A sent message back in a box to change: each block a token again, with its paste, numbered after `pastes`.
    public static func editable(_ message: String, after pastes: [PastedText] = []) -> (text: String, pastes: [PastedText]) {
        guard hasBlocks(message) else { return (message, []) }
        var made: [PastedText] = []
        let parts = segments(of: message).map { s -> String in
            switch s {
            case .text(let t): return t
            case .paste(let text, _):
                let p = next(text, after: pastes + made)
                made.append(p)
                return p.token
            }
        }
        return (parts.joined(separator: "\n"), made)
    }

    /// Text that just went into a box, found by comparing it before and after: the long run that came in, if any.
    /// Returns what the box keeps and the paste taken out of it.
    public static func takeLongInsert(old: String, new: String) -> (kept: String, pasted: String)? {
        guard new.count > old.count else { return nil }
        let o = Array(old), n = Array(new)
        var start = 0
        while start < o.count, o[start] == n[start] { start += 1 }
        var endO = o.count, endN = n.count
        while endO > start, endN > start, o[endO - 1] == n[endN - 1] { endO -= 1; endN -= 1 }
        guard endO == start else { return nil }
        let inserted = String(n[start..<endN])
        guard isLong(inserted) else { return nil }
        return (String(o), inserted)
    }

    /// A long paste that just went into a box, as a token where it landed: the box's new text and the paste, numbered
    /// after `pastes`. Nil when what came in is short (it stays as typed text).
    public static func tokenize(old: String, new: String, after pastes: [PastedText]) -> (text: String, paste: PastedText)? {
        guard new.count > old.count else { return nil }
        let o = Array(old), n = Array(new)
        var start = 0
        while start < o.count, o[start] == n[start] { start += 1 }
        var endO = o.count, endN = n.count
        while endO > start, endN > start, o[endO - 1] == n[endN - 1] { endO -= 1; endN -= 1 }
        guard endO == start else { return nil }
        let inserted = String(n[start..<endN])
        guard isLong(inserted) else { return nil }
        let p = next(inserted, after: pastes)
        return (String(o[..<start]) + p.token + String(o[start...]), p)
    }

    /// An edit that took part of a token away takes all of it: the box's text with the whole token gone, or nil when
    /// no token was touched. Its paste then drops out (`kept(_:in:)`).
    public static func wholeTokens(old: String, new: String, pastes: [PastedText]) -> String? {
        guard new.count < old.count else { return nil }
        let o = Array(old), n = Array(new)
        var start = 0
        while start < n.count, o[start] == n[start] { start += 1 }
        var endO = o.count, endN = n.count
        while endO > start, endN > start, o[endO - 1] == n[endN - 1] { endO -= 1; endN -= 1 }
        var from = start, to = endO
        var touched = false
        for p in pastes {
            guard let r = old.range(of: p.token) else { continue }
            let a = old.distance(from: old.startIndex, to: r.lowerBound), b = old.distance(from: old.startIndex, to: r.upperBound)
            guard a < endO, b > start, !(a >= start && b <= endO) else { continue }
            from = min(from, a)
            to = max(to, b)
            touched = true
        }
        guard touched else { return nil }
        return String(o[..<from]) + String(n[start..<endN]) + String(o[to...])
    }
}
