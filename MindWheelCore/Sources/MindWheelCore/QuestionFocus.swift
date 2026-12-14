import Foundation

/// The reply of a session whose question waits on the user: where its dismiss cross goes, and whether its options are
/// buttons that answer now. On a Mac with the `asking` feature the session's `asking` names that reply. It can be an
/// earlier one when Claude went on by itself after asking, and stays answerable while Claude works (the Mac queues the
/// answer for the end of the turn); no `asking` means nothing to answer. Older Macs: the last reply, while the session
/// waits and doesn't work.
public struct QuestionFocus: Equatable, Sendable {
    /// The reply the question is in, as an index into the items shown.
    public var waiting: Int?
    /// The reply whose options are buttons that can be answered now.
    public var active: Int?

    public init(waiting: Int? = nil, active: Int? = nil) {
        self.waiting = waiting
        self.active = active
    }

    public static func of(_ items: [ChatItem], session: SessionInfo?, busy: Bool, features: Set<String>) -> QuestionFocus {
        of(items, busy: busy, leftBehind: session?.questionLeftBehind ?? false, asking: session?.asking, features: features,
           needsYou: session?.needsYou ?? false, asksArchive: session?.asksArchive ?? false)
    }

    /// `asking` counts the Mac's items; `items` may also hold the phone's own notes and messages still on their way.
    public static func of(_ items: [ChatItem], busy: Bool, leftBehind: Bool, asking: Int?, features: Set<String>,
                          needsYou: Bool = true, asksArchive: Bool = false) -> QuestionFocus {
        if leftBehind { return QuestionFocus() }
        guard features.contains(MacFeature.asking) else {
            let waits = needsYou && !asksArchive
            return QuestionFocus(waiting: waits ? ReplyParts.waitingIndex(items, busy: busy) : nil,
                                 active: ReplyParts.activeIndex(items, busy: busy))
        }
        guard let asking, let at = position(ofMacItem: asking, in: items), items[at].role == "assistant" else { return QuestionFocus() }
        return QuestionFocus(waiting: asksArchive ? nil : at, active: ReplyParts.trailing(items[at].text) != nil ? at : nil)
    }

    /// Where the Mac's item `n` is among `items`.
    public static func position(ofMacItem n: Int, in items: [ChatItem]) -> Int? {
        guard n >= 0 else { return nil }
        var seen = 0
        for (i, item) in items.enumerated() where !item.local && !item.pending {
            if seen == n { return i }
            seen += 1
        }
        return nil
    }
}
