import MindWheelCore
import SwiftUI
import UIKit
import WebKit

/// A page in the app, or one of the Mac's previews (every file of it fetched with `preview.get`, so it works away from
/// home). It zooms, also pages that forbid it; the menu opens it in the browser or copies its link.
struct BrowserScreen: View {
    @Environment(AppModel.self) private var app
    let title: String
    let url: String
    let preview: Bool
    @State private var attempt = 0

    var body: some View {
        ZoomingWebPage(url: url, html: nil, preview: preview, attempt: $attempt)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !preview, let u = URL(string: url) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { UIApplication.shared.open(u) } label: { Label("Open in default browser", systemImage: "safari") }
                            Button {
                                UIPasteboard.general.string = url
                            } label: { Label("Copy link", systemImage: "doc.on.doc") }
                            Button { attempt += 1 } label: { Label("Reload", systemImage: "arrow.clockwise") }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("More")
                    }
                }
            }
    }
}

/// A web view filling its place: `url` itself, or `html` (a small page around a video or a picture) with `url` as
/// its base. A thin bar shows it loading; when the page can't load, it says why and offers the browser.
struct ZoomingWebPage: View {
    @Environment(AppModel.self) private var app
    let url: String
    let html: String?
    var preview = false
    @Binding var attempt: Int
    var keepsSignIns = false
    var made: ((WKWebView) -> Void)?
    @State private var progress = 0.0
    @State private var failed: String?

    var body: some View {
        VStack(spacing: 0) {
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .frame(height: 3)
                .opacity(progress < 1 && failed == nil ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: progress >= 1)
            if let why = failed {
                ScrollView {
                    SlideProblem(title: "Couldn't open the page", why: why, url: url) {
                        failed = nil
                        progress = 0
                        attempt += 1
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                ZoomingWebView(url: url, html: html, preview: preview, app: app, progress: $progress, failed: $failed,
                               keepsSignIns: keepsSignIns, made: made)
                    .id("\(url)#\(attempt)")
            }
        }
    }
}

/// A slide or page that couldn't show: what went wrong, the browser, and another try. Top-aligned, like every empty
/// state.
struct SlideProblem: View {
    let title: String
    let why: String
    let url: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "exclamationmark.circle").font(.headline).foregroundStyle(Brand.needsYou)
            Text(why).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ButtonRow {
                if let u = URL(string: url), ReplyLinks.isWebUrl(url) {
                    Button { UIApplication.shared.open(u) } label: { Text("Open in browser") }.buttonStyle(.borderedProminent)
                }
                Button("Try again", action: retry)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 16)
    }
}

/// WKWebView that always zooms: the configuration ignores the page's scale limits, and the page script rewrites
/// viewports that forbid zooming. Links to other apps (mail, tel…) open outside. `keepsSignIns`: the phone's own
/// website data, so what the user signs in to stays signed in. `made` gets the view, to ask the page things.
struct ZoomingWebView: UIViewRepresentable {
    let url: String
    let html: String?
    let preview: Bool
    let app: AppModel
    @Binding var progress: Double
    @Binding var failed: String?
    var keepsSignIns = false
    var made: ((WKWebView) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        if preview { config.setURLSchemeHandler(MacPreviewSchemeHandler(app: app), forURLScheme: PreviewURL.scheme) }
        config.websiteDataStore = keepsSignIns ? .default() : .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.ignoresViewportScaleLimits = true
        config.userContentController.addUserScript(WKUserScript(source: WebZoom.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let v = WKWebView(frame: .zero, configuration: config)
        let page = html == nil && !preview
        v.isOpaque = page
        v.backgroundColor = page ? .white : .clear
        v.scrollView.backgroundColor = page ? .white : .clear
        v.scrollView.minimumZoomScale = 0.25
        v.scrollView.maximumZoomScale = 10
        v.allowsBackForwardNavigationGestures = html == nil && !preview
        v.navigationDelegate = context.coordinator
        context.coordinator.watch(v)
        made?(v)
        if let html {
            v.loadHTMLString(html, baseURL: URL(string: url))
        } else if let u = URL(string: url.hasPrefix("http://") ? "https://" + url.dropFirst(7) : url) {
            v.load(URLRequest(url: u))
        } else {
            failed = "That isn't a link the phone can open."
        }
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {}

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        v.stopLoading()
        coordinator.observation = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: ZoomingWebView
        var observation: NSKeyValueObservation?

        init(_ parent: ZoomingWebView) { self.parent = parent }

        func watch(_ v: WKWebView) {
            observation = v.observe(\.estimatedProgress, options: [.new]) { [weak self] v, _ in
                let p = v.estimatedProgress
                Task { @MainActor in self?.parent.progress = p }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let u = action.request.url, let scheme = u.scheme?.lowercased() else { return .allow }
            if ["http", "https", "about", "data", "blob", PreviewURL.scheme].contains(scheme) { return .allow }
            await UIApplication.shared.open(u)
            return .cancel
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if response.isForMainFrame, parent.html == nil, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                parent.failed = "The site answered \(http.statusCode)."
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.progress = 1
            webView.evaluateJavaScript(WebZoom.script)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { fail(error) }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { fail(error) }

        private func fail(_ error: any Error) {
            let e = error as NSError
            if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
            if e.domain == "WebKitErrorDomain" && e.code == 102 { return }
            if e.domain == NSURLErrorDomain && [NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
                                               NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid].contains(e.code) {
                parent.failed = "Its certificate isn't trusted."
                return
            }
            parent.failed = e.localizedDescription.isEmpty ? "It didn't load." : e.localizedDescription
        }
    }
}

/// Answers `mindwheel-preview://` requests from the Mac with `preview.get`.
@MainActor
final class MacPreviewSchemeHandler: NSObject, WKURLSchemeHandler {
    let app: AppModel
    private var stopped = Set<ObjectIdentifier>()

    init(app: AppModel) { self.app = app }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let (delivery, path) = PreviewURL.parse(url) else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let key = ObjectIdentifier(task)
        Task {
            defer { stopped.remove(key) }
            do {
                let r = try await app.call("preview.get", jsonOf(("delivery", delivery), ("path", path)), timeout: 25)
                guard !stopped.contains(key) else { return }
                let data = r.string("base64").flatMap { Data(base64Encoded: $0) } ?? Data((r.string("text") ?? "").utf8)
                let mime = r.string("mime") ?? "application/octet-stream"
                task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime])!)
                task.didReceive(data)
                task.didFinish()
            } catch {
                guard !stopped.contains(key) else { return }
                task.didFailWithError(error)
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { stopped.insert(ObjectIdentifier(task)) }
}
