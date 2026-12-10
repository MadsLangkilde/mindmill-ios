import MindmillCore
import SwiftUI

/// Plan's dashboard: a greeting with the day in a sentence, what needs you as tiles, Ask Mindmill, quick actions,
/// today's meetings, then sessions that wait or work.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var tick = 0

    struct Data {
        var overview: ActionOutcome?
        var sessions: [SessionInfo]
        var events: JSONObject?
        var pending: PendingFacts?
    }

    var body: some View {
        Loading(key: "\(app.currentScope ?? "")#\(tick)") {
            async let o = try? app.runAction("overview", jsonOf(("scope", app.currentScope)))
            async let s = try? app.call("sessions.list")
            async let e = try? app.runAction("calendar.upcoming", jsonOf(("days", 1)))
            async let p = try? PendingFacts.load { m, q in try await app.call(m, q) }
            let (ov, ss, ev, pf) = await (o, s, e, p)
            guard ov != nil || ss != nil else { throw RemoteError(ErrorCode.offline, "Can't reach the Mac right now.") }
            return Data(overview: ov, sessions: ss?.objects("sessions").map(SessionInfo.parse) ?? [],
                        events: ev.flatMap { $0.status == .done ? $0.data : nil }, pending: pf)
        } content: { d, _ in
            let tiles = stats(d)
            let waiting = d.overview?.data.objects("sessionsWaiting").map(SessionInfo.parse) ?? []
            let running = d.sessions.filter { !$0.archived && ($0.busy || $0.state == "working") }
            List {
                Section {
                    Greeting(summary: d.overview.flatMap { $0.status != .failed && tiles.isEmpty ? $0.speech : nil },
                             needsYou: waiting.count + tiles.filter { $0.status == .needsYou }.reduce(0) { $0 + $1.count })
                }
                .listRowBackground(Color.clear)
                Section {
                    if let o = d.overview, o.status == .failed {
                        ErrorRetry(message: o.speech.isEmpty ? "That didn't work." : o.speech) { tick += 1 }
                    } else if d.overview != nil, tiles.isEmpty, waiting.isEmpty {
                        ListEmptyState(text: "Nothing waits for you right now.", systemImage: "sparkles")
                    }
                    if !tiles.isEmpty { StatGrid(stats: tiles) }
                }
                .listRowBackground(Color.clear)
                Section { AskCard() }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    QuickActions {
                        quick("Talk", "mic") { navigate(.voice) }
                        quick("Meeting on the Mac", "person.2") { navigate(.macMeeting) }
                        quick(LiveMeetingRecorder.shared.state.isLive ? "Back to the phone meeting" : "Record on this phone", "waveform") { navigate(.liveMeeting) }
                        quick("New session", "plus") { navigate(.newSession(space: "plan", ask: false)) }
                        quick("All actions", "bolt") { navigate(.allActions(area: nil)) }
                    }
                }
                .listRowBackground(Color.clear)
                NearbyMindmillsSection()
                if let ev = d.events { MeetingsToday(data: ev) }
                if !waiting.isEmpty {
                    Section("Sessions waiting for you") { ForEach(waiting) { SessionLine(session: $0, status: .needsYou) } }
                }
                if !running.isEmpty {
                    Section("Working now") { ForEach(running.prefix(5)) { SessionLine(session: $0, status: .running) } }
                }
            }
        }
        .navigationTitle("Mindmill")
        .navigationBarTitleDisplayMode(.inline)
        .task { for await (name, _) in app.events.stream() where name == "session.changed" { tick += 1 } }
    }

    private func stats(_ d: Data) -> [Stat] {
        let o = d.overview?.data ?? JSONObject()
        func n(_ k: String) -> Int { o.int(k) ?? 0 }
        var out: [Stat] = []
        switch d.pending?.supported {
        case true?:
            if let c = d.pending?.entries.count, c > 0 { out.append(.factsToApprove(c)) }
        case false?:
            if n("proposedFacts") > 0 { out.append(Stat(title: "Proposed facts", count: n("proposedFacts"), symbol: "lightbulb", status: .needsYou, route: .facts(section: "facts", proposed: true))) }
        case nil: break
        }
        if n("followupsMine") > 0 { out.append(Stat(title: "Follow-ups on you", count: n("followupsMine"), symbol: "checklist", status: .needsYou, route: .followups(filter: "mine"))) }
        if n("workItems") > 0 { out.append(Stat(title: "Your work items", count: n("workItems"), symbol: "list.bullet", status: .needsYou, route: .backlog)) }
        if n("factoryQuestions") > 0 { out.append(Stat(title: "Factory questions", count: n("factoryQuestions"), symbol: "questionmark.bubble", status: .needsYou, route: .factoriesOnly(filter: "questions"))) }
        if n("followupsWaiting") > 0 { out.append(Stat(title: "Waiting on others", count: n("followupsWaiting"), symbol: "hourglass", status: .idle, route: .followups(filter: "waiting"))) }
        if n("factoriesRunning") > 0 { out.append(Stat(title: "Factories running", count: n("factoriesRunning"), symbol: "gearshape.2", status: .running, route: .factoriesOnly(filter: "running"))) }
        return out
    }

    private func quick(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).frame(minHeight: 32) }
    }
}

/// Build's overview, like My Work on the Mac: sessions waiting for you, what's working, your work items.
struct BuildHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var tick = 0

    struct Data {
        var sessions: [SessionInfo]
        var work: [WorkItem]?
        var reviews: [JSONObject]
        var pending: PendingFacts?
    }

    var body: some View {
        Loading(key: "\(app.currentScope ?? "")#\(tick)") {
            async let s = app.call("sessions.list")
            async let w = try? app.call("tracker.items", jsonOf(("scope", app.currentScope), ("mine", true)))
            async let r = try? app.runAction("prs.reviews")
            async let p = try? PendingFacts.load { m, q in try await app.call(m, q) }
            let sessions = try await s.objects("sessions").map(SessionInfo.parse)
            let (work, reviews, pending) = await (w, r, p)
            return Data(sessions: sessions, work: work?.objects("items").map(WorkItem.parse),
                        reviews: reviews.flatMap { $0.status == .done ? $0.data.objects("reviews") : nil } ?? [], pending: pending)
        } content: { d, _ in
            let waiting = SessionFilter.needsYou.pick(d.sessions, space: .build)
            let running = SessionFilter.working.pick(d.sessions, space: .build)
            let toApprove = d.pending.flatMap { $0.supported ? $0.entries.count : nil } ?? 0
            let work = d.work ?? []
            List {
                Section {
                    Greeting(summary: [
                        waiting.isEmpty ? "No Build session waits for you" : waiting.count == 1 ? "1 session waits for you" : "\(waiting.count) sessions wait for you",
                        running.isEmpty ? "none is working" : running.count == 1 ? "1 is working" : "\(running.count) are working",
                    ].joined(separator: ", ") + ".", needsYou: waiting.count + toApprove)
                }
                .listRowBackground(Color.clear)
                Section {
                    QuickActions {
                        Button { navigate(.newSession(space: "build", ask: false)) } label: { Label("New session", systemImage: "plus") }
                        Button { navigate(.factories) } label: { Label("Factories", systemImage: "gearshape.2") }
                        Button { navigate(.test) } label: { Label("Test", systemImage: "testtube.2") }
                        Button { navigate(.pullRequests) } label: { Label("Pull requests", systemImage: "arrow.triangle.pull") }
                    }
                }
                .listRowBackground(Color.clear)
                Section {
                    StatGrid(stats: [
                        Stat(title: SessionFilter.needsYou.title, count: waiting.count, symbol: "bubble.left", status: waiting.isEmpty ? .idle : .needsYou,
                             route: .sessions(space: "build", filter: SessionFilter.needsYou.id)),
                        toApprove > 0 ? Stat.factsToApprove(toApprove) : nil,
                        Stat(title: SessionFilter.working.title, count: running.count, symbol: "gearshape.2", status: running.isEmpty ? .idle : .running,
                             route: .sessions(space: "build", filter: SessionFilter.working.id)),
                        Stat(title: "Your work items", count: work.count, symbol: "list.bullet", status: .idle, route: .backlog),
                        Stat(title: "To review", count: d.reviews.count, symbol: "arrow.triangle.pull", status: d.reviews.isEmpty ? .idle : .needsYou, route: .pullRequests),
                    ].compactMap { $0 })
                }
                .listRowBackground(Color.clear)
                Section("Sessions waiting for you") {
                    if waiting.isEmpty { ListEmptyState(text: "No Build session waits for you.") }
                    ForEach(waiting) { SessionLine(session: $0, status: .needsYou) }
                }
                if !running.isEmpty { Section("Working now") { ForEach(running) { SessionLine(session: $0, status: .running) } } }
                Section("Your work items") {
                    if d.work?.isEmpty == true { ListEmptyState(text: "Nothing is assigned to you.") }
                    ForEach(work) { WorkItemRow(item: $0) }
                }
            }
        }
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .task { for await (name, _) in app.events.stream() where name == "session.changed" { tick += 1 } }
    }
}

/// The day at a glance: the date, a greeting, the Mac's summary in a sentence, and how many things need you.
struct Greeting: View {
    let summary: String?
    let needsYou: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.day()).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.navy)
            Text(Self.hello()).font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            if let summary, !summary.isEmpty {
                Text(summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
            }
            if needsYou > 0 {
                StatusChip(text: needsYou == 1 ? "1 thing needs you" : "\(needsYou) things need you", status: .needsYou).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func day(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: date)
    }

    static func hello(_ date: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5...11: return "Good morning"
        case 12...17: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

/// Big buttons that wrap whole onto the next line.
struct QuickActions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) { content }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Brand.navy)
    }
}

/// One count on the dashboard: what it is, how many, where it leads, and how urgent it is.
struct Stat: Identifiable {
    var id: String { title }
    let title: String
    let count: Int
    let symbol: String
    let status: ItemStatus
    let route: Route

    static func factsToApprove(_ n: Int) -> Stat {
        Stat(title: "Facts to approve", count: n, symbol: "lightbulb", status: .needsYou, route: .factsToApprove)
    }
}

/// Tiles that wrap: as many per row as fit, never squeezed.
struct StatGrid: View {
    @Environment(\.navigate) private var navigate
    let stats: [Stat]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
            ForEach(stats) { s in
                Button { navigate(s.route) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: s.symbol)
                            Spacer()
                            Circle().fill(s.status == .idle ? Color.secondary.opacity(0.5) : s.status.color).frame(width: 8, height: 8)
                        }
                        Text(verbatim: "\(s.count)").font(.title.bold())
                        Text(s.title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(s.status == .needsYou ? Brand.navy : .primary)
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                    .background(s.status == .needsYou ? Brand.navy.opacity(0.12) : s.status == .running ? Brand.running.opacity(0.12) : Brand.card,
                                in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(s.title): \(s.count)")
            }
        }
        .padding(.vertical, 4)
    }
}

/// Ask Mindmill: the brand's navy card with the windmill.
struct AskCard: View {
    @Environment(\.navigate) private var navigate

    var body: some View {
        Button { navigate(.newSession(space: "plan")) } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Ask Mindmill", systemImage: "sparkles").font(.title3.bold())
                    Text("Anything the Mac can do: start a meeting, find a decision, set up a factory. Type or dictate.")
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Ask anything…")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.18), in: Capsule())
                }
                Spacer(minLength: 0)
                Image(systemName: "fanblades.fill")
                    .font(.system(size: 30))
                    .frame(width: 64, height: 64)
                    .background(.white.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Brand.heroText)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.navy, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Mindmill")
    }
}

/// Today's meetings still to come, the next one with Start on Mac.
struct MeetingsToday: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let data: JSONObject

    var body: some View {
        let events = Self.remaining(data)
        let nextId = data.obj("next")?.text("id") ?? data.text("next")
        if !events.isEmpty {
            Section {
                ForEach(Array(events.prefix(4).enumerated()), id: \.element.id) { i, ev in
                    let isNext = ev.id == nextId || ev.status == "live" || (nextId == nil && i == 0)
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CalendarEvent.clock(ev.start)).font(.headline).foregroundStyle(isNext ? Brand.navy : .primary)
                            Text(CalendarEvent.clock(ev.end)).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(minWidth: 56, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ev.title).fixedSize(horizontal: false, vertical: true)
                            let sub = [ev.online ? "Online" : "", ev.statusTitle.prefix(1).uppercased() + ev.statusTitle.dropFirst()].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
                            if ev.status == "live" {
                                Button("Open the live meeting") { navigate(.macMeeting) }.buttonStyle(.borderedProminent).padding(.top, 4)
                            } else if isNext && ev.canStart {
                                Button {
                                    Task {
                                        let o = await app.runAndReport("meeting.mac.start", jsonOf(("event", ev.id)))
                                        if o?.ok == true { navigate(.macMeeting) }
                                    }
                                } label: { Label("Start on Mac", systemImage: "video") }
                                .buttonStyle(.borderedProminent)
                                .padding(.top, 4)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                if events.count > 4 { Button("\(events.count - 4) more") { navigate(.macMeeting) } }
            } header: {
                HStack { Text("Coming up today"); Spacer(); Button("All") { navigate(.macMeeting) }.font(.caption) }
            }
        }
    }

    /// What is left of today: not cancelled or filed, not over yet (live ones and other days stay), one per title and
    /// start.
    static func remaining(_ data: JSONObject, now: Date = Date()) -> [CalendarEvent] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: now)
        let clock = Calendar.current.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        var seen = Set<String>()
        return data.objects("events").map(CalendarEvent.parse)
            .filter { $0.status != "cancelled" && $0.status != "filed" }
            .filter { ev in
                if ev.status == "live" || String(ev.date.prefix(10)) != today { return true }
                let parts = CalendarEvent.clock(ev.end).split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2 else { return true }
                return parts[0] * 60 + parts[1] > nowMinutes
            }
            .filter { seen.insert("\($0.title)|\($0.start)").inserted }
    }
}

struct MeetingRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let event: CalendarEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(event.title).font(.body.weight(.medium))
            Text(event.whenText()).font(.caption).foregroundStyle(.secondary)
            if event.status == "live" {
                Button("Open the live meeting") { navigate(.macMeeting) }.buttonStyle(.borderedProminent)
            } else if event.canStart {
                Button {
                    Task { await app.runAndReport("meeting.mac.start", jsonOf(("event", event.id), ("scope", app.currentScope))) }
                } label: { Label("Start on Mac", systemImage: "play.fill") }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// A session on a dashboard: where it comes from, whether it's incognito, when it was touched, and what it waits for.
struct SessionLine: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let session: SessionInfo
    var status: ItemStatus = .needsYou
    @State private var dismissedAt: Double?

    var body: some View {
        if !(status == .needsYou && dismissedAt == session.updated) { line }
    }

    private var line: some View {
        Button { navigate(.sessionChat(id: session.id, title: session.title)) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: session.incognito ? "eye.slash" : "bubble.left")
                    .foregroundStyle(status.color)
                    .frame(width: 36, height: 36)
                    .background(status.color.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    let sub = [
                        session.factoryText.map { "Factory: \($0)" } ?? (session.ask ? "Question" : session.space.prefix(1).uppercased() + session.space.dropFirst()),
                        session.incognito ? "Incognito" : "",
                        session.updatedDate?.shortText ?? "",
                    ].filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                    StatusChip(text: status == .running ? "Working" : session.asksArchive ? "Asks to be archived" : SessionGroups.stateTitle(session.state.isEmpty ? "waiting" : session.state), status: status)
                    if status == .needsYou, let w = session.waitsFor {
                        Text(w).font(.footnote).foregroundStyle(.primary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if status == .needsYou && session.state != "blocked" { DismissQuestionButton { dismiss() } }
            }
        }
    }

    private func dismiss() {
        dismissedAt = session.updated
        Task {
            do { try await app.dismissQuestion(session: session.id) } catch {
                dismissedAt = nil
                app.notSent(error)
            }
        }
    }
}

/// Everything that isn't a place in the drawer: ask and do, knowledge, set-up, and every area of the Mac.
struct MoreView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var areas: [(area: String, actions: [ActionInfo])] = []

    private struct Row: Identifiable {
        var id: String { title }
        let title: String
        let subtitle: String
        let symbol: String
        let route: Route
    }

    var body: some View {
        let kb = Set(app.connection.lastHello?.sections ?? [])
        let shown = Set(DrawerModel.destinations(app.structure.sections(app.mode)).map { $0.route(mode: app.mode, kbSections: kb) })
        List {
            ForEach(groups.map { ($0.0, $0.1.filter { !shown.contains($0.route) }) }.filter { !$0.1.isEmpty }, id: \.0) { title, rows in
                Section(title) {
                    ForEach(rows) { r in
                        Button { navigate(r.route) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: r.symbol)
                                    .foregroundStyle(Brand.navy)
                                    .frame(width: 36, height: 36)
                                    .background(Brand.navy.opacity(0.1), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).foregroundStyle(.primary)
                                    Text(r.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                                .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }
            }
            if !areas.isEmpty {
                Section("Every area of the Mac") {
                    ForEach(areas, id: \.area) { a in
                        Button { navigate(.allActions(area: a.area)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ActionInfo.areaTitle(a.area)).foregroundStyle(.primary)
                                Text(a.actions.prefix(4).map { $0.title.lowercased() }.joined(separator: ", ") + (a.actions.count > 4 ? "…" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.leading)
                        }
                    }
                }
            }
        }
        .navigationTitle("More")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.refresh) {
            if let c = try? await app.actionCatalog() { areas = ActionInfo.grouped(c.actions, order: c.areas) }
        }
    }

    private var groups: [(String, [Row])] {
        var setUp = [Row(title: "Projects", subtitle: "The Mac's projects: their folders and scopes", symbol: "folder", route: .projects)]
        if let i = app.connection.lastHello?.instance {
            setUp.append(Row(title: "Instances", subtitle: "Knowledge bases of their own, one open at a time. Open: \(i.name)", symbol: "square.stack.3d.up", route: .instances))
        }
        setUp += [
            Row(title: "Private and shared", subtitle: "Which kinds of entries go into the project's repository", symbol: "lock.open", route: .sharingDefaults()),
            Row(title: "Network and sharing", subtitle: "Who may connect to your Mac from their own Mindmill, and join requests", symbol: "person.2.wave.2", route: .network),
            Row(title: "Other Mindmills", subtitle: "Other people's Mindmills nearby, and the factories they share with you", symbol: "gearshape.2", route: .otherMindmills()),
            Row(title: "Skills and tools", subtitle: "The AI's skills, plugins and tools", symbol: "puzzlepiece.extension", route: .skillsTools()),
            Row(title: "Connection", subtitle: "Your Macs, switching between them, voice options, links, colours", symbol: "antenna.radiowaves.left.and.right", route: .connection),
        ]
        return [
            ("Ask and do", [
                Row(title: "Ask Mindmill", subtitle: "Ask for anything in your own words, typed or said", symbol: "sparkles", route: .newSession(space: app.mode.rawValue)),
                Row(title: "Voice", subtitle: "Talk to Mindmill, hands free", symbol: "mic", route: .voice),
                Row(title: "All actions", subtitle: "Everything the Mac can do, by area, with a form for each", symbol: "bolt", route: .allActions(area: nil)),
                Row(title: "Strategies", subtitle: "How Build sessions work", symbol: "point.3.connected.trianglepath.dotted",
                    route: .actionView(title: "Strategies", action: "strategies.list", area: "Strategies", about: "The strategies Build sessions and factories can use.")),
            ]),
            ("Knowledge", [
                Row(title: "Search knowledge", subtitle: "Every section, and search across them", symbol: "books.vertical", route: .knowledge),
                Row(title: "Proposed facts", subtitle: "New facts to approve", symbol: "book.closed", route: .facts(section: "facts", proposed: true)),
                Row(title: "Tags", subtitle: "Everything with a tag", symbol: "tag", route: .tags),
                Row(title: "People", subtitle: "Colleagues and people added by name", symbol: "person.crop.circle", route: .people),
            ]),
            ("Set-up", setUp),
        ]
    }
}
