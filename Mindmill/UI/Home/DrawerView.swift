import MindmillCore
import SwiftUI

/// The app's navigation: Plan | Build, the mode's places as the Mac's sidebar has them, New session, the mode's
/// sessions (those that need you first), the brain's usage, then the project and the Mac.
struct DrawerContent: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    let visible: Bool
    let close: () -> Void
    @State private var sessions: [SessionInfo]?
    @State private var loadError: String?
    @State private var inbox: Int?
    @State private var tick = 0

    private var mode: Mode { navigator.state.mode }
    private var kb: Set<String> { Set(app.connection.lastHello?.sections ?? []) }
    private var hasInbox: Bool { app.structure.sections(.plan).contains { $0.id == "inbox" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    BrandMark(size: 28)
                    Text("Mindmill").font(.title2.weight(.semibold))
                }
                .padding(.leading, 12)
                .padding(.vertical, 6)
                ModeSwitch(mode: mode, badges: Dictionary(uniqueKeysWithValues: Mode.allCases.map {
                    ($0, DrawerModel.modeBadge(app.structure.sections($0), mode: $0, inbox: knownInbox))
                })) { navigator.switchMode($0) }
                .padding(.bottom, 6)
                places
                Divider().padding(.vertical, 8).padding(.horizontal, 12)
                DrawerRow(title: "New session", symbol: "plus", selected: isNewSessionOnTop) {
                    navigator.openFromDrawer(navigator.state.top.newSessionFrom(mode: mode, ask: false))
                    close()
                }
                HStack {
                    Text("\(mode.title) sessions").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("All") {
                        navigator.select(.sessions(space: mode.rawValue, filter: nil))
                        close()
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 2)
                sessionRows
                if let u = app.usage {
                    Divider().padding(.vertical, 8).padding(.horizontal, 12)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(u.brain) usage").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                        UsageSummary(usage: u)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                Divider().padding(.vertical, 8).padding(.horizontal, 12)
                ScopePicker { go($0) }
                MacPicker { go($0) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
        }
        .task(id: "\(app.currentScope ?? "")#\(mode.rawValue)#\(tick)#\(app.refresh)#\(visible)") { await load() }
        .reload(on: ["session.changed", "index.changed"], tick: $tick, every: 1)
        .task(id: app.connection.lastHello?.name) { await MeetingNotesAvailability.shared.probe(app) }
    }

    private var isNewSessionOnTop: Bool {
        if case .newSession = navigator.state.top { return true }
        return false
    }

    private func go(_ r: Route) {
        navigator.go(r)
        close()
    }

    @ViewBuilder private var places: some View {
        let sections = app.structure.sections(mode)
        let list = DrawerModel.destinations(sections, meetingNotes: MeetingNotesAvailability.shared.supported(app) == true)
        ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
            if let g = s.group, g != (i > 0 ? list[i - 1].group : nil) {
                Text(g).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.leading, 16).padding(.top, 14).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            let route = s.id == "more" ? Route.more : s.route(mode: mode, kbSections: kb)
            let badge = DrawerModel.badge(s, mode: mode, inbox: knownInbox)
            DrawerRow(title: s.title, symbol: s.id == "more" ? "ellipsis" : sectionSymbol(s), badge: badge,
                      selected: navigator.state.place.root == route && !navigator.state.canGoUp) {
                navigator.select(route)
                close()
            }
        }
    }

    private var sessionsKey: String { "drawer.sessions|\(app.currentScope ?? "")" }
    private var inboxKey: String { "drawer.inbox|\(app.currentScope ?? "")" }
    /// What the drawer loaded last: it opens with that at once and loads again behind it.
    private var knownSessions: [SessionInfo]? { sessions ?? app.lastLoaded[sessionsKey] as? [SessionInfo] }
    private var knownInbox: Int? { inbox ?? app.lastLoaded[inboxKey] as? Int }

    @ViewBuilder private var sessionRows: some View {
        let sessions = knownSessions
        let shown = DrawerModel.sessions(sessions ?? [], mode: mode)
        if sessions == nil, let loadError {
            Text(loadError).font(.footnote).foregroundStyle(Brand.needsYou).padding(.horizontal, 16).padding(.top, 4)
        } else if sessions == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading sessions…").font(.footnote)
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        } else if shown.isEmpty {
            Text("No \(mode.title) sessions yet.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 4)
        }
        ForEach(shown) { s in
            DrawerSessionRow(session: s, open: isOpen(s)) {
                navigator.openFromDrawer(openRoute(s))
                close()
            }
        }
    }

    private func isOpen(_ s: SessionInfo) -> Bool {
        if case .sessionChat(let id, _) = navigator.state.top { return id == s.id }
        return false
    }

    private func openRoute(_ s: SessionInfo) -> Route {
        guard s.isLink else { return .sessionChat(id: s.id, title: s.title) }
        switch s.linkScreen {
        case "meeting": return .meetingDetail(id: s.linkId ?? "", title: s.title)
        case "goals": return .goals
        default: return .newSession(space: "plan")
        }
    }

    private func load() async {
        do {
            let r = try await app.call("sessions.list", jsonOf(("scope", app.currentScope)))
            let list = r.objects("sessions").map(SessionInfo.parse)
            app.lastLoaded[sessionsKey] = list
            sessions = list
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.userMessage
        }
        if hasInbox, mode == .plan || inbox == nil {
            if let r = try? await app.call("entries.list", jsonOf(("scope", app.currentScope), ("section", "inbox"), ("limit", 200))) {
                inbox = r.objects("entries").count
                app.lastLoaded[inboxKey] = inbox
            }
        } else if !hasInbox {
            inbox = nil
            app.lastLoaded[inboxKey] = nil
        }
    }
}

/// The windmill mark: navy on the icon's cream.
struct BrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: "fanblades.fill")
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(Brand.navy)
            .frame(width: size, height: size)
            .background(Color(red: 0xF6 / 255, green: 0xE9 / 255, blue: 0xD8 / 255), in: Circle())
            .accessibilityHidden(true)
    }
}

/// One place in the drawer: its icon, its title, and an orange count of what waits there.
struct DrawerRow: View {
    let title: String
    let symbol: String
    var badge = 0
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                AttentionBadge(count: badge)
            }
            .foregroundStyle(selected ? Brand.navy : .primary)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(selected ? Brand.navy.opacity(0.14) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? "\(title), \(DrawerModel.badgeText(badge)) waiting for you" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A session in the drawer: its title (two lines at most) and what it is doing.
struct DrawerSessionRow: View {
    let session: SessionInfo
    let open: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Group {
                    if session.needsYou {
                        Circle().fill(Brand.needsYou).frame(width: 10, height: 10)
                    } else if session.busy || session.state == "working" {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "bubble.left").imageScale(.small)
                    }
                }
                .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if session.incognito { Image(systemName: "eye.slash").imageScale(.small).accessibilityLabel("Incognito") }
                        Text(session.title)
                            .font(.subheadline.weight(session.needsYou ? .semibold : .regular))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    let status = DrawerModel.status(session)
                    if !status.isEmpty {
                        Text(status).font(.caption).lineLimit(2).foregroundStyle(session.needsYou ? Brand.needsYou : .secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(open ? Brand.navy : .primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .background(open ? Brand.navy.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session.title + (session.needsYou ? ", needs you" : ""))
    }
}

/// Plan | Build at the top of the drawer, as at the top of the Mac's window; the other mode with its rows' badges
/// together.
struct ModeSwitch: View {
    let mode: Mode
    let badges: [Mode: Int]
    let pick: (Mode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Mode.allCases, id: \.self) { m in
                let on = m == mode
                let n = on ? 0 : badges[m] ?? 0
                Button { pick(m) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: m == .plan ? "map" : "chevron.left.forwardslash.chevron.right").imageScale(.small)
                        Text(m.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        AttentionBadge(count: n)
                    }
                    .foregroundStyle(on ? Color.white : .secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(on ? Brand.navy : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title + (n > 0 ? ", \(n) need you" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.secondary.opacity(0.12), in: Capsule())
        .padding(.horizontal, 4)
        .animation(.easeInOut(duration: 0.2), value: mode)
    }
}

/// Each limit window's title, how full it is, and when it resets; then when that was reported.
struct UsageSummary: View {
    let usage: Usage

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if usage.windows.isEmpty {
                Text("Nothing reported yet: it shows after \(usage.brain)'s next turn in any session.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(usage.windows) { w in
                    let tone = w.nearlyFull ? Brand.waiting : Brand.navy
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(w.title).font(.subheadline)
                            Spacer()
                            Text(w.percent.map { "\($0)%" } ?? "–").font(.subheadline.weight(.semibold)).foregroundStyle(w.nearlyFull ? tone : .primary)
                        }
                        ProgressView(value: Double(min(max(w.percent ?? 0, 0), 100)), total: 100).tint(tone)
                        if let r = w.resetsAt {
                            Text("Resets \(TimeText.at(r))").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if let c = usage.checked {
                    Text("As reported at \(TimeText.at(c)).").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A row in the drawer that opens a menu: the current project or Mac. Its text wraps rather than being cut off.
private struct PickerRowLabel: View {
    let symbol: String
    let heading: String
    let value: String
    var detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(heading).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// The phone's own project and scope on this Mac, by project with the project-wide scope first. With "Switch the Mac
/// too" a pick also makes it the Mac's current one.
struct ScopePicker: View {
    @Environment(AppModel.self) private var app
    let go: (Route) -> Void

    var body: some View {
        let scopes = app.scopes
        if !scopes.isEmpty || app.currentScope != nil {
            let label = scopes.first { $0.id == app.currentScope }.map(Scopes.label) ?? app.currentScope ?? "Pick a project"
            Menu {
                if scopes.isEmpty { Text("The projects show once the Mac is connected.") }
                ForEach(Scopes.grouped(scopes)) { g in
                    Section(g.title ?? "") {
                        ForEach(g.scopes) { s in
                            Button {
                                app.setScope(s.id, alsoOnMac: app.settings.alsoSwitchMac)
                            } label: {
                                let notes = [s.wide && g.title != nil ? "Whole project" : nil,
                                             s.id == app.connection.lastHello?.scope ? "Current on the Mac" : nil].compactMap { $0 }
                                if s.id == app.currentScope { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                                if !notes.isEmpty { Text(notes.joined(separator: " · ")) }
                            }
                        }
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { app.settings.alsoSwitchMac }, set: { v in app.updateSettings { $0.alsoSwitchMac = v } })) {
                        Text("Switch the Mac too")
                        Text("Picking a project here also makes it the Mac's current one.")
                    }
                    if let id = app.currentScope, app.connection.lastHello != nil, id != app.connection.lastHello?.scope {
                        Button { app.setScope(id, alsoOnMac: true) } label: {
                            Label("Make \(app.currentScopeTitle) current on the Mac", systemImage: "laptopcomputer")
                        }
                    }
                    Button { go(.projects) } label: { Label("Manage projects…", systemImage: "gearshape") }
                    if let i = app.connection.lastHello?.instance {
                        Button { go(.instances) } label: {
                            Label("Instances…", systemImage: "square.stack.3d.up")
                            Text("Open: \(i.name)")
                        }
                    }
                }
            } label: {
                PickerRowLabel(symbol: "folder", heading: "Project", value: label)
            }
            .accessibilityLabel("Project: \(label). Change project")
        }
    }
}

/// The Mac the phone talks to and its connection; the menu switches Macs, pairs another or manages them.
struct MacPicker: View {
    @Environment(AppModel.self) private var app
    let go: (Route) -> Void

    var body: some View {
        let pairings = app.connection.pairings
        if let active = pairings.active {
            let status = MacStatus.text(active, isActive: true, app.connection.state)
            if pairings.macs.count < 2 {
                Button { go(.connection) } label: { PickerRowLabel(symbol: "laptopcomputer", heading: "Mac", value: active.macName, detail: status) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mac: \(active.macName), \(status). Switch Mac")
            } else {
                Menu {
                    Section("Your Macs") {
                        ForEach(pairings.macs) { mac in
                            let on = pairings.isActive(mac)
                            Button { app.switchMac(mac.fingerprint) } label: {
                                if on { Label(mac.macName, systemImage: "checkmark") } else { Text(mac.macName) }
                                Text(MacStatus.text(mac, isActive: on, app.connection.state))
                            }
                        }
                    }
                    Section {
                        Button { go(.pairMac) } label: { Label("Pair another Mac…", systemImage: "plus") }
                        Button { go(.connection) } label: { Label("Manage Macs…", systemImage: "gearshape") }
                    }
                } label: {
                    PickerRowLabel(symbol: "laptopcomputer", heading: "Mac", value: active.macName, detail: status)
                }
                .accessibilityLabel("Mac: \(active.macName), \(status). Switch Mac")
            }
        }
    }
}

enum MacStatus {
    static func text(_ mac: StoredPairing, isActive: Bool, _ state: ConnectionState) -> String {
        guard isActive else { return mac.lastHost.map { "Paired · last reached at \($0)" } ?? "Paired" }
        switch state {
        case .connected(_, let host, _): return "Connected at \(host)"
        case .connecting: return "Connecting…"
        case .reconnecting: return "Reconnecting…"
        case .unreachable: return "Can't reach it right now"
        case .unauthorized: return "Needs pairing again"
        case .macClosed: return "Mindmill is closed there"
        default: return "Not connected"
        }
    }
}
