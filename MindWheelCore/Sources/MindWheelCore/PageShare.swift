import Foundation

/// A page the user opened on the phone for a reply's ```capture block, where they are signed in: its visible text goes
/// to the session with `session.capture`.
public struct PageShare: Equatable, Sendable {
    public var url: String
    public var title: String
    public var text: String

    public init(url: String, title: String, text: String) {
        self.url = url
        self.title = title
        self.text = text
    }

    /// Run in the page: its title and visible text, as JSON.
    public static let script = "JSON.stringify({title: document.title || '', text: document.body ? document.body.innerText : ''})"

    /// What `script` gave, for the page now at `url`. Nil when the page has no text yet.
    public static func of(_ json: String, url: String) -> PageShare? {
        guard let o = parseJSONObject(json) else { return nil }
        let text = o.string("text") ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return PageShare(url: url, title: (o.string("title") ?? "").trimmingCharacters(in: .whitespacesAndNewlines), text: text)
    }

    public func params(session: String) -> JSONObject {
        jsonOf(("id", session), ("url", url), ("title", title.isEmpty ? nil : title), ("text", text))
    }

    /// Said when the Mac answers `unknown method`.
    public static let macTooOld = "The Mac can't take pages yet; update MindWheel on the Mac."
}
