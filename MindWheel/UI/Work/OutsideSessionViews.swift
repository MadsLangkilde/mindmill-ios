import MindWheelCore
import SwiftUI

extension AppModel {
    /// Carries a session started outside MindWheel on here (`outside.continue`); `message` goes to it at once. The new
    /// session's id, and a line that says what happened.
    func continueOutside(_ o: OutsideSession, carry: OutsideSession.Carry, message: String? = nil) async throws -> String {
        let r = try await workData("outside.continue", OutsideSession.continueParams(id: o.id, carry: carry, message: message))
        guard let id = OutsideSession.continuedSession(r) else {
            throw RemoteError(ErrorCode.failed, "The Mac didn't say which session carries it on.")
        }
        show(carry == .together
             ? "“\(o.title)” is shared with \(o.originTitle): what's said there shows here, and you can write from either place."
             : "MindWheel takes “\(o.title)” over with a copy of its own; the session in \(o.originTitle) stays as it was.")
        return id
    }

    /// Ignores a session started outside MindWheel, or shows it again (`outside.ignore`).
    func ignoreOutside(_ o: OutsideSession, ignored: Bool) async throws {
        _ = try await workData("outside.ignore", jsonOf(("id", o.id), ("ignored", ignored)))
        show(ignored ? "“\(o.title)” is under Ignored at the bottom of Build sessions; Show Again there brings it back."
                     : "“\(o.title)” shows with its project's sessions again.")
    }
}

/// A session started in a terminal, Claude desktop or another app, in Build's sessions under its scope: where it was
/// started and when it was last written to. Tapping opens it; holding offers to carry it on or ignore it.
struct OutsideSessionRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let session: OutsideSession
    @State private var working = false

    var body: some View {
        Button { navigate(.outsideSession(id: session.id, title: session.title)) } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: session.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(session.caption()).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if working { ProgressView().controlSize(.small) }
            }
            .padding(.vertical, 2)
        }
        .disabled(working)
        .contextMenu {
            Button { navigate(.outsideSession(id: session.id, title: session.title)) } label: { Label("Open", systemImage: "arrow.up.right") }
            Button { carry(.together) } label: { Label("Work on It Together", systemImage: "person.2") }
            Button { carry(.takeOver) } label: { Label("Take It Over", systemImage: "arrow.right.doc.on.clipboard") }
            if session.ignored {
                Button { ignore(false) } label: { Label("Show Again", systemImage: "eye") }
            } else {
                Button { ignore(true) } label: { Label("Ignore", systemImage: "eye.slash") }
            }
        }
    }

    private func carry(_ c: OutsideSession.Carry) {
        working = true
        Task {
            defer { working = false }
            do {
                let id = try await app.continueOutside(session, carry: c)
                navigate(.sessionChat(id: id, title: session.title))
            } catch {
                app.problem(error)
            }
        }
    }

    private func ignore(_ ignored: Bool) {
        working = true
        Task {
            defer { working = false }
            do {
                try await app.ignoreOutside(session, ignored: ignored)
                app.bumpRefresh()
            } catch {
                app.problem(error)
            }
        }
    }
}

/// A session started outside MindWheel: what was said in it (`outside.get`, read only), and the choice to carry it on
/// here (together, or taking it over) or leave it alone. Writing in the box below works on it together and opens it.
struct OutsideSessionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.replaceScreen) private var replaceScreen
    let id: String
    let title: String
    @State private var tick = 0
    @State private var draft = ""
    @State private var working: String?
    @State private var failure: String?
    /// Ignored or shown again here, until the Mac's answer says so too.
    @State private var ignoredHere: Bool?
    @State private var openSteps: Set<String> = []

    var body: some View {
        Loading(key: id, trigger: tick) {
            try await app.workData("outside.get", jsonOf(("id", id)))
        } content: { data, _ in
            content(data)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .reload(on: ["outside.changed"], tick: $tick)
    }

    @ViewBuilder
    private func content(_ data: JSONObject) -> some View {
        let session = data.obj("session").flatMap(OutsideSession.parse) ?? OutsideSession(id: id, title: title)
        let items = OutsideSession.items(data)
        let rows = ChatRows.group(items)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        header(session)
                        Divider()
                        if items.isEmpty {
                            ListEmptyState(text: "Nothing to show from its conversation.", systemImage: "bubble.left")
                        }
                        ForEach(rows) { row in
                            switch row {
                            case .steps(_, let steps):
                                StepsRow(items: steps, running: false, open: Binding(
                                    get: { openSteps.contains(row.id) },
                                    set: { if $0 { openSteps.insert(row.id) } else { openSteps.remove(row.id) } }))
                            case .message(_, let item):
                                MessageRow(item: item)
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .defaultScrollAnchor(.top, for: .alignment)
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
            composer(session)
        }
    }

    private func header(_ o: OutsideSession) -> some View {
        let ignored = ignoredHere ?? o.ignored
        let scope = o.scope.map { s in app.scopes.first { $0.id == s }.map(Scopes.label) ?? s }
        return VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(o.title).font(.headline).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: o.symbol).foregroundStyle(.secondary)
            }
            Text(([o.caption()] + [scope, o.cwd.isEmpty ? nil : o.cwd].compactMap { $0 }).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let warning = o.activeWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Brand.waiting)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 8) {
                Button(working == "together" ? "Sharing…" : "Work on It Together") { carry(o, .together) }
                    .buttonStyle(.borderedProminent)
                Button(working == "takeOver" ? "Taking over…" : "Take It Over") { carry(o, .takeOver) }
                    .buttonStyle(.bordered)
                Button(working == "ignore" ? (ignored ? "Showing…" : "Ignoring…") : (ignored ? "Show Again" : "Ignore")) { ignore(o, !ignored) }
                    .buttonStyle(.bordered)
                if working != nil { ProgressView().controlSize(.small).frame(minHeight: 30) }
            }
            .disabled(working != nil)
            Text(o.togetherText).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(o.takeOverText).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Brand.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func composer(_ o: OutsideSession) -> some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .textFieldStyle(.roundedBorder)
                .accessibilityHint("Sending works on it together and opens it here.")
            Button {
                carry(o, .together, message: draft)
            } label: {
                if working == "send" { ProgressView().controlSize(.small) } else { Text("Send") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(empty || working != nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func carry(_ o: OutsideSession, _ c: OutsideSession.Carry, message: String? = nil) {
        working = message == nil ? c.rawValue : "send"
        failure = nil
        Task {
            defer { working = nil }
            do {
                let session = try await app.continueOutside(o, carry: c, message: message)
                if message != nil { draft = "" }
                replaceScreen(.sessionChat(id: session, title: o.title))
            } catch {
                if !error.isCancellation { failure = error.userMessage }
            }
        }
    }

    private func ignore(_ o: OutsideSession, _ ignored: Bool) {
        working = "ignore"
        failure = nil
        Task {
            defer { working = nil }
            do {
                try await app.ignoreOutside(o, ignored: ignored)
                ignoredHere = ignored
                app.bumpRefresh()
            } catch {
                if !error.isCancellation { failure = error.userMessage }
            }
        }
    }
}
