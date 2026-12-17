import MindWheelCore
import SwiftUI

/// Home: a dashboard of the cards the user picked, in their order (Customise at the bottom). By default Ask
/// MindWheel, Needs you (only while something waits), Working now, Recent sessions and Factories. Places are in the
/// drawer, not here.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var tick = 0

    struct Data {
        var sessions: [SessionInfo]?
        var overview: ActionOutcome?
        var factories: [Factory]?
        var events: JSONObject?
        var pending: PendingFacts?
        var builds: [Delivery]?
        var reviews: [JSONObject]?
        var reminders: ActionOutcome?
    }

    var body: some View {
        let config = app.homeCards
        let cards = config.cards
        Loading(key: "\(app.currentScope ?? "")#\(config.serialized)", trigger: tick) {
            try await load(Set(cards))
        } content: { d, _ in
            List {
                Section {
                    Greeting(summary: nil, needsYou: 0)
                }
                .listRowBackground(Color.clear)
                ForEach(cards) { c in card(c, d) }
                NearbyMindWheelsSection()
                Section {
                    Button { navigate(.customiseHome) } label: {
                        Label("Customise Home", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Brand.teal)
                }
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("MindWheel")
        .navigationBarTitleDisplayMode(.inline)
        .reload(on: ["session.changed", "factory.changed", "index.changed", "test.delivery"], tick: $tick)
    }

    private func load(_ cards: Set<HomeCard>) async throws -> Data {
        let scope = app.currentScope
        let wantsSessions = !cards.isDisjoint(with: [.needsYou, .working, .recent])
        async let s = wantsSessions ? try? app.call("sessions.list") : nil
        async let o = cards.contains(.needsYou) ? try? app.runAction("overview", jsonOf(("scope", scope))) : nil
        async let f = cards.contains(.factories) || cards.contains(.needsYou) ? try? app.workData("factories.status", jsonOf(("scope", scope))) : nil
        async let e = cards.contains(.today) ? try? app.runAction("calendar.upcoming", jsonOf(("days", 1))) : nil
        async let p = cards.contains(.facts) ? try? PendingFacts.load { m, q in try await app.call(m, q) } : nil
        async let b = cards.contains(.builds) ? try? TestBuilds.shared.status(app, scope: scope) : nil
        async let r = cards.contains(.pullRequests) ? try? app.runAction("prs.reviews") : nil
        async let m = cards.contains(.reminders) ? try? app.runAction("reminders.list") : nil
        let (ss, ov, fs, ev, pf, bs, rv, rm) = await (s, o, f, e, p, b, r, m)
        if wantsSessions && ss == nil && ov == nil && fs == nil { throw RemoteError(ErrorCode.offline, "Can't reach the Mac right now.") }
        return Data(sessions: ss?.objects("sessions").map(SessionInfo.parse),
                    overview: ov,
                    factories: fs.map { Factory.relevant($0.objects("factories").map(Factory.parse), scope: scope, allScopes: app.scopes) },
                    events: ev.flatMap { $0.status == .done ? $0.data : nil },
                    pending: pf,
                    builds: bs.map { _ in TestBuilds.shared.deliveries(scope: scope) },
                    reviews: rv.flatMap { $0.status == .done ? $0.data.objects("reviews") : nil },
                    reminders: rm)
    }

    @ViewBuilder
    private func card(_ c: HomeCard, _ d: Data) -> some View {
        switch c {
        case .ask:
            Section { AskComposerCard() }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        case .needsYou:
            NeedsYouSection(sessions: HomeSessions.waiting(d.sessions ?? []), factories: d.factories ?? [])
        case .working:
            let working = HomeSessions.working(d.sessions ?? [])
            Section {
                if working.isEmpty { ListEmptyState(text: SessionFilter.working.empty) }
                ForEach(working.prefix(5)) { CompactSessionRow(session: $0, status: .running) }
            } header: {
                CardHeader(card: c, more: working.count > 5 ? "All \(working.count)" : nil) {
                    navigate(.sessions(space: app.mode.rawValue, filter: SessionFilter.working.id))
                }
            }
        case .recent:
            let all = d.sessions ?? []
            let recent = HomeSessions.recent(all, shown: Set(HomeSessions.waiting(all).map(\.id) + HomeSessions.working(all).map(\.id)))
            Section {
                if recent.isEmpty { ListEmptyState(text: "No other sessions yet.") }
                ForEach(recent) { CompactSessionRow(session: $0, status: .idle) }
            } header: {
                CardHeader(card: c, more: "All sessions") { navigate(.sessions(space: app.mode.rawValue, filter: nil)) }
            }
        case .factories:
            let fs = d.factories ?? []
            Section {
                if fs.isEmpty { ListEmptyState(text: d.factories == nil ? "Couldn't load the factories." : "No factories in this project yet.") }
                ForEach(fs) { FactoryHomeRow(factory: $0) }
            } header: {
                CardHeader(card: c, more: "All") { navigate(.factories) }
            }
        case .today:
            if let ev = d.events, !MeetingsToday.remaining(ev).isEmpty {
                MeetingsToday(data: ev)
            } else {
                Section { ListEmptyState(text: d.events == nil ? "Couldn't read the calendar." : "Nothing more in the calendar today.") } header: {
                    CardHeader(card: c)
                }
            }
        case .facts:
            let n = d.pending.flatMap { $0.supported ? $0.entries.count : nil } ?? 0
            Section {
                if n == 0 { ListEmptyState(text: "No facts wait for you.") } else {
                    Button { navigate(.factsToApprove) } label: {
                        Label(n == 1 ? "1 fact to approve" : "\(n) facts to approve", systemImage: "lightbulb")
                    }
                }
            } header: { CardHeader(card: c) }
        case .builds:
            let latest = d.builds?.first
            Section {
                if let latest {
                    Button { navigate(.test) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(latest.title).foregroundStyle(.primary)
                            let s = BuildProgress.earlierStatus(latest)
                            StatusChip(text: s.words, status: s.failed ? .needsYou : s.running ? .running : s.done ? .done : .idle)
                            if let l = latest.label() { Text(verbatim: l).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                } else {
                    ListEmptyState(text: d.builds == nil ? "Couldn't ask the Mac about builds." : "No builds yet.")
                }
            } header: {
                CardHeader(card: c, more: "Testing") { navigate(.test) }
            }
        case .usage:
            Section {
                if let u = app.usage { UsageSummary(usage: u) } else { ListEmptyState(text: "Nothing reported yet.") }
            } header: { CardHeader(card: c) }
        case .pullRequests:
            let reviews = d.reviews ?? []
            Section {
                if reviews.isEmpty { ListEmptyState(text: d.reviews == nil ? "Couldn't load pull requests." : "No pull request waits for your review.") }
                ForEach(Array(reviews.prefix(5).enumerated()), id: \.offset) { _, r in
                    Button { navigate(.pullRequests) } label: {
                        Text(r.string("title") ?? "Pull request").foregroundStyle(.primary).multilineTextAlignment(.leading)
                    }
                }
            } header: {
                CardHeader(card: c, more: "All") { navigate(.pullRequests) }
            }
        case .reminders:
            Section {
                if let r = d.reminders, !r.speech.isEmpty {
                    Text(r.speech).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                } else {
                    ListEmptyState(text: d.reminders == nil ? "Couldn't load reminders." : "No open reminders.")
                }
            } header: {
                CardHeader(card: c, more: "Open") {
                    navigate(.actionView(title: "Reminders", action: "reminders.list", area: "Reminders and Goals", about: "Your open reminders."))
                }
            }
        case .meetings:
            Section {
                ButtonRow {
                    Button { navigate(.macMeeting) } label: { Label("Meeting on the Mac", systemImage: "person.2") }
                    Button { navigate(.liveMeeting) } label: {
                        Label(LiveMeetingRecorder.shared.state.isLive ? "Back to the phone meeting" : "Record on this phone", systemImage: "waveform")
                    }
                }
                .buttonStyle(.bordered)
            } header: {
                CardHeader(card: c, more: "All") { navigate(.meetings) }
            }
        }
    }
}

/// A card's heading, with a quiet link to its whole list.
private struct CardHeader: View {
    let card: HomeCard
    var more: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(card.title)
            Spacer(minLength: 8)
            if let more { Button(more, action: action).font(.caption.weight(.medium)).textCase(nil) }
        }
    }
}

/// Needs you: every session that waits, as a card with its question and a cross; factory questions in a line. Hidden
/// while nothing waits.
private struct NeedsYouSection: View {
    @Environment(\.navigate) private var navigate
    let sessions: [SessionInfo]
    let factories: [Factory]

    var body: some View {
        let asking = factories.filter(FactoryLine.needsYou)
        if !sessions.isEmpty || !asking.isEmpty {
            Section {
                ForEach(sessions.prefix(5)) { s in
                    SessionNeedsYouCard(session: s)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                }
                if sessions.count > 5 {
                    Button("\(sessions.count - 5) more") { navigate(.sessions(space: "plan", filter: SessionFilter.needsYou.id)) }
                }
                ForEach(asking) { f in
                    Button { navigate(.factoryBoard(id: f.id, name: f.name)) } label: {
                        Label("\(f.name): " + FactoryLine.text(f), systemImage: "building.2")
                            .foregroundStyle(Brand.needsYou)
                            .multilineTextAlignment(.leading)
                    }
                }
            } header: {
                Text(HomeCard.needsYou.title)
            }
        }
    }
}

/// A session on Home in one compact line: a status dot, its title and one line of state.
private struct CompactSessionRow: View {
    @Environment(\.navigate) private var navigate
    let session: SessionInfo
    let status: ItemStatus

    var body: some View {
        Button { navigate(.sessionChat(id: session.id, title: session.title)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(status == .idle ? Color.secondary.opacity(0.5) : status.color).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                    Text(DrawerModel.stateLine(session)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// A factory on Home in one line: its name, then how it runs and what is in its lanes.
private struct FactoryHomeRow: View {
    @Environment(\.navigate) private var navigate
    let factory: Factory

    var body: some View {
        Button { navigate(.factoryBoard(id: factory.id, name: factory.name)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(FactoryLine.needsYou(factory) ? Brand.needsYou : factory.isRunning ? Brand.running : Color.secondary.opacity(0.5))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(factory.name).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Text(FactoryLine.text(factory)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Ask MindWheel on Home: write or talk, and the Ask MindWheel screen opens with it.
struct AskComposerCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                BrandMark(size: 22, wheel: .white, spark: Brand.sparkOnTeal)
                Text("Ask MindWheel").font(.headline)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask anything…", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
                    .submitLabel(.send)
                    .onSubmit(send)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        app.askHandoff = .voice
                        navigate(.newSession(space: "plan"))
                    } label: {
                        Image(systemName: "waveform.circle.fill").font(.title)
                    }
                    .accessibilityLabel("Talk live")
                } else {
                    Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .accessibilityLabel("Send")
                }
            }
            .disabled(app.sendLock != nil)
        }
        .foregroundStyle(Brand.heroText)
        .tint(Brand.heroText)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.tealFill, in: RoundedRectangle(cornerRadius: 18))
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        app.askHandoff = .text(t)
        text = ""
        navigate(.newSession(space: "plan"))
    }
}

/// Customise Home: which cards show, in what order (drag), kept on this phone, with Reset to default.
struct CustomiseHomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let config = app.homeCards
        List {
            Section {
                ForEach(config.order) { c in
                    Toggle(isOn: Binding(get: { config.isOn(c) }, set: { v in
                        var n = app.homeCards
                        n.set(c, on: v)
                        app.setHomeCards(n)
                    })) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title)
                                Text(c.about).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        } icon: { Image(systemName: c.symbol).foregroundStyle(Brand.teal) }
                    }
                }
                .onMove { from, to in
                    var n = app.homeCards
                    n.move(from: from, to: to)
                    app.setHomeCards(n)
                }
            } footer: {
                Text("Drag to change the order. Kept on this phone.")
            }
            Section {
                Button("Reset to default") { app.setHomeCards(.standard) }
                    .disabled(config.isStandard)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Customise Home")
        .navigationBarTitleDisplayMode(.inline)
    }
}
