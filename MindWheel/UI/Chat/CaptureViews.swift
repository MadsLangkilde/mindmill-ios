import MindWheelCore
import SwiftUI
import WebKit

/// A page a reply's ```capture block asks for: opens it in the app, where the user can sign in and share it.
struct CaptureButton: View {
    let session: String
    let url: String
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label("Open and share with MindWheel", systemImage: "globe")
                    .font(.subheadline.weight(.medium))
                Text(verbatim: url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .accessibilityHint("Opens the page in the app; share it with MindWheel once it shows what you want")
        .fullScreenCover(isPresented: $open) { CaptureScreen(session: session, url: url) }
    }
}

/// A capture block's pages where they can't be shared from (outside a session's chat): plain links.
struct CaptureLinks: View {
    let urls: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(urls, id: \.self) { u in
                if let link = URL(string: u) {
                    Link(destination: link) { Text(verbatim: u).font(.footnote).multilineTextAlignment(.leading) }
                } else {
                    Text(verbatim: u).font(.footnote)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private final class WebHandle {
    weak var view: WKWebView?
}

/// The page in the app's own browser, keeping sign-ins, with Share with MindWheel below it: the page's title and
/// visible text go to the session (`session.capture`), and the screen closes back to the session.
struct CaptureScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let session: String
    let url: String
    @State private var attempt = 0
    @State private var web = WebHandle()
    @State private var sharing = false
    @State private var failed: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZoomingWebPage(url: url, html: nil, attempt: $attempt, keepsSignIns: true, made: { [web] in web.view = $0 })
                VStack(alignment: .leading, spacing: 8) {
                    if let failed {
                        Label(failed, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Brand.needsYou)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Sign in if the page asks. Share it when it shows what you want: MindWheel gets the text on the page.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: share) {
                        HStack(spacing: 8) {
                            if sharing { ProgressView().controlSize(.small) }
                            Label(sharing ? "Sharing…" : "Share with MindWheel", systemImage: "square.and.arrow.up")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(sharing)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
            .navigationTitle(ReplyLinks.site(url) ?? "Page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { attempt += 1 } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Reload")
                }
            }
        }
    }

    private func share() {
        guard let v = web.view else { return }
        sharing = true
        failed = nil
        Task {
            defer { sharing = false }
            do {
                let json: String = try await withCheckedThrowingContinuation { c in
                    v.evaluateJavaScript(PageShare.script) { r, e in
                        if let e { c.resume(throwing: e) } else { c.resume(returning: r as? String ?? "") }
                    }
                }
                guard let page = PageShare.of(json, url: v.url?.absoluteString ?? url) else {
                    failed = "The page has no text to share yet. Wait for it to load, or sign in first."
                    return
                }
                _ = try await app.call("session.capture", page.params(session: session))
                dismiss()
            } catch let e as RemoteError where e.isUnknownMethod {
                app.problem(PageShare.macTooOld)
                dismiss()
            } catch {
                if error.isCancellation { return }
                failed = "Not shared: \(error.userMessage)"
            }
        }
    }
}
