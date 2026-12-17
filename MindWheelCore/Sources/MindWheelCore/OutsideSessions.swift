import Foundation

/// A Claude Code session started outside MindWheel (in a terminal, Claude desktop or another app) in a project's
/// folder (`outside.list`). Carried on with `outside.continue`, ignored or shown again with `outside.ignore`.
public struct OutsideSession: Equatable, Sendable, Identifiable, Hashable {
    /// How MindWheel carries it on: `together` shares the same session with where it started; `takeOver` goes on with a
    /// copy and leaves the original as it was.
    public enum Carry: String, Sendable {
        case together, takeOver
    }

    public var id: String
    public var title: String
    /// `terminal`, `desktop` or `other`.
    public var origin: String
    /// Where it was started, in words: "Terminal", "Claude desktop".
    public var originTitle: String
    public var scope: String?
    public var cwd: String
    /// When it was last written to, in seconds since 1970.
    public var updated: Double
    /// Written to in the last two minutes.
    public var activeNow: Bool
    public var ignored: Bool

    public init(id: String, title: String, origin: String = "terminal", originTitle: String = "Terminal", scope: String? = nil,
                cwd: String = "", updated: Double = 0, activeNow: Bool = false, ignored: Bool = false) {
        self.id = id
        self.title = title
        self.origin = origin
        self.originTitle = originTitle
        self.scope = scope
        self.cwd = cwd
        self.updated = updated
        self.activeNow = activeNow
        self.ignored = ignored
    }

    public static func parse(_ o: JSONObject) -> OutsideSession? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let origin = o.string("origin") ?? "other"
        let title = o.string("title").flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "Session"
        let originTitle = o.string("originTitle").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            ?? defaultOriginTitle(origin)
        return OutsideSession(id: id, title: title, origin: origin, originTitle: originTitle,
                              scope: o.string("scope").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                              cwd: o.string("cwd") ?? "", updated: o.double("updated") ?? 0,
                              activeNow: o.bool("activeNow") == true, ignored: o.bool("ignored") == true)
    }

    /// `outside.list`'s `sessions[]`, newest first, each once.
    public static func list(_ data: JSONObject?) -> [OutsideSession] {
        var seen = Set<String>()
        return data.objects("sessions").compactMap(parse).filter { seen.insert($0.id).inserted }.sorted { $0.updated > $1.updated }
    }

    public static func defaultOriginTitle(_ origin: String) -> String {
        switch origin {
        case "terminal": return "Terminal"
        case "desktop": return "Claude desktop"
        default: return "another app"
        }
    }

    /// The SF Symbol for where it was started, as on the Mac.
    public var symbol: String {
        switch origin {
        case "terminal": return "terminal"
        case "desktop": return "macwindow"
        default: return "app.connected.to.app.below.fill"
        }
    }

    /// "Started in Terminal · 5m ago" for its row.
    public func caption(now: Date = Date()) -> String {
        "Started in \(originTitle) · " + (activeNow ? "active now" : TimeAgo.text(updated, now: now))
    }

    /// What working on it together means.
    public var togetherText: String {
        "Work on It Together keeps the same session, shared with \(originTitle): \(originTitle) shows what MindWheel says in it once the session is opened there again. Writing below works on it together."
    }

    /// What taking it over means.
    public var takeOverText: String {
        "Take It Over has MindWheel carry on with a copy of its own; the session in \(originTitle) stays as it was."
    }

    /// The warning for a session written to in the last two minutes; nil otherwise.
    public var activeWarning: String? {
        activeNow ? "\(originTitle) wrote to it in the last two minutes. While it works there, wait for it to finish before writing here." : nil
    }

    /// `outside.continue`'s params; `message` only when it has words.
    public static func continueParams(id: String, carry: Carry, message: String? = nil) -> JSONObject {
        let m = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        return jsonOf(("id", id), ("carry", carry.rawValue), ("message", m?.isEmpty == false ? m : nil))
    }

    /// The new session's id in `outside.continue`'s answer.
    public static func continuedSession(_ data: JSONObject?) -> String? {
        let id = data.text("session") ?? data.obj("session").text("id")
        return id.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    /// `outside.get`'s `items[]` as chat items, read only. `at` comes as seconds since 1970 or as ISO 8601.
    public static func items(_ data: JSONObject?) -> [ChatItem] {
        data.objects("items").enumerated().map { i, o in
            var item = ChatItem.parse(o, id: i)
            if item.at == nil, let at = o.double("at"), at > 0 {
                let f = ISO8601DateFormatter()
                f.formatOptions = [.withInternetDateTime]
                item.at = f.string(from: Date(timeIntervalSince1970: at))
            }
            return item
        }
    }
}

/// How long ago something happened, as the Mac says it in a caption: "just now", "5m ago", "3h ago", "2d ago".
public enum TimeAgo {
    public static func text(_ seconds: Double, now: Date = Date()) -> String {
        guard seconds > 0 else { return "some time ago" }
        let s = max(0, Int(now.timeIntervalSince1970 - seconds))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86_400 { return "\(s / 3600)h ago" }
        return "\(s / 86_400)d ago"
    }
}

/// A session's offer to add the repository it works in (`foreignFolder`) as a project, answered with `session.folder`.
public enum ForeignFolderAnswer: Equatable, Sendable {
    /// A project of its own.
    case addProject
    /// A project of its own, also shown in the selected scope.
    case addTo(scope: String)
    case notNow
    case never

    public var adds: Bool {
        switch self {
        case .addProject, .addTo: return true
        case .notNow, .never: return false
        }
    }

    public func params(session: String) -> JSONObject {
        switch self {
        case .addProject: return jsonOf(("id", session), ("add", true))
        case .addTo(let scope): return jsonOf(("id", session), ("add", true), ("include_in", scope))
        case .notNow: return jsonOf(("id", session), ("add", false))
        case .never: return jsonOf(("id", session), ("add", false), ("never", true))
        }
    }

    public static func text(_ folder: String) -> String {
        "This session works in \(folder), which isn't a project in MindWheel."
    }

    /// The folder's own name, for "Adding shop-ios…".
    public static func name(_ folder: String) -> String {
        let trimmed = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
        return trimmed.split(separator: "/").last.map(String.init) ?? folder
    }
}
