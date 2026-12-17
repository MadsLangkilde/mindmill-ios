import Foundation

/// Tools the user always allows (`session.allow_always`, `tools.always_allowed`), said in plain words.
public enum AlwaysAllow {
    /// `Bash(git:*)` is "git commands", `Bash(npm test)` "the command “npm test”", `Bash` "every command"; any other
    /// tool by its name (`mcp__github__create_issue` as "create_issue (github)").
    public static func describe(_ pattern: String) -> String {
        let p = pattern.trimmingCharacters(in: .whitespaces)
        let (tool, arg) = split(p)
        if tool == "Bash" {
            guard let arg, !arg.isEmpty, arg != "*" else { return "every command" }
            if arg.hasSuffix(":*") { return "\(arg.dropLast(2)) commands" }
            if arg.hasSuffix(" *") { return "\(arg.dropLast(2)) commands" }
            return "the command “\(arg)”"
        }
        if tool.hasPrefix("mcp__") {
            let parts = tool.split(separator: "_", omittingEmptySubsequences: true).map(String.init)
            if parts.count >= 3 { return "\(parts.dropFirst(2).joined(separator: "_")) (\(parts[1]))" }
        }
        return tool.isEmpty ? p : tool
    }

    private static func split(_ p: String) -> (String, String?) {
        guard let open = p.firstIndex(of: "("), p.hasSuffix(")") else { return (p, nil) }
        return (String(p[..<open]), String(p[p.index(after: open)..<p.index(before: p.endIndex)]))
    }

    /// The list without `pattern`, to send as `set`.
    public static func removing(_ pattern: String, from list: [String]) -> [String] { list.filter { $0 != pattern } }

    /// The Mac doesn't know the action yet (older than 2026-12-17): the button goes away.
    public static func isUnknown(_ error: Error) -> Bool {
        guard let e = error as? RemoteError else { return false }
        if e.isUnknownMethod || e.code.contains("unknown") { return true }
        let m = e.message.lowercased()
        return (e.code == ErrorCode.badParams || e.code == "not_found") && (m.contains("unknown") || m.contains("no such action"))
    }

    /// A failed outcome that says the action isn't known.
    public static func isUnknown(speech: String) -> Bool {
        let m = speech.lowercased()
        return m.contains("unknown action") || m.contains("no such action") || m.contains("doesn't know")
    }
}
