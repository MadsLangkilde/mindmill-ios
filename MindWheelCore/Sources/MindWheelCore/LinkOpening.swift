import Foundation

/// Where a link in a reply opens: ask each time, the app's own viewer, or the phone's default browser.
public enum OpenLinks: String, CaseIterable, Sendable {
    case ask, app, browser

    public var title: String {
        switch self {
        case .ask: return "Ask"
        case .app: return "In the app"
        case .browser: return "In the browser"
        }
    }

    public static func of(_ id: String?) -> OpenLinks { OpenLinks(rawValue: id ?? "") ?? .ask }
}

/// What fetched bytes are, by their first bytes, since sites often send pictures with the wrong type or none.
public enum Sniffed: Sendable, Equatable {
    case png, jpeg, gif, webp, bmp, svg, html, unknown

    public var isRaster: Bool { [.png, .jpeg, .gif, .webp, .bmp].contains(self) }

    public static func of(_ data: Data, contentType: String? = nil) -> Sniffed {
        let bytes = [UInt8](data.prefix(1024))
        func at(_ i: Int) -> Int { i < bytes.count ? Int(bytes[i]) : -1 }
        func ascii(_ from: Int, _ s: String) -> Bool { s.utf8.enumerated().allSatisfy { at(from + $0.offset) == Int($0.element) } }
        if at(0) == 0x89 && ascii(1, "PNG") { return .png }
        if at(0) == 0xFF && at(1) == 0xD8 && at(2) == 0xFF { return .jpeg }
        if ascii(0, "GIF8") { return .gif }
        if ascii(0, "RIFF") && ascii(8, "WEBP") { return .webp }
        if ascii(0, "BM") && data.count > 26 { return .bmp }
        let text = String(decoding: bytes, as: UTF8.self)
        let head = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF} \n\r\t")).lowercased()
        if head.hasPrefix("<svg") || (head.contains("<svg") && !head.contains("<html") && !head.contains("<body")) { return .svg }
        if head.hasPrefix("<!doctype html") || head.hasPrefix("<html") || head.contains("<head") || head.contains("<body") { return .html }
        if contentType?.lowercased().contains("svg") == true { return .svg }
        return .unknown
    }
}

/// Pinch zoom in every web view the app shows (link slides, videos, pictures it can't decode, the Mac's previews),
/// also on pages that forbid it: their viewport is rewritten to allow it.
public enum WebZoom {
    public static let viewport = "width=device-width, initial-scale=1, minimum-scale=0.25, maximum-scale=10, user-scalable=yes"

    /// A viewport `content` that stops pinch zoom: `user-scalable=no`, or a `maximum-scale` of 1 or less.
    public static let blocking = "user-scalable\\s*=\\s*(no|0)|maximum-scale\\s*=\\s*(0*(\\.\\d+)?|1(\\.0*)?)\\s*(,|;|$)"

    public static func blocksZoom(_ viewport: String) -> Bool {
        viewport.range(of: blocking, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Rewrites every viewport that blocks zoom to `viewport`, now and whenever the page changes it again, and lets
    /// the page itself be pinched (`touch-action` on the document).
    public static let script = """
    (function () {
      var allow = '\(viewport)';
      var blocking = new RegExp('\(blocking.replacingOccurrences(of: "\\", with: "\\\\"))', 'i');
      function fix() {
        var metas = document.querySelectorAll('meta[name="viewport"]');
        for (var i = 0; i < metas.length; i++) {
          if (blocking.test(metas[i].getAttribute('content') || '')) metas[i].setAttribute('content', allow);
        }
        if (document.documentElement) document.documentElement.style.setProperty('touch-action', 'auto', 'important');
        if (document.body) document.body.style.setProperty('touch-action', 'auto', 'important');
      }
      fix();
      if (!window.__mindwheelZoom && window.MutationObserver && document.documentElement) {
        window.__mindwheelZoom = true;
        new MutationObserver(fix).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ['content'] });
      }
    })();
    """

    private static func attribute(_ url: String) -> String {
        url.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static let fitPage = "<meta name=\"viewport\" content=\"\(viewport)\">" +
        "<style>html,body{margin:0;height:100%;background:transparent;display:flex;align-items:center;justify-content:center}" +
        "img,video{max-width:100%;max-height:100%}p{font:14px -apple-system,sans-serif;color:#888;padding:16px}</style>"

    /// A small page that plays a video link, fitted to the slide.
    public static func videoPage(_ url: String) -> String {
        "<!DOCTYPE html><html><head>\(fitPage)</head><body><video src=\"\(attribute(url))\" controls playsinline preload=\"metadata\"></video></body></html>"
    }

    /// A small page that shows a picture the phone draws in a web view (an SVG, or one it can't decode).
    public static func picturePage(_ url: String) -> String {
        "<!DOCTYPE html><html><head>\(fitPage)</head><body><img src=\"\(attribute(url))\" alt=\"\" " +
            "onerror=\"document.body.innerHTML='<p>The picture didn\\'t load. Open it in the browser.</p>'\"></body></html>"
    }
}
