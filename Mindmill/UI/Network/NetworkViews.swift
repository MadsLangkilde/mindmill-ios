import MindmillCore
import SwiftUI

private func guestStatus(_ s: GuestState?) -> ItemStatus {
    switch s {
    case .admitted?: return .running
    case .connecting?, .pending?, .denied?, .failed?: return .needsYou
    default: return .idle
    }
}

private func guestChip(_ s: GuestState?) -> String {
    switch s {
    case .admitted?: return "Connected"
    case .pending?: return "Waiting"
    default: return "Off"
    }
}

/// While shown and connected: asks the Mac every minute for the Mindmills on its network and tailnet.
private struct LookViaMac: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.task(id: app.connection.state.isConnected) {
            while app.connection.state.isConnected && !Task.isCancelled {
                await app.lookForMindmillsViaMac()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }
}

// MARK: Other people's Mindmills (as a guest)

/// Every Mindmill announced on this network, for Home: the phone's own Macs (marked, with a switch), the ones joined
/// before, and new ones to join or, when it's the user's own unpaired Mac, to pair. Nothing shows while none is found.
struct NearbyMindmillsSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate

    var body: some View {
        let guests = app.guests
        let pairings = app.connection.pairings
        let list = NearbyMindmill.of(guests.found, paired: Set(pairings.macs.map(\.fingerprint)), active: pairings.active?.fingerprint,
                                     joined: Set(guests.saved.map(\.id)))
        Group {
            if !list.isEmpty {
                Section("On this network") {
                    ForEach(list) { n in row(n, pairings: pairings) }
                }
            }
        }
        .modifier(LookViaMac())
        .onAppear { app.guestsShown() }
    }

    @ViewBuilder private func row(_ n: NearbyMindmill, pairings: Pairings) -> some View {
        let l = n.link
        let mac = pairings.macs.first { $0.fingerprint.lowercased() == l.fingerprint }
        let st = app.guests.connection(id: l.id)?.state
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mac?.macName ?? l.name).font(.body.weight(.medium))
                    Text(subtitle(n, st)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                switch n.kind {
                case .activeMac: StatusChip(text: "Yours", status: .running)
                case .joined: StatusChip(text: guestChip(st), status: guestStatus(st))
                default: EmptyView()
                }
            }
            switch n.kind {
            case .ownMac:
                ButtonRow { Button("Switch to it") { app.switchMac(l.fingerprint) } }
            case .new:
                ButtonRow {
                    if l.takesOthers { Button("Join") { open(l, st) }.buttonStyle(.borderedProminent) }
                    Button("It's my Mac: pair") { navigate(.pairFound(name: l.name, hosts: l.hosts, port: l.port, fingerprint: l.fingerprint)) }
                }
            default: EmptyView()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            switch n.kind {
            case .joined: open(l, st)
            case .new where l.takesOthers: open(l, st)
            default: break
            }
        }
    }

    private func subtitle(_ n: NearbyMindmill, _ st: GuestState?) -> String {
        let l = n.link
        switch n.kind {
        case .activeMac: return "Your Mac · this phone uses it"
        case .ownMac: return "Your Mac · paired"
        case .joined: return [l.owner.isEmpty ? nil : "\(l.owner)'s", st?.title ?? "Not connected"].compactMap { $0 }.joined(separator: " · ")
        case .new: return [l.owner.isEmpty ? nil : "\(l.owner)'s Mindmill", joiningText(l.joining)].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private func open(_ l: MindmillLink, _ st: GuestState?) {
        if st == nil || st == .idle { app.guests.connect(l) }
        navigate(.guestMindmill(id: l.id))
    }
}

/// A spinner for the first seconds of looking; only then `empty`, if still nothing.
private struct SearchingThenEmpty: View {
    let empty: String
    @State private var waited = false

    var body: some View {
        Group {
            if waited {
                ListEmptyState(text: empty, systemImage: "desktopcomputer")
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking on Wi-Fi and Tailscale…").foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            waited = true
        }
    }
}

/// Mindmills nearby and joined before, joining one by an invite link, and the name others see.
struct OtherMindmillsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    var invite: String?
    @State private var name = ""
    @State private var email = ""
    @State private var link = ""
    @State private var problem: String?
    @State private var loaded = false
    @State private var savedName = ""
    @State private var savedEmail = ""

    var body: some View {
        let guests = app.guests
        let all = guests.all()
        List {
            Section {
                TextField("Your name", text: $name).textContentType(.name)
                TextField("Your email", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                ButtonRow {
                    Button("Save") {
                        savedName = name.trimmingCharacters(in: .whitespaces)
                        savedEmail = email.trimmingCharacters(in: .whitespaces).lowercased()
                        guests.store.personName = savedName
                        guests.store.personEmail = savedEmail
                        app.done("Saved.")
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces) == savedName && email.trimmingCharacters(in: .whitespaces).lowercased() == savedEmail)
                }
                if let w = app.personWords {
                    Text("Your key: \(w)").font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("You")
            } footer: {
                Text("Other people's Mindmills see this name when you join them. No account is involved: the phone made a key of its own.")
            }
            Section("Mindmills") {
                if all.isEmpty {
                    SearchingThenEmpty(empty: "None found yet. Mindmills on the same Wi-Fi or your Tailscale show here when their owners share them; or open an invite link.")
                }
                ForEach(all) { l in mindmillRow(l, nearbyOnly: !guests.isSaved(l.id)) }
            }
            Section("Invite link") {
                TextField("mindmill://join?…", text: $link, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: link) { _, _ in problem = nil }
                if let problem { Text(problem).foregroundStyle(Brand.needsYou).font(.footnote) }
                ButtonRow {
                    Button("Connect") {
                        if let l = guests.openInvite(link) { navigate(.guestMindmill(id: l.id)) } else {
                            problem = "That isn't a Mindmill invite link. It starts with mindmill://join."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle("Other Mindmills")
        .modifier(LookViaMac())
        .onAppear {
            app.guestsShown()
            guard !loaded else { return }
            loaded = true
            savedName = guests.store.personName
            savedEmail = guests.store.personEmail
            name = savedName
            email = savedEmail
        }
        .task(id: invite) {
            if let invite, let l = guests.openInvite(invite) { navigate(.guestMindmill(id: l.id)) }
        }
    }

    private func mindmillRow(_ l: MindmillLink, nearbyOnly: Bool) -> some View {
        let st = app.guests.connection(id: l.id)?.state
        let status: String = {
            if let st { return st.title }
            return nearbyOnly ? (["Nearby", joiningText(l.joining)].compactMap { $0 }.joined(separator: ", ")) : "Not connected"
        }()
        return Button {
            if st == nil || st == .idle { app.guests.connect(l) }
            navigate(.guestMindmill(id: l.id))
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text([l.owner.isEmpty ? nil : l.owner, status].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                StatusChip(text: guestChip(st), status: guestStatus(st))
            }
        }
    }
}

/// Someone else's Mindmill: whose it is, the connection, and the factories it shares with you.
struct GuestMindmillView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.dismiss) private var dismiss
    let id: String

    var body: some View {
        Group {
            if let c = app.guests.connection(id: id) {
                connected(c)
            } else {
                List {
                    if let link = app.guests.all().first(where: { $0.id == id }) {
                        Text("\(link.owner.isEmpty ? "Someone" : link.owner)'s Mindmill on \(link.name). Not yours.")
                        ButtonRow { Button("Connect") { app.guests.connect(link) }.buttonStyle(.borderedProminent) }
                    } else {
                        ListEmptyState(text: "That Mindmill is gone.", systemImage: "desktopcomputer")
                    }
                }
            }
        }
        .navigationTitle("Mindmill")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func connected(_ c: GuestConnection) -> some View {
        let link = c.link
        let owner = c.welcome.flatMap { $0.ownerName.isEmpty ? nil : $0.ownerName } ?? (link.owner.isEmpty ? nil : link.owner)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(link.name).font(.title2.weight(.semibold))
                    Text(c.welcome?.youAreOwner == true ? "\(owner ?? "Its owner") marked you as the owner: you may do everything"
                                                       : "\(owner.map { "\($0)'s" } ?? "Someone else's") Mindmill · not yours")
                        .foregroundStyle(.secondary)
                    StatusChip(text: c.state.title, status: guestStatus(c.state))
                    if let w = c.welcome?.ownerWords, !w.isEmpty {
                        Text("Their key: \(w)").font(.footnote).foregroundStyle(.secondary)
                    }
                    ButtonRow {
                        if c.state.isLive {
                            Button("Disconnect") { c.disconnect() }
                        } else {
                            Button("Connect") { app.guests.connect(link) }.buttonStyle(.borderedProminent)
                        }
                        if app.guests.isSaved(id) {
                            Button("Forget", role: .destructive) {
                                app.guests.forget(id)
                                dismiss()
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            if c.state == .admitted {
                Section("Shared with you") {
                    if c.factories.isEmpty {
                        ListEmptyState(text: "Nothing shared with you yet.", systemImage: "lock")
                    }
                    ForEach(c.factories) { f in
                        Button { navigate(.guestFactory(mindmill: id, factory: f.id, name: f.name)) } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "gearshape.2").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text("\(f.statusTitle) · you: \(f.role)").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if f.may(.answer) { NeedsYouBadge(count: f.questions.count) }
                            }
                        }
                    }
                }
            }
        }
        .refreshable { await c.refresh() }
    }
}

private let factoryControls: Set<String> = ["factory.start", "factory.pause", "factory.resume", "factory.stop"]

private func pendingText(_ action: String) -> String {
    switch action {
    case "factory.start": return "Starting…"
    case "factory.pause": return "Pausing…"
    case "factory.resume": return "Resuming…"
    case "factory.stop": return "Stopping…"
    default: return "Working…"
    }
}

/// A factory on someone else's Mindmill: who runs it, its questions and board, and only the controls the owner allows.
struct GuestFactoryView: View {
    @Environment(AppModel.self) private var app
    let mindmill: String
    let factory: String
    let name: String
    @State private var board: SharedBoard?
    @State private var boardError: String?
    @State private var problem: String?
    @State private var pending: String?

    var body: some View {
        Group {
            if let c = app.guests.connection(id: mindmill), let f = c.factory(factory) {
                content(c, f)
            } else {
                List {
                    ListEmptyState(text: "Not shared with you now: the factory is gone, its owner stopped sharing it, or you aren't connected.",
                                   systemImage: "lock")
                }
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(mindmill)/\(factory)") {
            while !Task.isCancelled {
                await loadBoard()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private func content(_ c: GuestConnection, _ f: SharedFactory) -> some View {
        let owner = c.welcome.flatMap { $0.ownerName.isEmpty ? nil : $0.ownerName } ?? (c.link.owner.isEmpty ? "someone else" : c.link.owner)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Runs on \(c.link.name) · \(owner)'s · you're \(c.welcome?.youAreOwner == true ? "the owner" : f.role)")
                        .foregroundStyle(.secondary)
                    StatusChip(text: f.statusTitle, status: f.running ? .running : .idle)
                    if f.may(.control) { controls(c, f) }
                    if let problem { Text(problem).foregroundStyle(Brand.needsYou).font(.footnote) }
                }
                .padding(.vertical, 4)
            }
            if !f.questions.isEmpty {
                Section("Questions · \(f.questions.count)") {
                    ForEach(f.questions) { q in
                        VStack(alignment: .leading, spacing: 6) {
                            if let n = q.workItem { Text(verbatim: "#\(n)").font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                            Text(q.text)
                            if f.may(.answer) {
                                ButtonRow {
                                    ForEach(q.options, id: \.self) { o in
                                        Button(o.replacingOccurrences(of: " (Recommended)", with: "")) {
                                            run(c, "factory.answer", jsonOf(("question", q.id), ("answer", o)))
                                        }
                                    }
                                    Button("Let it decide") { run(c, "factory.question.skip", jsonOf(("question", q.id))) }.buttonStyle(.borderless)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            if !f.may(.view) {
                Section { Text("You may only see that this factory exists.") }
            } else if let board {
                if !board.summary.isEmpty { Section { Text(board.summary) } }
                ForEach(board.lanes) { lane in
                    Section {
                        if lane.cards.isEmpty { Text(lane.empty).foregroundStyle(.secondary) }
                        ForEach(lane.cards) { card in cardRow(card) }
                        if lane.more > 0 { Text("and \(lane.more) more").font(.footnote).foregroundStyle(.secondary) }
                    } header: {
                        HStack { Text(lane.title); Text(verbatim: "\(lane.count)").foregroundStyle(.secondary) }
                    } footer: {
                        if !lane.caption.isEmpty { Text(lane.caption) }
                    }
                }
            } else if let boardError {
                ErrorRetry(message: boardError) { Task { await loadBoard() } }
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .refreshable {
            await c.refresh()
            await loadBoard()
        }
    }

    @ViewBuilder private func controls(_ c: GuestConnection, _ f: SharedFactory) -> some View {
        if f.status == "windingDown" && pending == nil {
            Text("Finishing the steps it's on, then it stops. Keep it running, or stop it now.").font(.footnote).foregroundStyle(.secondary)
        }
        if let pending {
            HStack { ProgressView(); Text(pendingText(pending)).foregroundStyle(.secondary) }
        } else {
            let key = jsonOf(("factory", f.id))
            ButtonRow {
                switch f.status {
                case "running":
                    Button("Pause") { run(c, "factory.pause", key) }
                    Button("Stop") { run(c, "factory.stop", key) }
                case "paused":
                    Button("Resume") { run(c, "factory.resume", key) }.buttonStyle(.borderedProminent)
                    Button("Stop") { run(c, "factory.stop", key) }
                case "windingDown":
                    Button("Keep Running") { run(c, "factory.start", key) }.buttonStyle(.borderedProminent)
                    Button("Stop Now") { run(c, "factory.stop", key) }
                default:
                    Button("Start") { run(c, "factory.start", key) }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func cardRow(_ card: SharedBoard.Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: card.bug ? "ladybug" : "doc.text").foregroundStyle(card.bug ? Brand.needsYou : Brand.accent).imageScale(.small)
                Text(verbatim: "#\(card.workItem)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if card.busy { StatusChip(text: "Working", status: .running) }
            }
            Text(card.title).font(.body.weight(.medium))
            if let line = card.line {
                Text(line).font(.footnote).foregroundStyle(card.needsYou ? Brand.needsYou : .secondary)
            }
            if let landing = card.landing { FlowLayout { Chip(text: landing) } }
        }
        .padding(.vertical, 2)
    }

    private func loadBoard() async {
        guard let c = app.guests.connection(id: mindmill), let f = c.factory(factory), f.may(.view) else { return }
        do {
            board = SharedBoard.parse(try await c.run("factory.board", jsonOf(("factory", factory))).data)
            boardError = nil
        } catch {
            if board == nil { boardError = error.userMessage }
        }
    }

    private func run(_ c: GuestConnection, _ action: String, _ params: JSONObject) {
        problem = nil
        if factoryControls.contains(action) { pending = action }
        Task {
            do {
                try await c.run(action, params)
                app.done("Done.")
            } catch {
                problem = error.userMessage
            }
            pending = nil
            await loadBoard()
        }
    }
}

// MARK: The phone's own Mac: who may join, people, sharing

/// On the phone's Mac: who may connect from their own Mindmill, people waiting to join, and the people it knows.
struct NetworkView: View {
    @Environment(AppModel.self) private var app
    @State private var tick = 0

    var body: some View {
        Loading(key: "\(tick)") {
            NetworkInfo.parse(try await app.call("network.get"))
        } content: { n, reload in
            List {
                Section {
                    Picker("Who may connect", selection: Binding(get: { n.joining }, set: { v in act("network.save", jsonOf(("joining", v)), reload) })) {
                        ForEach(n.joiningChoices, id: \.id) { c in Text(c.title).tag(c.id) }
                        if !n.joiningChoices.contains(where: { $0.id == n.joining }) { Text(n.joining).tag(n.joining) }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("Other people's Mindmills")
                } footer: {
                    Text("Your phones always have full access. Others only get what you share with them, factory by factory. Your key: \(n.ownerWords)")
                }
                if !n.requests.isEmpty {
                    Section("Waiting to join") {
                        ForEach(n.requests) { r in request(r, reload) }
                    }
                }
                Section("People") {
                    if n.people.isEmpty { ListEmptyState(text: "Nobody has joined yet.", systemImage: "person.2") }
                    ForEach(n.people) { p in person(p, reload) }
                }
            }
        }
        .navigationTitle("Network and sharing")
        .task { for await (name, _) in app.events.stream() where name == "network.changed" { tick += 1 } }
    }

    private func request(_ r: NetworkInfo.Request, _ reload: @escaping () async -> Void) -> some View {
        let line = [r.email, r.device.isEmpty ? "" : "from \(r.device)"].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(r.name.isEmpty ? "Someone" : r.name) wants to join").font(.headline)
            if !line.isEmpty { Text(line).foregroundStyle(.secondary) }
            Text("Their key: \(r.words)\(r.waiting ? "" : " · not connected now")").font(.footnote).foregroundStyle(.secondary)
            ButtonRow {
                Button("Allow") { act("network.decide", jsonOf(("request", r.id), ("decision", "allow")), reload) }.buttonStyle(.borderedProminent)
                Button("Deny") { act("network.decide", jsonOf(("request", r.id), ("decision", "deny")), reload) }
                Button("It's me") { act("network.decide", jsonOf(("request", r.id), ("decision", "owner")), reload) }.buttonStyle(.borderless)
                Button("Block") { act("network.decide", jsonOf(("request", r.id), ("decision", "block")), reload) }.buttonStyle(.borderless)
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 4)
    }

    private func person(_ p: NetworkInfo.Person, _ reload: @escaping () async -> Void) -> some View {
        let state: String = p.status == "owner" ? "you" : p.status == "blocked" ? "blocked" : ""
        let line = [p.email, p.connected.isEmpty ? p.devices.joined(separator: ", ") : "connected from \(p.connected.joined(separator: ", "))", state]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name.isEmpty ? "Unnamed" : p.name).font(.body.weight(.medium))
                if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Menu {
                Button("Allowed") { act("network.person", jsonOf(("id", p.id), ("status", "approved")), reload) }
                Button("It's me (full access)") { act("network.person", jsonOf(("id", p.id), ("status", "owner")), reload) }
                Button("Block") { act("network.person", jsonOf(("id", p.id), ("status", "blocked")), reload) }
                Button("Forget", role: .destructive) { act("network.person", jsonOf(("id", p.id), ("forget", true)), reload) }
            } label: {
                Image(systemName: "gearshape").padding(6)
            }
            .accessibilityLabel("Change \(p.name)")
        }
    }

    private func act(_ method: String, _ params: JSONObject, _ reload: @escaping () async -> Void) {
        Task {
            do { _ = try await app.call(method, params) } catch { app.done(error.userMessage, error: true) }
            await reload()
        }
    }
}

/// On the phone's Mac: who else may see and use one factory, and what they may do.
struct FactorySharingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    let name: String
    @State private var sharing: FactorySharing?
    @State private var people: [NetworkInfo.Person] = []
    @State private var query = ""
    @State private var found: [PersonSuggestion] = []
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        Group {
            if let s = sharing {
                form(s)
            } else if let problem {
                List { ErrorRetry(message: problem) { Task { await load() } } }
            } else {
                List { ProgressView().frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .navigationTitle("Share \(name)")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await load() }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else { found = []; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let r = try? await app.call("network.suggest", jsonOf(("query", q)))
            found = r?.objects("people").compactMap(PersonSuggestion.parse) ?? []
        }
    }

    private func form(_ s: FactorySharing) -> some View {
        List {
            Section {
                FlowLayout {
                    choice("Private", !s.isOpen) { sharing?.visibility = "private" }
                    choice("Open on the network", s.isOpen) { sharing?.visibility = "network" }
                }
            } header: {
                Text("Who sees it")
            } footer: {
                Text(s.isOpen ? "Listed for everyone who may connect to the Mac; its defaults apply, plus the people below."
                              : "Only you and the people named below.")
            }
            Section("People and teams") {
                if s.rules.isEmpty {
                    Text(s.isOpen ? "Nobody named; the defaults apply." : "Only you.").foregroundStyle(.secondary)
                }
                ForEach(s.rules) { r in rule(r, open: s.isOpen) }
                TextField("Add someone by name or email", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ForEach(found.filter { f in !s.rules.contains { $0.who == f.who } }, id: \.self) { f in
                    Button { add(f.who) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "person.crop.circle").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name.isEmpty ? f.email : f.name).foregroundStyle(.primary)
                                if !f.email.isEmpty { Text(f.email).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                ButtonRow {
                    if query.contains("@") {
                        Button("Add \(query.trimmingCharacters(in: .whitespaces))") { add(Audience("email", query.trimmingCharacters(in: .whitespaces).lowercased())) }
                    }
                    Button("Everyone you trust") { add(.trusted) }.disabled(s.rules.contains { $0.who == .trusted })
                    Button("Everyone") { add(.everyone) }.disabled(s.rules.contains { $0.who == .everyone })
                }
            }
            Section {
                if let problem { Text(problem).foregroundStyle(Brand.needsYou) }
                ButtonRow {
                    Button { Task { await save() } } label: {
                        if saving { ProgressView() } else { Text("Save") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(saving)
                }
            }
        }
    }

    private func choice(_ title: String, _ on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Label(title, systemImage: on ? "checkmark.circle.fill" : "circle")
        }
        .buttonStyle(.bordered)
        .tint(on ? Brand.accent : .secondary)
    }

    private func rule(_ r: AccessRule, open: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(audienceTitle(r.who))
                Text(FactoryRole.label(r.permissions) + (!open && !r.who.namesSomeone ? " · doesn't count while private" : ""))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Menu("Change") {
                ForEach(FactoryRole.allCases.filter { $0 != .none }, id: \.self) { role in
                    Button(role.title) {
                        guard var s = sharing, let i = s.rules.firstIndex(where: { $0.id == r.id }) else { return }
                        s.rules[i].permissions = role.permissions
                        sharing = s
                    }
                }
                Button("Remove", role: .destructive) { sharing?.rules.removeAll { $0.id == r.id } }
            }
        }
    }

    private func audienceTitle(_ a: Audience) -> String {
        switch a.kind {
        case "person":
            if let p = people.first(where: { $0.id == a.value }) { return [p.name, p.email].filter { !$0.isEmpty }.joined(separator: " · ") }
            return "Someone (\(a.value.map(JoinProof.words) ?? ""))"
        case "email": return a.value ?? ""
        case "team": return "Team: \(a.value ?? "")"
        case "trusted": return "Everyone you trust"
        default: return "Everyone who may connect"
        }
    }

    private func add(_ a: Audience) {
        guard var s = sharing else { return }
        if !s.rules.contains(where: { $0.who == a }) {
            s.rules.append(AccessRule(who: a, permissions: FactoryRole.viewer.permissions))
            sharing = s
        }
        query = ""
    }

    private func load() async {
        do {
            let r = try await app.call("factory.sharing.get", jsonOf(("id", id)))
            sharing = FactorySharing.parse(r.obj("sharing"))
            people = NetworkInfo.people(r.objects("people"))
            problem = nil
        } catch {
            problem = error.userMessage
        }
    }

    private func save() async {
        guard let s = sharing else { return }
        saving = true
        defer { saving = false }
        do {
            _ = try await app.call("factory.sharing.save", jsonOf(("id", id), ("sharing", s.json)))
            app.done("Saved who may use it.")
            dismiss()
        } catch {
            problem = error.userMessage
        }
    }
}
