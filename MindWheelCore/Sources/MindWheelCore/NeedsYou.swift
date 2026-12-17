import Foundation

/// How a needs-you card shows what it waits for: the question folded when long, its options as buttons, and the
/// links in it that open the Mac's previews.
public enum NeedsYouText {
    /// Lines shown before "Show more".
    public static let foldedLines = 4

    /// Longer than the folded card shows: more lines than `foldedLines`, or about that much text.
    public static func isLong(_ text: String, lines: Int = NeedsYouText.foldedLines) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.components(separatedBy: "\n").count > lines || t.count > lines * 70
    }

    /// The question of a reply, without its options block or other fenced blocks the card shows apart.
    public static func question(_ reply: String) -> String {
        ReplyParts.parse(reply).compactMap { if case .text(let t) = $0 { return t }; return nil }
            .joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A link in the question opens the previews (when there are some) if it points at a picture or a page file
    /// on the Mac rather than a website.
    public static func opensPreviews(_ url: URL, hasPreviews: Bool) -> Bool {
        guard hasPreviews else { return false }
        let ext = url.pathExtension.lowercased()
        let file = ["png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "html", "htm"].contains(ext)
        let web = url.scheme == "http" || url.scheme == "https"
        return file && (!web || url.host == nil || url.host == "localhost")
    }
}
