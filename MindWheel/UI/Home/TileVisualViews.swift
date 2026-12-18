import MindWheelCore
import SwiftUI

/// What a tile draws besides its number and rows.
enum TileVisual {
    case needs(NeedsYouSummary)
    case working([SessionInfo])
    case factories([Factory], done: [Int]?)
    /// Newest first, for the chosen target.
    case builds([Delivery])
    case prs([PRKind: Int])
    case usage(Usage)
    case today([CalendarEvent])
    case states([WorkItem])
    /// New per day over the last week.
    case spark([Int])
    case stats(StatsSummary?, TileOptions)
    case ring([Segment], legend: [(String, Int, Color)], color: [String: Color])

    /// The rows a wide tile lists under it.
    var wideRows: Int {
        switch self {
        case .needs, .spark: return 1
        default: return 0
        }
    }

    /// Its height on a wide tile when it doesn't take the room left.
    var wideHeight: CGFloat? {
        if case .needs = self { return 34 }
        return nil
    }

    /// Its height on a large tile, with rows under it; nil when it takes the whole tile.
    var largeHeight: CGFloat? {
        switch self {
        case .needs: return 34
        case .builds: return 104
        case .prs, .usage, .ring: return 100
        case .today: return 46
        case .states: return 66
        case .spark: return 52
        case .working, .factories, .stats: return nil
        }
    }
}

/// The small visual in a small tile's top corner.
struct TileMini: View {
    let visual: TileVisual
    let accent: Color

    var body: some View {
        switch visual {
        case .needs(let n):
            if n.total > 0 { KindStack(summary: n, size: 22) }
        case .working(let list):
            SpinningRing(count: list.count, lineWidth: 4).frame(width: 34, height: 34)
        case .factories(let fs, _):
            let c = LaneBar.counts(fs)
            RingChart(segments: LaneBar.segments(c, gap: 0.02), color: { ChartColors.lane(FactoryLane(rawValue: $0.key) ?? .done) }, lineWidth: 5)
                .frame(width: 34, height: 34)
                .accessibilityLabel(LaneBar.spoken(c))
        case .builds(let b):
            BuildStripView(chips: BuildStrip.chips(b, count: 5), slots: 5, square: 10)
        case .prs(let c):
            RingChart(segments: PRRing.segments(c), color: { ChartColors.pr(PRKind(rawValue: $0.key) ?? .open) }, lineWidth: 5)
                .frame(width: 34, height: 34)
        case .usage(let u):
            let top = u.windows.max { ($0.percent ?? 0) < ($1.percent ?? 0) }
            GaugeArc(fraction: Double(top?.percent ?? 0) / 100, color: top?.nearlyFull == true ? Brand.needsYou : accent, lineWidth: 5)
                .frame(width: 36, height: 36)
        case .today(let ev):
            DayTimelineView(events: ev, accent: accent, labels: false).frame(width: 72, height: 8)
        case .states(let items):
            let parts = StateBar.parts(items)
            SegmentBar(segments: Segments.make(parts), color: { s in ChartColors.series(parts.firstIndex { $0.0 == s.key } ?? 0, accent: accent) }, height: 8)
                .frame(width: 72)
        case .spark(let v):
            if v.contains(where: { $0 > 0 }) { LineChart(values: v, color: accent, filled: true).frame(width: 72, height: 28) }
        case .stats(let s, let o):
            if let s, s.knows(o.metric) { StatsChartView(summary: s.last(o.range), metric: o.metric, chart: o.chart, accent: accent, compact: true).frame(width: o.chart == .ring ? 34 : 76, height: 34) }
        case .ring(let segs, _, let colors):
            RingChart(segments: segs, color: { colors[$0.key] ?? accent }, lineWidth: 5).frame(width: 34, height: 34)
        }
    }
}

/// The visual of a wide or large tile.
struct TileBigVisual: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    let visual: TileVisual
    let size: TileSize
    let accent: Color
    var height: CGFloat = 0

    private var large: Bool { size == .large }

    var body: some View {
        switch visual {
        case .needs(let n): needs(n)
        case .working(let list): working(list)
        case .factories(let fs, let done): factories(fs, done: done)
        case .builds(let b): builds(b)
        case .prs(let c): prs(c)
        case .usage(let u): usage(u)
        case .today(let ev): today(ev)
        case .states(let items): states(items)
        case .spark(let v):
            if v.contains(where: { $0 > 0 }) {
                VStack(alignment: .leading, spacing: 2) {
                    LineChart(values: v, color: accent, filled: true)
                    Text("New in the last 7 days").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement()
                .accessibilityLabel("New per day, last 7 days: \(v.reduce(0, +)) in total")
            } else {
                Text("Nothing new this week").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        case .stats(let s, let o): stats(s, o)
        case .ring(let segs, let legend, let colors):
            HStack(spacing: 14) {
                RingChart(segments: segs, color: { colors[$0.key] ?? accent }, lineWidth: large ? 10 : 7)
                VStack(alignment: .leading, spacing: 4) { legendLines(legend) }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Needs you

    private func needs(_ n: NeedsYouSummary) -> some View {
        HStack(spacing: 10) {
            KindStack(summary: n, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(n.shown.map { "\($0.1) \($0.0.title)" }.joined(separator: " · ")).font(.caption.weight(.medium)).lineLimit(1)
                if let o = n.oldestText() { Text(o).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .animation(.mindwheel, value: n.total)
    }

    // MARK: Working

    private func working(_ list: [SessionInfo]) -> some View {
        let per: CGFloat = large ? 50 : 36
        let all = Int((height + 6) / per)
        let room = max(1, list.count > all ? Int((height - 20) / per) : all)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(list.prefix(room)) { s in
                Button { navigate(.sessionChat(id: s.id, title: s.title)) } label: { WorkingStrip(session: s, since: app.workingClock.started(s.id), compact: !large) }
                    .buttonStyle(.plain)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity.combined(with: .move(edge: .trailing))))
            }
            if list.count > room {
                Text(TileMetrics.more(total: list.count, shown: room) ?? "").font(.caption.weight(.medium)).foregroundStyle(accent)
            }
            Spacer(minLength: 0)
        }
        .animation(.mindwheel, value: list.map(\.id))
    }

    // MARK: Factories

    private func factories(_ fs: [Factory], done: [Int]?) -> some View {
        let spark = done.flatMap { $0.contains { $0 > 0 } ? $0 : nil }
        let perRow: CGFloat = large ? 44 : 24
        let room = max(1, Int((height - (spark != nil ? (large ? 70 : 30) : 0)) / perRow))
        return VStack(alignment: .leading, spacing: large ? 10 : 6) {
            ForEach(fs.prefix(room)) { f in
                let c = LaneBar.counts(f)
                Button { navigate(.factoryBoard(id: f.id, name: f.name)) } label: {
                    if large {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if f.isRunning { PulsingDot(size: 6) } else { StatusDot(color: Color.secondary.opacity(0.5), size: 6, glows: false) }
                                Text(f.name).font(.subheadline.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(f.statusTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            laneBar(c, height: 10)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(f.name).font(.caption.weight(.medium)).lineLimit(1).frame(width: 84, alignment: .leading)
                            laneBar(c, height: 9)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(f.name): \(LaneBar.spoken(c))")
            }
            if large { ChartLegend(items: FactoryLane.allCases.map { l in (l.title, LaneBar.counts(fs)[l] ?? 0, ChartColors.lane(l)) }.filter { $0.1 > 0 }, font: .caption2) }
            if !large || spark == nil { Spacer(minLength: 0) }
            if let spark {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(large ? "Done per day,\nlast \(spark.count) days" : "Done / day").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    BarChart(values: spark, color: Brand.done).frame(minHeight: large ? 40 : 18, maxHeight: large ? 140 : 18)
                }
                .frame(maxHeight: large ? .infinity : nil, alignment: .bottom)
                .accessibilityElement()
                .accessibilityLabel(ChartSpeech.perDay(.factoryDone, values: spark, dates: DayBuckets.dates(days: spark.count)))
            }
        }
    }

    private func laneBar(_ c: [FactoryLane: Int], height: CGFloat) -> some View {
        SegmentBar(segments: LaneBar.segments(c), color: { ChartColors.lane(FactoryLane(rawValue: $0.key) ?? .done) }, height: height)
    }

    // MARK: Builds

    private func builds(_ b: [Delivery]) -> some View {
        let latest = b.first
        return VStack(alignment: .leading, spacing: large ? 8 : 5) {
            GeometryReader { g in
                BuildStripView(chips: BuildStrip.chips(b), square: min(large ? 22 : 16, (g.size.width - 9 * 4) / 10))
            }
            .frame(height: large ? 22 : 16)
            if let latest {
                VStack(alignment: .leading, spacing: 1) {
                    Text(latest.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text([latest.number.map { "#\($0)" }, latest.versionLabel, latest.created.map { WaitAge.text(since: $0) + " ago" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if latest.isBuilding {
                    HStack(spacing: 6) {
                        WorkingBar(color: Brand.build).frame(width: 90)
                        Text(latest.step ?? "Building").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .transition(.opacity)
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.mindwheel, value: latest?.isBuilding)
    }

    // MARK: Pull requests

    private func prs(_ c: [PRKind: Int]) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RingChart(segments: PRRing.segments(c), color: { ChartColors.pr(PRKind(rawValue: $0.key) ?? .open) }, lineWidth: large ? 10 : 7)
                Text(verbatim: "\(c.values.reduce(0, +))").font(Typeface.number(large ? 22 : 16))
            }
            VStack(alignment: .leading, spacing: 3) {
                legendLines(PRKind.allCases.map { k in (k.title, c[k] ?? 0, ChartColors.pr(k)) })
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func legendLines(_ items: [(String, Int, Color)]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, it in
            HStack(spacing: 5) {
                Circle().fill(it.2).frame(width: 7, height: 7)
                Text(it.0).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 2)
                Text(verbatim: "\(it.1)").font(.caption.weight(.semibold).monospacedDigit())
            }
        }
    }

    // MARK: Usage

    private func usage(_ u: Usage) -> some View {
        let top = u.windows.max { ($0.percent ?? 0) < ($1.percent ?? 0) }
        return HStack(spacing: 14) {
            ZStack {
                GaugeArc(fraction: Double(top?.percent ?? 0) / 100, color: top?.nearlyFull == true ? Brand.needsYou : accent, lineWidth: large ? 10 : 7)
                Text(verbatim: top?.percent.map { "\($0)%" } ?? "–").font(Typeface.number(large ? 20 : 15))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(u.windows.prefix(large ? 4 : 2), id: \.id) { w in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Text(w.title).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(verbatim: w.percent.map { "\($0)%" } ?? "–").font(.caption.monospacedDigit())
                        }
                        if let r = w.resetsAt { Text("Resets \(TimeText.at(r))").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Today

    private func today(_ ev: [CalendarEvent]) -> some View {
        let upcoming = ev.first { $0.status == "live" } ?? ev.first
        return VStack(alignment: .leading, spacing: 6) {
            DayTimelineView(events: ev, accent: accent).frame(height: 26)
            if !large {
                if upcoming != nil {
                    ForEach(Array(ev.prefix(2).enumerated()), id: \.element.id) { i, n in
                        let live = n.status == "live"
                        HStack(spacing: 6) {
                            Text(live ? "Now" : i == 0 || ev.first?.status == "live" ? "Next" : "Then").font(.caption.weight(.semibold))
                                .foregroundStyle(live ? Brand.running : accent)
                            Text(n.title).font(.subheadline).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(verbatim: CalendarEvent.clock(n.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("Nothing more in the calendar today.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(upcoming.map { "Next: \($0.title) at \(CalendarEvent.clock($0.start))" } ?? "Nothing more today")
    }

    // MARK: Work items

    private func states(_ items: [WorkItem]) -> some View {
        let parts = StateBar.parts(items)
        let types = StateBar.types(items)
        let color: (String) -> Color = { k in ChartColors.series(parts.firstIndex { $0.0 == k } ?? 0, accent: accent) }
        return VStack(alignment: .leading, spacing: 6) {
            SegmentBar(segments: Segments.make(parts), color: { color($0.key) }, height: large ? 12 : 10)
            ChartLegend(items: parts.prefix(large ? 6 : 3).map { ($0.0, $0.1, color($0.0)) }, font: .caption2)
            if large || types.count > 1 {
                HStack(spacing: 10) {
                    ForEach(types.prefix(3), id: \.0) { t in
                        Label { Text(verbatim: "\(t.1)").font(.caption2.weight(.semibold)) } icon: {
                            Image(systemName: Self.typeSymbol(t.0)).font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(t.1) \(t.0)")
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    static func typeSymbol(_ type: String) -> String {
        let t = type.lowercased()
        if t.contains("bug") { return "ladybug" }
        if t.contains("task") { return "checkmark.square" }
        if t.contains("feature") || t.contains("epic") { return "star" }
        return "doc.text"
    }

    // MARK: Statistics

    @ViewBuilder
    private func stats(_ s: StatsSummary?, _ o: TileOptions) -> some View {
        if let s {
            let days = s.last(o.range)
            if !days.knows(o.metric) {
                Text("Update MindWheel on the Mac to count \(o.metric.title.lowercased()) here.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if o.chart == .ring {
                let metrics = StatsMetric.allCases.filter(days.knows)
                let parts = metrics.map { ($0.title, days.total($0)) }
                HStack(spacing: 14) {
                    StatsChartView(summary: days, metric: o.metric, chart: .ring, accent: accent)
                    if large || height > 60 {
                        VStack(alignment: .leading, spacing: 2) {
                            legendLines(parts.enumerated().filter { $0.element.1 > 0 }.prefix(large ? 7 : 3).map { ($0.element.0, $0.element.1, ChartColors.series($0.offset, accent: accent)) })
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    metricChart(days, o.metric, accent)
                    if large, let second = o.second, days.knows(second) {
                        metricChart(days, second, Brand.build == accent ? Brand.running : Brand.build)
                    }
                }
            }
        } else {
            ChartSkeleton(shape: o.chart == .ring ? .ring : .bars)
        }
    }

    private func metricChart(_ s: StatsSummary, _ m: StatsMetric, _ color: Color) -> some View {
        let v = s.series(m)
        let top = v.indices.max { v[$0] < v[$1] }
        return VStack(alignment: .leading, spacing: 3) {
            StatsChartView(summary: s, metric: m, chart: TileOptionsChart.current(visual), accent: color)
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text("\(m.title): \(s.total(m)) in \(s.days.count) days").lineLimit(1)
                if let top, v[top] > 0, let d = DayBuckets.date(s.dates[top]) {
                    Text("· most \(d.formatted(.dateTime.weekday(.abbreviated)))").lineLimit(1)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

private enum TileOptionsChart {
    static func current(_ v: TileVisual) -> StatsChart {
        if case .stats(_, let o) = v { return o.chart }
        return .bars
    }
}

/// One metric (or, as a ring, every metric's share) over the summary's days.
struct StatsChartView: View {
    let summary: StatsSummary
    let metric: StatsMetric
    let chart: StatsChart
    let accent: Color
    var compact = false

    var body: some View {
        let v = summary.series(metric)
        Group {
            switch chart {
            case .bars: BarChart(values: v, color: accent)
            case .line: LineChart(values: v, color: accent)
            case .area: LineChart(values: v, color: accent, filled: true)
            case .heatmap: HeatmapChart(grid: HeatmapGrid.make(values: v, dates: summary.dates), color: accent)
            case .ring:
                let metrics = StatsMetric.allCases.filter(summary.knows)
                RingChart(segments: Segments.make(metrics.map { ($0.rawValue, summary.total($0)) }, gap: 0.015),
                          color: { s in ChartColors.series(metrics.firstIndex { $0.rawValue == s.key } ?? 0, accent: accent) },
                          lineWidth: compact ? 5 : 9)
            }
        }
        .id("\(chart.rawValue)#\(metric.rawValue)#\(summary.days.count)")
        .accessibilityElement()
        .accessibilityLabel(chart == .ring
            ? ChartSpeech.shares(StatsMetric.allCases.filter(summary.knows).map { ($0.title, summary.total($0)) }, days: summary.days.count)
            : ChartSpeech.perDay(metric, values: v, dates: summary.dates))
    }
}

/// A session at work: a breathing dot, its title, its current step and how long it has worked, ticking.
struct WorkingStrip: View {
    let session: SessionInfo
    let since: Double?
    /// One line: the step beside the title.
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            PulsingDot(size: 7)
            if compact {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1).layoutPriority(1)
                    Text(step).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    Text(step).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let since {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(verbatim: WaitAge.clock(since: since, now: ctx.date))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, compact ? 4 : 5)
        .background(Brand.running.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var step: String {
        if let p = session.progress { return p.now.isEmpty ? p.headline : p.now }
        return RecentSessions.stateLine(session)
    }
}

extension TileId {
    /// Whether its placeholder takes a chart's shape rather than lines.
    var hasVisual: Bool { ![.needsYou, .working, .ask, .connection, .facts].contains(self) }

    var skeleton: ChartSkeleton.Shape {
        switch self {
        case .factories, .backlog, .myWork, .today: return .bar
        case .latestBuild: return .strip
        case .pullRequests, .usage, .goals, .outside: return .ring
        case .followups, .reminders, .recentPlan, .meetingNotes: return .line
        default: return .bars
        }
    }
}
