import MindmillCore
import SwiftUI
import UIKit

/// A link waiting for the user to say where it opens.
struct PendingLink: Identifiable, Equatable {
    let id = UUID()
    let url: String
    let inApp: Route

    static func == (a: PendingLink, b: PendingLink) -> Bool { a.id == b.id }
}

enum LinkOpener {
    /// Opens `url` outside the app, in whatever the phone opens links with; says so when nothing can.
    @MainActor
    static func openOutside(_ url: String, _ app: AppModel) {
        guard let u = URL(string: url) else { return app.done("That link can't be opened.", error: true) }
        UIApplication.shared.open(u) { ok in
            if !ok { Task { @MainActor in app.done("No app on the phone opens this link.", error: true) } }
        }
    }

    /// Opens a link from a reply where the user wants links: in the app (`inApp`) or in the browser, asking each time
    /// until they tick "Always do this" (Connection › Open links changes it again).
    @MainActor
    static func open(_ url: String, inApp: Route, app: AppModel, navigate: (Route) -> Void, ask: (PendingLink) -> Void) {
        switch OpenLinks.of(app.settings.linkOpening) {
        case .ask: ask(PendingLink(url: url, inApp: inApp))
        case .app: navigate(inApp)
        case .browser: openOutside(url, app)
        }
    }
}

/// "Open in the app or in the browser?", with "Always do this".
struct OpenWhereSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let link: PendingLink
    let navigate: (Route) -> Void
    @State private var always = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let site = ReplyLinks.site(link.url) {
                        Text(site).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button { pick(.app) } label: { Text("In the app").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                    Button { pick(.browser) } label: { Text("In Safari").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    Toggle("Always do this", isOn: $always)
                    Text("Change it later under Connection, in Open links.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .navigationTitle("Open in the app or in the browser?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ place: OpenLinks) {
        if always {
            app.updateSettings { $0.linkOpening = place.rawValue }
            app.done("Links open \(place == .app ? "in the app" : "in Safari") from now on. Change it under Connection.")
        }
        dismiss()
        if place == .browser { LinkOpener.openOutside(link.url, app) } else { navigate(link.inApp) }
    }
}

/// Taps on links in a reply: a link the reply's viewer can show opens where the user wants links (the viewer on its
/// slide, or the browser); any other web link opens in the in-app browser or outside the same way; other links
/// (mail, phone) open outside.
private struct OpensLinks: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let session: String?
    let reply: Int?
    let text: String?
    @State private var asking: PendingLink?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                let s = url.absoluteString
                guard ReplyLinks.isWebUrl(s) else { return .systemAction }
                if let text, !ReplyLinks.of(text).links.contains(where: { $0.url == s }) {
                    LinkOpener.openOutside(s, app)
                    return .handled
                }
                LinkOpener.open(s, inApp: inApp(s), app: app, navigate: navigate) { asking = $0 }
                return .handled
            })
            .sheet(item: $asking) { OpenWhereSheet(link: $0, navigate: navigate) }
    }

    private func inApp(_ url: String) -> Route {
        if let session, let reply {
            if let text {
                if let at = ReplyLinks.of(text).links.firstIndex(where: { $0.url == url }) {
                    return .linkViewer(session: session, reply: reply, start: at)
                }
            } else {
                LinkViewerStart.ask(session: session, reply: reply, url: url)
                return .linkViewer(session: session, reply: reply, start: 0)
            }
        }
        return .web(title: ReplyLinks.site(url) ?? "Link", url: url, preview: false)
    }
}

/// The link a tap in a reply asked the viewer to start on, when the tap didn't know the reply's text: the viewer
/// starts on that link's slide, or shows the page alone when the reply's links don't have it.
@MainActor
enum LinkViewerStart {
    private static var wanted: [String: String] = [:]

    static func ask(session: String, reply: Int, url: String) { wanted["\(session)#\(reply)"] = url }

    static func take(session: String, reply: Int) -> String? { wanted.removeValue(forKey: "\(session)#\(reply)") }
}

extension View {
    /// Links tapped in a reply open as the user chose (ask, in the app, or in the browser). With the reply's `text`,
    /// a link it has opens on its slide in the viewer.
    func opensLinks(session: String?, reply: Int?, text: String? = nil) -> some View {
        modifier(OpensLinks(session: session, reply: reply, text: text))
    }
}

/// Connection › Links: where a link in a reply opens.
struct LinksSettingSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let current = OpenLinks.of(app.settings.linkOpening)
        Section("Links") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Open links in replies")
                FlowLayout {
                    ForEach(OpenLinks.allCases, id: \.self) { o in
                        let title = o == .browser ? "In Safari" : o.title
                        if o == current {
                            Button { } label: { Label(title, systemImage: "checkmark") }.buttonStyle(.borderedProminent)
                        } else {
                            Button(title) { app.updateSettings { $0.linkOpening = o.rawValue } }.buttonStyle(.bordered)
                        }
                    }
                }
                .labelStyle(.titleAndIcon)
                Text(explanation(current)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }

    private func explanation(_ o: OpenLinks) -> String {
        switch o {
        case .ask: return "Each time, you choose the app's viewer or Safari."
        case .app: return "In the app's viewer, with Safari one tap away at the top."
        case .browser: return "Straight in Safari, the phone's default browser."
        }
    }
}
