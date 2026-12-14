import Foundation

/// How the phone's viewer shows a link: a picture to zoom, a video to play, or a web page.
public enum LinkKind: String, Sendable, Hashable {
    case image, video, page
}

/// A web link in a reply the phone can show itself: where it goes, what to call it, and what it is.
public struct ReplyLink: Equatable, Sendable, Hashable {
    public var url: String
    public var title: String
    public var kind: LinkKind

    public init(_ url: String, _ title: String, _ kind: LinkKind) {
        self.url = url
        self.title = title
        self.kind = kind
    }
}

/// A file a reply names on the Mac (`/Users/…/a.png`, `~/…/b.html`): the phone can't fetch it from a Mac without
/// previews. `title` is what the reply calls it, when it says.
public struct MacFile: Equatable, Sendable, Hashable {
    public var path: String
    public var name: String
    public var title: String?

    public init(_ path: String, _ name: String, _ title: String? = nil) {
        self.path = path
        self.name = name
        self.title = title
    }
}

/// A reply's links and Mac files, in the order the reply has them, each once.
public struct LinkSet: Equatable, Sendable {
    public var links: [ReplyLink]
    public var files: [MacFile]
    public var isEmpty: Bool { links.isEmpty && files.isEmpty }
}

/// What a reply shows of the things it asks the user to look at.
public enum ReplyPreviews: Equatable, Sendable {
    /// The Mac made a slideshow of them (`previews{id, titles}`): open it in the preview web view.
    case slideshow(id: String, titles: [String])
    /// The Mac sent no `previews`, so the phone shows what the reply links to itself and names the files on the Mac
    /// it can't fetch. `macTooOld`: the reply has a ```previews block, so the Mac's MindWheel is too old to serve them.
    case links(links: [ReplyLink], files: [MacFile], macTooOld: Bool)

    /// The Mac's slideshow goes above the reply: its text may still show the links it was made from. What the phone
    /// gathers itself goes below.
    public var showsAbove: Bool {
        if case .slideshow = self { return true }
        return false
    }

    /// The Mac's slideshow when the item carries `previews` (whether or not the reply also has choices, and on older
    /// replies too); without it, the links the reply has and the files on the Mac it names. Nil for everything else.
    public static func of(role: String, text: String, previewsId: String? = nil, titles: [String] = []) -> ReplyPreviews? {
        guard role == "assistant" else { return nil }
        if let id = previewsId, !id.isEmpty { return .slideshow(id: id, titles: titles.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) }
        let found = ReplyLinks.of(text)
        let block = ReplyLinks.previewBlocks(text) != nil
        if found.isEmpty && !block { return nil }
        return .links(links: found.links, files: found.files, macTooOld: block)
    }
}

/// The things a reply points at that the user may want to look at, for when the Mac sent no `previews`: Markdown
/// links and images, `<…>` links and bare http(s) URLs, each with a title (the link's text, a label before a bare URL,
/// else the file or site name) and a `LinkKind`; and paths of viewable files on the Mac. A ```previews block
/// (`Title | path or URL`) counts too; ```choices blocks and code in a programming language don't.
public enum ReplyLinks {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]
    static let videoExtensions: Set<String> = ["mp4", "webm"]
    /// What a Mac file must be for a preview to make sense; other paths in a reply are code talk.
    static let viewableFiles = imageExtensions.union(videoExtensions).union(["mov", "html", "htm", "pdf"])
    static let imageHosts: Set<String> = [
        "i.imgur.com", "images.unsplash.com", "pbs.twimg.com", "i.redd.it", "media.giphy.com", "placehold.co",
        "picsum.photos", "via.placeholder.com", "user-images.githubusercontent.com",
        "private-user-images.githubusercontent.com", "lh3.googleusercontent.com",
    ]
    /// Code fences whose lines are read like text: no language, or plain text.
    static let textFences: Set<String> = ["", "text", "txt", "plain", "plaintext", "md", "markdown"]

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }

    nonisolated(unsafe) private static let fence = re("^\\s*```")
    nonisolated(unsafe) private static let markdownLink = re("(!?)\\[([^\\]]*)\\]\\(\\s*<?([^)\\s>]+)>?(?:\\s+\"[^\"]*\")?\\s*\\)")
    nonisolated(unsafe) private static let angleLink = re("<(https?://[^>\\s]+)>")
    nonisolated(unsafe) private static let bareUrl = re("https?://[^\\s<>\"'`\\[\\]{}|\\\\^]+", .caseInsensitive)
    nonisolated(unsafe) private static let filePath = re("(?<![\\w:/.~])(?:file://)?(~?/[^\\s`'\"<>()\\[\\]|,;*]+)")
    nonisolated(unsafe) private static let codeSpan = re("`([^`]+)`")
    nonisolated(unsafe) private static let listMarker = re("^\\s*(?:[-*+•]|\\d{1,3}[.)])\\s+")
    nonisolated(unsafe) private static let emphasis = re("^(\\*\\*|__|`)(.+)\\1$")
    nonisolated(unsafe) private static let joiner = re("^[\\s,;.]*(?:(?:and|or)\\b)?[\\s,;.]*", .caseInsensitive)

    static func isFence(_ line: String) -> Bool { fence.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil }

    static func fenceKind(_ line: String) -> String {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("```") { t.removeFirst(3) }
        return t.trimmingCharacters(in: .whitespaces).lowercased().split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    }

    static func lines(_ markdown: String) -> [String] {
        markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    public static func of(_ markdown: String) -> LinkSet {
        var linkOrder: [String] = []
        var links: [String: (link: ReplyLink, named: Bool)] = [:]
        var fileOrder: [String] = []
        var files: [String: MacFile] = [:]

        func addLink(_ url: String, _ title: String?, _ image: Bool) {
            let known = links[url]
            let named = !(title ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            if let known, known.named || !named { return }
            let kind = known?.link.kind ?? self.kind(url, image: image)
            if known == nil { linkOrder.append(url) }
            links[url] = (ReplyLink(url, named ? title! : fallbackTitle(url), kind), named)
        }
        func addFile(_ raw: String, _ title: String?, listed: Bool = false) {
            var path = raw.hasPrefix("file://") ? String(raw.dropFirst(7)) : raw
            path = path.trimmingCharacters(in: .whitespaces)
            while let last = path.last, ".,;:!?".contains(last) { path.removeLast() }
            if !listed && !viewableFiles.contains(fileExtension(path)) { return }
            let name = path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
            if name.isEmpty { return }
            let t = title.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let known = files[path]
            if known == nil { fileOrder.append(path) }
            if known == nil || (known?.title == nil && t != nil) { files[path] = MacFile(path, name, t) }
        }

        let all = lines(markdown)
        var i = 0
        while i < all.count {
            if !isFence(all[i]) {
                readLine(all[i], addLink: addLink) { addFile($0, $1) }
                i += 1
                continue
            }
            let kind = fenceKind(all[i])
            var end = i + 1
            while end < all.count && !isFence(all[end]) { end += 1 }
            let body = all[(i + 1)..<min(end, all.count)]
            if kind == "previews" || kind == "preview" {
                for line in body {
                    guard let (title, target) = previewLine(line) else { continue }
                    if isWebUrl(target) { addLink(target, title, false) } else { addFile(target, title, listed: true) }
                }
            } else if textFences.contains(kind) {
                for line in body { readLine(line, addLink: addLink) { addFile($0, $1) } }
            }
            i = end + 1
        }
        return LinkSet(links: linkOrder.compactMap { links[$0]?.link }, files: fileOrder.compactMap { files[$0] })
    }

    private static func group(_ m: NSTextCheckingResult, _ i: Int, _ ns: NSString) -> String {
        let r = m.range(at: i)
        return r.location == NSNotFound ? "" : ns.substring(with: r)
    }

    private static func readLine(_ line: String, addLink: (String, String?, Bool) -> Void, addFile: (String, String?) -> Void) {
        let ns = line as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var taken: [NSRange] = []
        func free(_ r: NSRange) -> Bool { !taken.contains { $0.location < r.location + r.length && r.location < $0.location + $0.length } }

        for m in markdownLink.matches(in: line, range: whole) {
            taken.append(m.range)
            let image = group(m, 1, ns) == "!"
            let text = plain(group(m, 2, ns))
            let target = group(m, 3, ns)
            let title = text.isEmpty || isWebUrl(text) ? nil : text
            if isWebUrl(target) { addLink(target, title, image) }
            else if target.hasPrefix("/") || target.hasPrefix("~/") || target.hasPrefix("file://") { addFile(target, title) }
        }
        for m in angleLink.matches(in: line, range: whole) where free(m.range) {
            taken.append(m.range)
            addLink(group(m, 1, ns), label(ns, m.range.location, taken), false)
        }
        for m in bareUrl.matches(in: line, range: whole) where free(m.range) {
            let url = cleanUrl(ns.substring(with: m.range))
            taken.append(NSRange(location: m.range.location, length: (url as NSString).length))
            addLink(url, label(ns, m.range.location, taken), false)
        }
        for m in codeSpan.matches(in: line, range: whole) {
            let inside = group(m, 1, ns).trimmingCharacters(in: .whitespaces)
            if (inside.hasPrefix("/") || inside.hasPrefix("~/") || inside.hasPrefix("file://")) && free(m.range) {
                taken.append(m.range)
                addFile(inside, label(ns, m.range.location, taken))
            }
        }
        for m in filePath.matches(in: line, range: whole) where free(m.range) {
            taken.append(m.range)
            addFile(group(m, 1, ns), label(ns, m.range.location, taken))
        }
    }

    /// What the reply calls the thing at `at`: the words before it on the line, back to the previous link, when they
    /// read as a label ("- **Rounded**: https://…", "Flat — https://…", "Outline (https://…)").
    private static func label(_ line: NSString, _ at: Int, _ taken: [NSRange]) -> String? {
        let from = taken.filter { $0.location + $0.length <= at && $0.location < at }.map { $0.location + $0.length }.max() ?? 0
        var before = line.substring(with: NSRange(location: from, length: max(0, at - from)))
        before = listMarker.stringByReplacingMatches(in: before, range: NSRange(location: 0, length: (before as NSString).length), withTemplate: "")
        var trimmed = before
        while let l = trimmed.last, l.isWhitespace { trimmed.removeLast() }
        let separators = ":-–—|(=>"
        let separated = trimmed.last.map { separators.contains($0) } ?? false
        var core = trimmed
        while let l = core.last, separators.contains(l) || l == " " { core.removeLast() }
        let coreTrim = core.trimmingCharacters(in: .whitespaces)
        let emphasised = emphasis.firstMatch(in: coreTrim, range: NSRange(location: 0, length: (coreTrim as NSString).length)) != nil
        if !separated && !emphasised { return nil }
        let p = plain(core)
        let text = joiner.stringByReplacingMatches(in: p, range: NSRange(location: 0, length: (p as NSString).length), withTemplate: "")
        return !text.isEmpty && text.count <= 60 ? text : nil
    }

    private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "").replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    }

    /// A ```previews line as (title, path or URL); a bare path is titled by its file name.
    static func previewLine(_ raw: String) -> (String?, String)? {
        var line = raw.trimmingCharacters(in: .whitespaces)
        for marker in ["- ", "* ", "• "] where line.hasPrefix(marker) { line = String(line.dropFirst(marker.count)) }
        if line.isEmpty { return nil }
        let parts = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let target = (parts.count > 1 ? parts.dropFirst().joined(separator: "|") : parts[0]).trimmingCharacters(in: CharacterSet(charactersIn: " `\"'"))
        if target.isEmpty { return nil }
        return (parts.count > 1 && !parts[0].isEmpty ? parts[0] : nil, target)
    }

    /// The titles in a reply's ```previews blocks (`Title | path`, or a bare path titled by its file name); nil
    /// without one.
    public static func previewBlocks(_ markdown: String) -> [String]? {
        let all = lines(markdown)
        var titles: [String] = []
        var i = 0
        while i < all.count {
            if !isFence(all[i]) { i += 1; continue }
            let kind = fenceKind(all[i])
            var end = i + 1
            while end < all.count && !isFence(all[end]) { end += 1 }
            if kind == "previews" || kind == "preview" {
                for line in all[(i + 1)..<min(end, all.count)] {
                    guard let (title, path) = previewLine(line) else { continue }
                    titles.append(title ?? (path.split(separator: "/").last.map(String.init) ?? path))
                }
            }
            i = end + 1
        }
        return titles.isEmpty ? nil : titles
    }

    /// A bare URL without what ends the sentence around it: trailing punctuation, and a ")" it doesn't open.
    public static func cleanUrl(_ raw: String) -> String {
        var url = raw
        while let last = url.last {
            if ".,;:!?*_~'\"".contains(last) { url.removeLast() }
            else if last == ")" && url.filter({ $0 == "(" }).count < url.filter({ $0 == ")" }).count { url.removeLast() }
            else { return url }
        }
        return url
    }

    public static func isWebUrl(_ s: String) -> Bool {
        let l = s.lowercased()
        return l.hasPrefix("http://") || l.hasPrefix("https://")
    }

    /// What `url` is: by its file extension, then a Markdown image (`image`) or a host that only serves pictures.
    public static func kind(_ url: String, image: Bool = false) -> LinkKind {
        let ext = fileExtension(path(url))
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if image { return .image }
        if imageHosts.contains(host(url)) { return .image }
        if host(url) == "github.com" && path(url).hasPrefix("/user-attachments/assets/") { return .image }
        return .page
    }

    /// Where the file behind a picture link is, for links to a site's page about the file rather than the file:
    /// GitHub's `blob` pages (the raw file), Dropbox shares (`raw=1`) and Google Drive files (the file's view URL).
    public static func directUrl(_ url: String) -> String {
        guard let u = components(url) else { return url }
        let host = self.host(url)
        let segments = u.percentEncodedPath.split(separator: "/").map(String.init)
        if host == "github.com" && segments.count >= 5 && segments[2] == "blob" {
            return "https://raw.githubusercontent.com/" + ([segments[0], segments[1]] + segments.dropFirst(3)).joined(separator: "/")
        }
        if host == "dropbox.com" || host.hasSuffix(".dropbox.com") {
            let query = (u.percentEncodedQuery ?? "").split(separator: "&").map(String.init)
                .filter { !$0.isEmpty && !$0.hasPrefix("dl=") && !$0.hasPrefix("raw=") }
            let base = String(url.prefix { $0 != "?" }.prefix { $0 != "#" })
            return base + "?" + (query + ["raw=1"]).joined(separator: "&")
        }
        if host == "drive.google.com" && segments.count >= 3 && segments[0] == "file" && segments[1] == "d" {
            return "https://drive.google.com/uc?export=view&id=" + segments[2]
        }
        return url
    }

    /// A title for a link the reply doesn't name: its file name when it has one, a Figma file's name, else the site.
    public static func fallbackTitle(_ url: String) -> String {
        let host = self.host(url)
        let segments = path(url).split(separator: "/").map { decode(String($0)) }
        if let last = segments.last, !fileExtension(last).isEmpty, !["php", "aspx", "jsp"].contains(fileExtension(last)) { return last }
        if host.hasSuffix("figma.com") && segments.count >= 3 && ["file", "design", "proto", "board", "slides"].contains(segments[0]) {
            let name = segments[2].replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "Figma" : name
        }
        return host.isEmpty ? url : host
    }

    /// The option of `options` a link titled `title` (at `url`) shows: the one its title or file name is, or else the
    /// longest one either contains (case aside). Nil when none does.
    public static func optionFor(_ title: String, _ url: String?, _ options: [ChoiceOption]) -> ChoiceOption? {
        var names: [String] = []
        for n in [title, url.map { stem(decode(path($0).split(separator: "/").last.map(String.init) ?? "")) }].compactMap({ $0 }).map(norm)
            where !n.isEmpty && !names.contains(n) { names.append(n) }
        var best: ChoiceOption?
        var score = 0
        for o in options {
            let label = norm(o.label)
            if label.isEmpty { continue }
            for n in names {
                let s: Int
                if n == label { s = 1000 }
                else if label.count >= 3 && contains(n, label) { s = label.count }
                else if n.count >= 3 && contains(label, n) { s = n.count }
                else { s = 0 }
                if s > score { score = s; best = o }
            }
        }
        return best
    }

    /// The option a file on the Mac shows, by the reply's title for it or its file name.
    public static func optionFor(_ file: MacFile, _ options: [ChoiceOption]) -> ChoiceOption? {
        optionFor(file.title ?? stem(file.name), nil, options) ?? optionFor(stem(file.name), nil, options)
    }

    /// Whole words only, so "Red" isn't found in "Redesign".
    private static func contains(_ text: String, _ word: String) -> Bool {
        text.range(of: "(^|\\W)" + NSRegularExpression.escapedPattern(for: word) + "($|\\W)", options: .regularExpression) != nil
    }

    private static func norm(_ s: String) -> String {
        var t = s.lowercased()
            .replacingOccurrences(of: "[*`\"“”‘’]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        while let l = t.last, ".:!?".contains(l) { t.removeLast() }
        return t
    }

    private static func stem(_ name: String) -> String {
        guard let dot = name.lastIndex(of: ".") else { return name }
        return String(name[..<dot])
    }

    static func fileExtension(_ path: String) -> String {
        let name = path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? path
        guard let dot = name.lastIndex(of: ".") else { return "" }
        return String(name[name.index(after: dot)...]).lowercased()
    }

    private static func components(_ url: String) -> URLComponents? {
        URLComponents(string: url.replacingOccurrences(of: " ", with: "%20"))
    }

    static func host(_ url: String) -> String {
        var h = components(url)?.host ?? {
            let after = url.components(separatedBy: "://").dropFirst().first ?? url
            return String(after.prefix { $0 != "/" && $0 != "?" })
        }()
        h = h.lowercased()
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    static func path(_ url: String) -> String {
        if let c = components(url) { return c.percentEncodedPath }
        guard isWebUrl(url) else { return url }
        let after = url.components(separatedBy: "://").dropFirst().joined(separator: "://")
        guard let slash = after.firstIndex(of: "/") else { return "/" }
        return String(after[slash...].prefix { $0 != "?" && $0 != "#" })
    }

    private static func decode(_ s: String) -> String { s.removingPercentEncoding ?? s }

    /// The site a link goes to, for a line under its title: "example.com".
    public static func site(_ url: String) -> String? {
        guard isWebUrl(url) else { return nil }
        let h = host(url)
        return h.isEmpty ? nil : h
    }

    // MARK: The options a reply asks to choose from

    /// A ```choices block (```choices multi: several answers), or a ```strategy block of strategy slugs.
    public struct Choices: Equatable, Sendable {
        public var multi: Bool
        public var options: [ChoiceOption]
        public var strategies: Bool

        /// What choosing `picked` sends: the option itself; a strategy as the Mac words it.
        public func answer(_ picked: [ChoiceOption]) -> String {
            if strategies {
                guard let o = picked.first else { return "No strategy." }
                return o.label.caseInsensitiveCompare("No strategy") == .orderedSame ? "No strategy." : "Use the “\(o.label)” strategy (\(o.label))."
            }
            return picked.map(\.label).joined(separator: ", ")
        }
    }

    private enum Part {
        case text(String)
        case choices(Choices)
    }

    private static func parts(_ markdown: String) -> [Part] {
        var out: [Part] = []
        var text: [String] = []
        func flush() {
            let t = text.joined(separator: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
            if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(.text(t)) }
            text = []
        }
        let all = lines(markdown)
        var i = 0
        while i < all.count {
            if !isFence(all[i]) { text.append(all[i]); i += 1; continue }
            var t = all[i].trimmingCharacters(in: .whitespaces)
            t.removeFirst(3)
            let words = t.trimmingCharacters(in: .whitespaces).lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var end = i + 1
            while end < all.count && !isFence(all[end]) { end += 1 }
            let kind = words.first ?? ""
            if ["choices", "strategy", "strategies"].contains(kind) {
                let options = all[(i + 1)..<min(end, all.count)].map(ChoiceOption.parse).filter { !$0.label.isEmpty }
                if !options.isEmpty {
                    flush()
                    out.append(.choices(Choices(multi: kind == "choices" && words.contains("multi"), options: options, strategies: kind != "choices")))
                }
            } else if kind != "previews" && kind != "preview" {
                text.append(contentsOf: all[i..<min(end + 1, all.count)])
            }
            i = end + 1
        }
        flush()
        return out
    }

    /// The options of a reply that ends by asking: its last choices block, with only plain paragraphs after it.
    public static func trailingChoices(_ markdown: String) -> Choices? {
        let ps = parts(markdown)
        guard let at = ps.lastIndex(where: { if case .choices = $0 { return true }; return false }), case .choices(let c) = ps[at] else { return nil }
        let after = ps[(at + 1)...].flatMap { p -> [String] in if case .text(let t) = p { return t.components(separatedBy: "\n") }; return [] }
        return after.allSatisfy(isPlainLine) ? c : nil
    }

    /// The options a reply asks to choose from: its trailing ```choices block, else its last one.
    public static func choicesOf(_ markdown: String) -> Choices? {
        if let t = trailingChoices(markdown) { return t }
        for p in parts(markdown).reversed() { if case .choices(let c) = p { return c } }
        return nil
    }

    private static func isPlainLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return true }
        if t.hasPrefix("#") || t.hasPrefix("```") || t.hasPrefix("|") || t.hasPrefix(">") || ["---", "***", "___"].contains(t) { return false }
        return t.range(of: "^([-*+]|\\d{1,3}[.)])\\s", options: .regularExpression) == nil
    }

    /// Whether the reply at `at` can be answered now: it is the last thing in the session (steps and app notes aside),
    /// ends with options, and the session neither works nor has left the question behind.
    public static func answerable(roles: [String], texts: [String], at: Int, busy: Bool, leftBehind: Bool) -> Bool {
        if busy || leftBehind { return false }
        guard let last = roles.lastIndex(where: { $0 != "tool" && $0 != "status" }), last == at, roles[at] == "assistant" else { return false }
        return trailingChoices(texts[at]) != nil
    }
}
