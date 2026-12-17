import MindWheelCore
import SwiftUI
import UniformTypeIdentifiers

/// What Home's tiles show, loaded for the tiles on it. Nil means it couldn't be loaded (or isn't on Home).
struct HomeData {
    var sessions: [SessionInfo]?
    var factories: [Factory]?
    var events: JSONObject?
    var pending: PendingFacts?
    var builds: [Delivery]?
    var reviews: [JSONObject]?
    var myPRs: [PullRequest]?
    var reminders: ActionOutcome?
    var followups: [EntrySummary]?
    var goals: [Goal]?
    var notes: [MeetingNote]?
    var myWork: [WorkItem]?
    var backlog: [WorkItem]?
    var outside: [OutsideSession]?

    @MainActor
    static func load(_ app: AppModel, tiles: Set<TileId>) async -> HomeData {
        let scope = app.currentScope
        let has: @Sendable (TileId...) -> Bool = { ids in !tiles.isDisjoint(with: ids) }
        async let s = has(.needsYou, .recentPlan, .working) ? try? app.call("sessions.list") : nil
        async let f = has(.factories, .needsYou) ? try? app.workData("factories.status", jsonOf(("scope", scope))) : nil
        async let e = has(.today) ? try? app.runAction("calendar.upcoming", jsonOf(("days", 1))) : nil
        async let p = has(.facts) ? try? PendingFacts.load { m, q in try await app.call(m, q) } : nil
        async let b = has(.latestBuild) ? try? TestBuilds.shared.status(app, scope: scope) : nil
        async let r = has(.pullRequests) ? try? app.runAction("prs.reviews") : nil
        async let pr = has(.pullRequests) ? try? app.workData("prs.list") : nil
        async let rm = has(.reminders) ? try? app.runAction("reminders.list") : nil
        async let fu = has(.followups) ? try? app.runAction("followups.list", jsonOf(("filter", FollowupFilter.mine.rawValue), ("scope", scope))) : nil
        async let g = has(.goals) ? try? app.workData("goals.list") : nil
        async let n = has(.meetingNotes) ? try? MeetingNotesApi.load(MeetingNotesFilter(scope: scope, limit: 3)) { m, q in try await app.call(m, q) } : nil
        async let mine = has(.myWork) ? try? app.call("tracker.items", jsonOf(("scope", scope), ("mine", true))) : nil
        async let all = has(.backlog) ? try? app.call("tracker.items", jsonOf(("scope", scope), ("mine", false))) : nil
        async let o = has(.outside) ? try? app.workData("outside.list") : nil
        let (ss, fs, ev, pf, bs, rv, prs, rms, fus, gs, ns, mw, bl, os) = await (s, f, e, p, b, r, pr, rm, fu, g, n, mine, all, o)
        return HomeData(
            sessions: ss?.objects("sessions").map(SessionInfo.parse),
            factories: fs.map { Factory.relevant($0.objects("factories").map(Factory.parse), scope: scope, allScopes: app.scopes) },
            events: ev.flatMap { $0.status == .done ? $0.data : nil },
            pending: pf,
            builds: bs.map { _ in TestBuilds.shared.deliveries(scope: scope) },
            reviews: rv.flatMap { $0.status == .done ? $0.data.objects("reviews") : nil },
            myPRs: prs?.objects("prs").map(PullRequest.parse),
            reminders: rms,
            followups: fus.flatMap { $0.ok ? EntrySummary.list($0.data) : nil },
            goals: gs?.objects("goals").map(Goal.parse),
            notes: ns.map(\.notes),
            myWork: mw?.objects("items").map(WorkItem.parse),
            backlog: bl?.objects("items").map(WorkItem.parse),
            outside: os.map { OutsideSession.list($0).filter { !$0.ignored } })
    }
}

/// A mode's Home: a grid of tiles the user lays out (Edit, or a long press on a tile). Two columns on a phone, four
/// on a wide screen; tiles are packed in order, so the order is the position. Every tile has the fixed size of its
/// size class, so nothing moves when data arrives, refreshes or goes missing.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.navigate) private var navigate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tick = 0
    @State private var adding = false
    @State private var dragging: TileId?
    @State private var dropped = 0

    private var mode: Mode { navigator.state.mode }

    var body: some View {
        let layout = app.home(mode)
        let editing = app.homeEditing
        let ids = Set(layout.tiles.map(\.id))
        Loading(key: "\(mode.rawValue)#\(app.currentScope ?? "")#\(ids.map(\.rawValue).sorted().joined(separator: ","))", trigger: tick, perf: "home") {
            await HomeData.load(app, tiles: ids)
        } content: { d, _ in
            grid(layout, data: d, editing: editing)
        }
        .navigationTitle("Home")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editing ? "Done" : "Edit") { withAnimation(.mindwheel) { app.homeEditing.toggle() } }
                    .fontWeight(editing ? .semibold : .regular)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: dragging) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: dropped)
        .sensoryFeedback(.selection, trigger: editing)
        .sheet(isPresented: $adding) { AddTileSheet(mode: mode) }
        .onChange(of: app.overlay.appearances) { _, _ in dragging = nil }
        .reload(on: ["session.changed", "factory.changed", "index.changed", "test.delivery", "outside.changed"], tick: $tick)
    }

    private func grid(_ layout: DashboardLayout, data d: HomeData?, editing: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HomeHeader(mode: mode)
                if editing { editBar(layout) }
                if layout.tiles.isEmpty {
                    ListEmptyState(text: "Home has no tiles.", systemImage: "square.grid.2x2", detail: "Add the ones you want with Add tile.")
                }
                TileGridLayout(spacing: 12, textScale: TileText.scale(typeSize)) {
                    ForEach(layout.tiles) { t in
                        TileView(tile: t, data: d, mode: mode, lifted: dragging == t.id)
                            .modifier(TileEditing(tile: t, layout: layout, editing: editing, dragging: $dragging, dropped: $dropped))
                            .layoutValue(key: TileKey.self, value: t)
                    }
                }
                .animation(reduceMotion ? nil : .mindwheel, value: layout)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .defaultScrollAnchor(Self.startsAtEnd ? .center : .top)
    }

    #if DEBUG
    private static let startsAtEnd = ProcessInfo.processInfo.environment["MINDWHEEL_SCROLLED"] == "1"
    #else
    private static let startsAtEnd = false
    #endif

    private func editBar(_ layout: DashboardLayout) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ButtonRow {
                Button { adding = true } label: { Label("Add tile", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .disabled(layout.addable.isEmpty)
                Button { navigate(.customise) } label: { Label("Customise…", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.bordered)
            }
            Text("Drag a tile to move it; the others make room. Tap its size to change it. Kept on this phone for this Mac.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .tint(Brand.accent(mode))
        .padding(.bottom, 2)
    }
}

/// How much accessibility text sizes grow the grid's rows; ordinary sizes never do.
enum TileText {
    static func scale(_ t: DynamicTypeSize) -> Double {
        switch t {
        case .accessibility1: return 1.25
        case .accessibility2: return 1.5
        case .accessibility3: return 1.75
        case .accessibility4: return 2
        case .accessibility5: return 2.25
        default: return 1
        }
    }
}

/// The top of Home: the day, a greeting, and the project the phone works in.
private struct HomeHeader: View {
    let mode: Mode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Greeting.day().uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(Brand.accent(mode))
                Text(Greeting.hello())
                    .font(Typeface.heading(30, relativeTo: .largeTitle))
                    .tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            ScopePicker(compact: true) { _ in }
        }
    }
}

// MARK: Grid

struct TileKey: LayoutValueKey {
    static let defaultValue = Tile(.needsYou, .wide)
}

/// Lays tiles out as `TileGrid.pack` places them, each at its size class's fixed size (`TileMetrics`): square cells,
/// taller only for accessibility text sizes, never for what a tile shows.
struct TileGridLayout: Layout {
    var spacing: CGFloat = 12
    var textScale: Double = 1

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let cols = TileGrid.columns(width: Double(width))
        let placed = TileGrid.pack(subviews.map { $0[TileKey.self] }, columns: cols)
        return CGSize(width: width, height: TileMetrics.height(placed, width: Double(width), columns: cols, spacing: Double(spacing), textScale: textScale))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = TileGrid.columns(width: Double(bounds.width))
        let placed = TileGrid.pack(subviews.map { $0[TileKey.self] }, columns: cols)
        let frames = TileMetrics.frames(placed, width: Double(bounds.width), columns: cols, spacing: Double(spacing), textScale: textScale)
        for (i, v) in subviews.enumerated() {
            let f = frames[i]
            v.place(at: CGPoint(x: bounds.minX + f.x, y: bounds.minY + f.y), proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }
}

/// A tile in edit mode wiggles a little and shows its remove and size controls; dragging it moves it. Outside edit
/// mode a tap opens its screen and a long press starts edit mode.
private struct TileEditing: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tile: Tile
    let layout: DashboardLayout
    let editing: Bool
    @Binding var dragging: TileId?
    @Binding var dropped: Int

    func body(content: Content) -> some View {
        if editing {
            content
                .allowsHitTesting(false)
                .overlay(alignment: .topLeading) { removeButton }
                .overlay(alignment: .bottomTrailing) { sizeButton }
                .modifier(Wiggle(on: !reduceMotion && dragging == nil, seed: tile.id.rawValue.count))
                .scaleEffect(dragging == tile.id ? 0.96 : 1)
                .opacity(dragging == tile.id ? 0.5 : 1)
                .onDrag {
                    dragging = tile.id
                    return NSItemProvider(object: tile.id.rawValue as NSString)
                }
                .onDrop(of: [.text], delegate: TileDrop(target: tile.id, app: app, mode: layout.mode, dragging: $dragging, dropped: $dropped))
                .accessibilityElement(children: .contain)
                .accessibilityAction(named: "Move earlier") { move(-1) }
                .accessibilityAction(named: "Move later") { move(1) }
                .accessibilityAction(named: "Change size") { cycle() }
        } else {
            content
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture { if let r = TileView.route(tile.id, mode: layout.mode) { navigate(r) } }
                .onLongPressGesture(minimumDuration: 0.45) { withAnimation(.mindwheel) { app.homeEditing = true } }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Edit Home") { app.homeEditing = true }
        }
    }

    private var removeButton: some View {
        Button {
            var l = layout
            withAnimation(.mindwheel) { l.hide(tile.id) }
            app.setHome(l)
        } label: {
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.secondary)
                .font(.title2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: -14, y: -14)
        .accessibilityLabel("Remove \(tile.id.title)")
    }

    /// Cycles small → wide → large.
    private var sizeButton: some View {
        Button(action: cycle) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                Text(tile.size.title)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Brand.fill(layout.mode), in: Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: 8, y: 10)
        .accessibilityLabel("Size of \(tile.id.title): \(tile.size.title). Change size")
    }

    private func cycle() {
        var l = layout
        l.cycleSize(tile.id)
        withAnimation(.mindwheel) { app.setHome(l) }
    }

    private func move(_ by: Int) {
        guard let i = layout.tiles.firstIndex(of: tile) else { return }
        var l = layout
        l.move(tile.id, to: i + by)
        app.setHome(l)
    }
}

private struct TileDrop: DropDelegate {
    let target: TileId
    let app: AppModel
    let mode: Mode
    @Binding var dragging: TileId?
    @Binding var dropped: Int

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        Task { @MainActor in
            var l = app.home(mode)
            l.move(d, onto: target)
            withAnimation(.mindwheel) { app.setHome(l) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        dropped += 1
        return true
    }
}

/// A gentle rock, as on the home screen, while Home is being laid out.
private struct Wiggle: ViewModifier {
    let on: Bool
    let seed: Int
    @State private var phase = false

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(on ? (phase ? 0.6 : -0.6) : 0))
            .animation(on ? .easeInOut(duration: 0.14 + Double(seed % 4) * 0.01).repeatForever(autoreverses: true) : .default, value: phase)
            .onAppear { if on { phase = true } }
    }
}

// MARK: What a tile says

/// One line a tile lists: a title, a second line for large tiles, something on the right, a status dot; and for Needs
/// you, the session whose question can be answered inline.
struct TileRow: Identifiable {
    var id: String
    var title: String
    var detail: String?
    var trailing: String?
    var dot: Color?
    var route: Route?
    var session: SessionInfo?
}

/// What a tile shows, whatever its size: a number and its label (small), and rows (wide, large).
struct TileContent {
    var number: String
    var label: String
    var rows: [TileRow] = []
    var total: Int?
    var empty: String
    var loading = false
    /// The number is the screen's one urgent thing (the Needs you count): coral.
    var urgent = false
    var numberDot: Color?

    static func loading(_ label: String) -> TileContent { TileContent(number: "", label: label, empty: "", loading: true) }
}

// MARK: Tiles

/// One tile in its size class: small is a number and a label, wide a title row and two lines, large a title row,
/// up to six rows with inline actions and See all. Frosted glass with an accent hairline.
struct TileView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.dynamicTypeSize) private var typeSize
    let tile: Tile
    let data: HomeData?
    let mode: Mode
    var lifted = false
    @State private var answered: Set<String> = []

    private var size: TileSize { tile.size }
    private var accent: Color { Brand.accent(mode) }

    var body: some View {
        GeometryReader { g in
            Group {
                if tile.id == .ask && size != .small {
                    askTile(height: g.size.height)
                } else {
                    let c = content
                    switch size {
                    case .small: small(c)
                    case .wide: wide(c)
                    case .large: large(c, height: g.size.height)
                    }
                }
            }
            .padding(TileMetrics.padding)
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .glass(radius: 22, accent: accent, glow: lifted)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tile.id.title)
    }

    /// Where tapping a tile leads: its full screen.
    static func route(_ id: TileId, mode: Mode) -> Route? {
        switch id {
        case .needsYou: return .sessions(space: mode.rawValue, filter: SessionFilter.needsYou.id)
        case .ask: return .newSession(space: mode.rawValue)
        case .usage, .connection: return .connection
        case .recentPlan: return .sessions(space: "plan")
        case .facts: return .factsToApprove
        case .today: return .meetings
        case .followups: return .followups(filter: FollowupFilter.mine.rawValue)
        case .reminders: return .actionView(title: "Reminders", action: "reminders.list", area: "Reminders and Goals", about: "Your open reminders.")
        case .goals: return .goals
        case .meetingNotes: return .meetingNotes
        case .working: return .sessions(space: "build", filter: SessionFilter.working.id)
        case .factories: return .factories
        case .pullRequests: return .pullRequests
        case .myWork: return .myWork
        case .latestBuild: return .test
        case .backlog: return .backlog
        case .outside: return .sessions(space: "build")
        }
    }

    // MARK: Sizes

    private func icon() -> some View {
        Image(systemName: tile.id.symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(accent)
            .frame(width: 30, height: 30)
            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func numberText(_ c: TileContent, size points: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let d = c.numberDot { StatusDot(color: d, size: points * 0.22).alignmentGuide(.firstTextBaseline) { $0[.bottom] + points * 0.04 } }
            Text(verbatim: c.number)
                .font(Typeface.number(points))
                .tracking(-0.5)
                .foregroundStyle(c.urgent ? Brand.urgent : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
    }

    private func small(_ c: TileContent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            icon()
            Spacer(minLength: 4)
            if c.loading {
                SkeletonBar(width: 56, height: 30).modifier(Shimmer())
                SkeletonBar(width: 90, height: 9).padding(.top, 8).modifier(Shimmer())
            } else {
                numberText(c, size: 40)
                Text(c.label).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 2)
            }
        }
    }

    private func titleRow(_ c: TileContent) -> some View {
        HStack(alignment: .center, spacing: 10) {
            icon()
            Text(tile.id.title).font(Typeface.heading(15, relativeTo: .subheadline)).foregroundStyle(.primary).lineLimit(1)
            Spacer(minLength: 6)
            if !c.loading && !c.number.isEmpty {
                HStack(spacing: 5) {
                    if let d = c.numberDot { StatusDot(color: d, size: 6) }
                    Text(verbatim: c.number).font(Typeface.number(22)).foregroundStyle(c.urgent ? Brand.urgent : .primary).lineLimit(1)
                }
            }
        }
    }

    private func wide(_ c: TileContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            titleRow(c)
            if c.loading {
                skeletonRows(TileMetrics.wideLines)
            } else if c.rows.isEmpty {
                quiet(c.empty)
            } else {
                ForEach(c.rows.prefix(TileMetrics.wideLines)) { r in compactRow(r) }
            }
            Spacer(minLength: 0)
            if !c.loading, let more = TileMetrics.more(total: c.total ?? c.rows.count, shown: min(c.rows.count, TileMetrics.wideLines)) {
                Text(more).font(.caption.weight(.medium)).foregroundStyle(accent)
            }
        }
    }

    private func large(_ c: TileContent, height: CGFloat) -> some View {
        let room = TileMetrics.largeRows(height: Double(height), textScale: TileText.scale(typeSize))
        let shown = fit(c.rows, room: room)
        return VStack(alignment: .leading, spacing: 10) {
            titleRow(c)
            if c.loading {
                skeletonRows(min(room, 4), tall: true)
            } else if c.rows.isEmpty {
                quiet(c.empty).frame(maxHeight: .infinity, alignment: .center)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Rectangle().fill(Brand.hairline).frame(height: 1).padding(.leading, 17) }
                        fullRow(r)
                    }
                }
            }
            Spacer(minLength: 0)
            if !c.loading {
                HStack {
                    if let more = TileMetrics.more(total: c.total ?? c.rows.count, shown: shown.count) {
                        Text(more).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("See all").font(.caption.weight(.semibold)).foregroundStyle(accent)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(accent)
                }
            }
        }
    }

    /// The rows that fit: one with inline actions takes two.
    private func fit(_ rows: [TileRow], room: Int) -> [TileRow] {
        var used = 0
        var out: [TileRow] = []
        for r in rows {
            let cost = actions(r) ? 2 : 1
            guard used + cost <= room else { break }
            used += cost
            out.append(r)
        }
        return out
    }

    private func actions(_ r: TileRow) -> Bool {
        guard let s = r.session, !answered.contains(s.id) else { return false }
        return s.state == "blocked" || !(s.question?.options.isEmpty ?? true)
    }

    private func compactRow(_ r: TileRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusDot(color: r.dot ?? Color.secondary.opacity(0.5), size: 6, glows: r.dot != nil)
            Text(r.title).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
            Spacer(minLength: 4)
            if let t = r.trailing { Text(verbatim: t).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    private func fullRow(_ r: TileRow) -> some View {
        Button { if let route = r.route { navigate(route) } } label: {
            HStack(alignment: .top, spacing: 10) {
                StatusDot(color: r.dot ?? Color.secondary.opacity(0.5), size: 7, glows: r.dot != nil).padding(.top, 6)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength: 4)
                        if let t = r.trailing { Text(verbatim: t).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    if actions(r), let s = r.session {
                        inline(s)
                    } else if let d = r.detail {
                        Text(d).font(.caption).foregroundStyle(r.session != nil ? Brand.needsYou : .secondary).lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Needs you's inline answers: a refused tool's Allow and Always Allow, or the question's first choices and
    /// Dismiss.
    @ViewBuilder
    private func inline(_ s: SessionInfo) -> some View {
        HStack(spacing: 6) {
            if s.state == "blocked" {
                Button("Allow") { act(s) { _ = await app.runAndReport("session.allow", jsonOf(("id", s.id))) } }
                    .buttonStyle(.borderedProminent)
                if !app.alwaysAllowMissing {
                    Button("Always Allow") { act(s) { await app.allowAlways(session: s.id) } }.buttonStyle(.bordered)
                }
            } else {
                ForEach(Array((s.question?.options ?? []).prefix(2).enumerated()), id: \.offset) { _, o in
                    Button { act(s) { await answer(s, o) } } label: { Text(o).lineLimit(1) }.buttonStyle(.bordered)
                }
                Button { act(s) { try? await app.dismissQuestion(session: s.id) } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Dismiss")
            }
            Spacer(minLength: 0)
        }
        .controlSize(.mini)
        .tint(accent)
        .padding(.top, 3)
    }

    private func act(_ s: SessionInfo, _ work: @escaping () async -> Void) {
        answered.insert(s.id)
        Task { await work() }
    }

    private func answer(_ s: SessionInfo, _ option: String) async {
        do { _ = try await app.call("session.send", jsonOf(("id", s.id), ("text", option))) } catch {
            answered.remove(s.id)
            app.notSent(error)
        }
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
    }

    private func skeletonRows(_ n: Int, tall: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: tall ? 18 : 10) {
            ForEach(0..<max(n, 1), id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBar(width: i % 2 == 0 ? 180 : 140, height: 10)
                    if tall { SkeletonBar(width: 100, height: 8) }
                }
            }
        }
        .modifier(Shimmer())
    }

    // MARK: Ask

    @ViewBuilder
    private func askTile(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AskComposerCard(mode: mode)
            if size == .large {
                let recent = (data?.sessions ?? []).filter { $0.ask && !$0.archived }.sorted { $0.updated > $1.updated }
                if recent.isEmpty {
                    quiet(data?.sessions == nil ? "" : "Your questions show here.")
                } else {
                    Text("Recent questions").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(recent.prefix(max(1, TileMetrics.largeRows(height: Double(height)) - 3))) { s in
                        Button { navigate(.sessionChat(id: s.id, title: s.title)) } label: {
                            compactRow(TileRow(id: s.id, title: s.title, trailing: s.updatedDate.map { TimeText.at($0.timeIntervalSince1970) }))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Content

    private var content: TileContent {
        let d = data
        switch tile.id {
        case .needsYou: return needsYou(d)
        case .ask: return TileContent(number: "Ask", label: "Type or talk", empty: "")
        case .usage: return usage
        case .connection: return connection
        case .recentPlan:
            guard let all = d?.sessions else { return .loading("recent") }
            let list = HomeSessions.recent(all.filter { $0.space != "build" }, count: 12)
            return TileContent(number: "\(list.count)", label: list.count == 1 ? "recent session" : "recent sessions",
                               rows: list.map { sessionRow($0, dot: nil) }, empty: "No other Plan sessions yet.")
        case .facts:
            guard let p = d?.pending else { return .loading("to approve") }
            let list = p.supported ? p.entries : []
            return TileContent(number: "\(list.count)", label: "to approve",
                               rows: list.map { TileRow(id: $0.id, title: $0.title, detail: $0.reason, route: .factsToApprove) },
                               empty: "Nothing to approve.")
        case .today:
            guard let ev = d?.events else { return .loading("left today") }
            let events = MeetingsToday.remaining(ev)
            return TileContent(number: "\(events.count)", label: "left today",
                               rows: events.map { TileRow(id: $0.id, title: $0.title, detail: $0.whenText(), trailing: CalendarEvent.clock($0.start),
                                                          dot: $0.status == "live" ? Brand.running : nil, route: .meetings) },
                               empty: "Nothing more in the calendar today.")
        case .followups:
            guard let list = d?.followups else { return .loading("follow-ups") }
            return TileContent(number: "\(list.count)", label: list.count == 1 ? "follow-up" : "follow-ups",
                               rows: list.map { TileRow(id: $0.id, title: $0.title, route: .entry(id: $0.id)) }, empty: "No follow-ups waiting.")
        case .reminders:
            guard let r = d?.reminders else { return .loading("reminders") }
            let items = r.data.objects("reminders").enumerated().compactMap { i, o -> TileRow? in
                guard let t = o.string("title") ?? o.string("text") else { return nil }
                return TileRow(id: "\(i)", title: t, detail: o.string("due") ?? o.string("when"))
            }
            return TileContent(number: "\(items.count)", label: items.count == 1 ? "open reminder" : "open reminders", rows: items,
                               empty: r.speech.isEmpty ? "No open reminders." : r.speech)
        case .goals:
            guard let gs = d?.goals else { return .loading("active goals") }
            let active = gs.filter { $0.status == "active" }
            return TileContent(number: "\(active.count)", label: active.count == 1 ? "active goal" : "active goals",
                               rows: active.map { TileRow(id: $0.id, title: $0.title, detail: $0.lastProgress, trailing: $0.horizon.isEmpty ? nil : $0.horizon, route: .goals) },
                               empty: "No active goals.")
        case .meetingNotes:
            guard let ns = d?.notes else { return .loading("notes") }
            return TileContent(number: "\(ns.count)", label: ns.count == 1 ? "recent note" : "recent notes",
                               rows: ns.map { TileRow(id: $0.id, title: $0.title, detail: $0.preview, trailing: String($0.date.prefix(10)),
                                                      route: .meetingNote(id: $0.id, title: $0.title)) },
                               empty: "No meeting notes yet.")
        case .working:
            guard let all = d?.sessions else { return .loading("working") }
            let list = HomeSessions.working(all).filter { $0.space == "build" }
            return TileContent(number: "\(list.count)", label: "working", rows: list.map { sessionRow($0, dot: Brand.running) },
                               empty: SessionFilter.working.empty)
        case .factories:
            guard let fs = d?.factories else { return .loading("factories") }
            let running = fs.filter(\.isRunning).count
            return TileContent(number: "\(running)", label: running == 1 ? "factory running" : "factories running",
                               rows: fs.map { f in
                                   TileRow(id: f.id, title: f.name, detail: FactoryLine.text(f),
                                           dot: FactoryLine.needsYou(f) ? Brand.needsYou : f.isRunning ? Brand.running : nil,
                                           route: .factoryBoard(id: f.id, name: f.name))
                               },
                               empty: "No factories in this project yet.")
        case .pullRequests:
            guard d?.reviews != nil || d?.myPRs != nil else { return .loading("reviews wait") }
            let reviews = d?.reviews ?? []
            let mine = d?.myPRs ?? []
            let rows = reviews.enumerated().map { i, r in
                TileRow(id: "r\(i)", title: r.string("title") ?? "Pull request", detail: "Review waits", dot: Brand.needsYou.opacity(0.9),
                        route: r.int("id").map { .pullRequest(id: $0, title: r.string("title") ?? "Pull request") } ?? .pullRequests)
            } + mine.map { p in
                TileRow(id: "p\(p.id)", title: p.title, detail: p.draft ? "Draft" : p.openThreads > 0 ? "\(p.openThreads) open comments" : "Yours, open",
                        trailing: "#\(p.id)", dot: Brand.running, route: .pullRequest(id: p.id, title: p.title))
            }
            return TileContent(number: "\(reviews.count)", label: reviews.count == 1 ? "review waits" : "reviews wait", rows: rows,
                               empty: "No reviews wait, and none of yours are open.")
        case .myWork:
            guard let list = d?.myWork else { return .loading("assigned to you") }
            return TileContent(number: "\(list.count)", label: "assigned to you",
                               rows: list.map { TileRow(id: "\($0.id)", title: $0.title, detail: $0.state, trailing: "#\($0.id)", route: .workItem(id: $0.id)) },
                               empty: "Nothing is assigned to you.")
        case .latestBuild:
            guard let builds = d?.builds else { return .loading("latest build") }
            guard let latest = builds.first else { return TileContent(number: "–", label: "no builds yet", empty: "No builds yet.") }
            let st = BuildProgress.earlierStatus(latest)
            let color: Color? = st.failed ? Brand.needsYou : st.running ? Brand.running : st.done ? Brand.done : nil
            return TileContent(number: latest.number.map { "#\($0)" } ?? "–", label: st.words.lowercased(),
                               rows: builds.map { b in
                                   let s = BuildProgress.earlierStatus(b)
                                   return TileRow(id: b.id, title: b.title, detail: [s.words, b.label()].compactMap { $0 }.joined(separator: " · "),
                                                  trailing: b.number.map { "#\($0)" },
                                                  dot: s.failed ? Brand.needsYou : s.running ? Brand.running : s.done ? Brand.done : nil, route: .test)
                               },
                               empty: "No builds yet.", numberDot: color)
        case .backlog:
            guard let list = d?.backlog else { return .loading("open items") }
            return TileContent(number: "\(list.count)", label: list.count == 1 ? "open item" : "open items",
                               rows: list.map { TileRow(id: "\($0.id)", title: $0.title, detail: $0.state, trailing: "#\($0.id)", route: .workItem(id: $0.id)) },
                               empty: "The backlog is empty.")
        case .outside:
            guard let list = d?.outside else { return .loading("outside") }
            return TileContent(number: "\(list.count)", label: list.count == 1 ? "outside session" : "outside sessions",
                               rows: list.map { TileRow(id: $0.id, title: $0.title, detail: $0.originTitle, route: .outsideSession(id: $0.id, title: $0.title)) },
                               empty: "No sessions from the terminal or Claude desktop.")
        }
    }

    private func sessionRow(_ s: SessionInfo, dot: Color?) -> TileRow {
        TileRow(id: s.id, title: s.title, detail: RecentSessions.stateLine(s),
                trailing: s.updatedDate.map { TimeText.at($0.timeIntervalSince1970) },
                dot: s.needsYou ? Brand.needsYou : dot, route: .sessionChat(id: s.id, title: s.title))
    }

    private func needsYou(_ d: HomeData?) -> TileContent {
        guard d?.sessions != nil || d?.factories != nil else { return .loading("wait for you") }
        let waiting = HomeSessions.waiting(d?.sessions ?? []).filter { ($0.space == "build") == (mode == .build) && !answered.contains($0.id) }
        let asking = mode == .build ? (d?.factories ?? []).filter(FactoryLine.needsYou) : []
        let rows = waiting.map { s in
            TileRow(id: s.id, title: s.title, detail: s.question?.text ?? s.waitsFor ?? RecentSessions.status(s),
                    dot: Brand.needsYou, route: .sessionChat(id: s.id, title: s.title), session: s)
        } + asking.map { f in
            TileRow(id: "f" + f.id, title: f.name, detail: FactoryLine.text(f), dot: Brand.needsYou, route: .factoryBoard(id: f.id, name: f.name))
        }
        let n = rows.count
        return TileContent(number: n == 0 ? "✓" : "\(n)", label: n == 0 ? "nothing waits" : "wait for you", rows: rows,
                           empty: "Nothing waits for you ✓", urgent: n > 0)
    }

    private var usage: TileContent {
        guard let u = app.usage else { return TileContent(number: "–", label: "nothing reported yet", empty: "Nothing reported yet.") }
        let top = u.windows.max { ($0.percent ?? 0) < ($1.percent ?? 0) }
        return TileContent(number: top?.percent.map { "\($0)%" } ?? "–", label: top?.title ?? "nothing reported yet",
                           rows: u.windows.map { w in
                               TileRow(id: w.id, title: w.title, detail: w.resetsAt.map { "Resets \(TimeText.at($0))" },
                                       trailing: w.percent.map { "\($0)%" }, dot: w.nearlyFull ? Brand.waiting : Brand.done)
                           },
                           empty: "Nothing reported yet: it shows after \(u.brain)'s next turn.", numberDot: top?.nearlyFull == true ? Brand.waiting : nil)
    }

    private var connection: TileContent {
        let on = app.connection.state.isConnected
        let mac = app.connection.pairedMacName ?? "No Mac"
        var rows = [TileRow(id: "mac", title: mac, detail: MacStatus.text(app.connection.active ?? StoredPairing(macName: mac, hosts: [], port: 0, fingerprint: "", token: ""),
                                                                      isActive: true, app.connection.state),
                            dot: on ? Brand.done : Color.secondary, route: .connection)]
        rows.append(TileRow(id: "scope", title: app.currentScopeTitle, detail: "Project on this phone", route: .projects))
        if let h = app.connection.lastHello {
            if let i = h.instance { rows.append(TileRow(id: "instance", title: i.name, detail: "Instance", route: .instances)) }
            rows.append(TileRow(id: "version", title: "MindWheel \(h.version)", detail: h.brain))
        }
        return TileContent(number: on ? "Online" : "Offline", label: mac, rows: rows, empty: "", numberDot: on ? Brand.done : Color.secondary)
    }
}

// MARK: Add a tile

/// The tiles not on this Home, grouped, each with a line about it, a live preview at its real size and its sizes.
private struct AddTileSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigate) private var navigate
    let mode: Mode
    @State private var sizes: [TileId: TileSize] = [:]
    @State private var data: HomeData?

    var body: some View {
        let layout = app.home(mode)
        let addable = layout.addable.filter { $0 != .goals || app.structure.sections(.plan).contains { $0.id == "goals" } }
        let groups = ["Both modes", mode.title].map { g in (g, addable.filter { $0.group == g }) }.filter { !$0.1.isEmpty }
        NavigationStack {
            List {
                if addable.isEmpty { ListEmptyState(text: "Every tile is on Home already.", systemImage: "checkmark.circle") }
                ForEach(groups, id: \.0) { g, ids in
                    Section(g) {
                        ForEach(ids) { id in row(id) }
                    }
                }
                Section {
                    Button("Reset Home to default") {
                        var l = layout
                        l.reset()
                        app.setHome(l)
                        dismiss()
                    }
                    .disabled(layout.isStandard)
                    Button("Customise tabs and strips…") {
                        dismiss()
                        navigate(.customise)
                    }
                } footer: {
                    Text("Kept on this phone, for this Mac and mode.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(ModeBackdrop(mode: mode))
            .navigationTitle("Add a tile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                data = (try? await CacheUse.$current.withValue(.cacheOnly) { await HomeData.load(app, tiles: Set(addable)) })
                data = await HomeData.load(app, tiles: Set(addable))
            }
        }
        .tint(Brand.accent(mode))
    }

    private func row(_ id: TileId) -> some View {
        let size = sizes[id] ?? id.defaultSize(mode)
        return VStack(alignment: .leading, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(id.title).font(.body.weight(.medium))
                    Text(id.about).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } icon: { Image(systemName: id.symbol).foregroundStyle(Brand.accent(mode)) }
            TilePreview(tile: Tile(id, size), data: data, mode: mode)
            FlowLayout(spacing: 8) {
                ForEach(id.sizes, id: \.self) { s in ChoicePill(s.title, selected: s == size) { withAnimation(.mindwheel) { sizes[id] = s } } }
                Button {
                    var l = app.home(mode)
                    l.add(id, size: size)
                    app.setHome(l)
                } label: { Label("Add", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 6)
    }
}

/// A tile at the size it will have on Home, for the width the sheet has.
private struct TilePreview: View {
    let tile: Tile
    let data: HomeData?
    let mode: Mode
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 320

    var body: some View {
        let cols = 2
        let s = TileMetrics.size(tile.size, width: Double(width), columns: cols, spacing: 12, textScale: TileText.scale(typeSize))
        TileView(tile: tile, data: data, mode: mode)
            .frame(width: s.width, height: s.height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Ask MindWheel on Home: write or talk, and the Ask MindWheel screen opens with it, in the mode's space.
struct AskComposerCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    var mode: Mode = .plan
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                BrandMark(size: 22)
                Text("Ask MindWheel").font(Typeface.heading(16, relativeTo: .headline))
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask anything…", text: $text, axis: .vertical)
                    .lineLimit(1...3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Brand.hairline) }
                    .submitLabel(.send)
                    .onSubmit(send)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        app.askHandoff = .voice
                        navigate(.newSession(space: mode.rawValue))
                    } label: {
                        Image(systemName: "waveform.circle.fill").font(.title).foregroundStyle(Brand.accent(mode))
                    }
                    .accessibilityLabel("Talk live")
                } else {
                    Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.title).foregroundStyle(Brand.accent(mode)) }
                        .accessibilityLabel("Send")
                }
            }
            .disabled(app.sendLock != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        app.askHandoff = .text(t)
        text = ""
        navigate(.newSession(space: mode.rawValue))
    }
}
