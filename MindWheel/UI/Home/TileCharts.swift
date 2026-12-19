import MindWheelCore
import SwiftUI

// Charts drawn natively for Home's tiles. Each grows in once when it first shows (bars grow, rings sweep, lines draw)
// and then holds still; only things that are live (a build building, sessions working, the time of day) keep moving.
// With reduced motion everything is simply there.

/// 0 → 1 once, when the chart first shows.
struct Reveal<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var p: Double = 0
    var delay: Double = 0
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        content(reduceMotion ? 1 : p)
            .onAppear {
                guard p == 0, !reduceMotion else { return }
                withAnimation(.easeOut(duration: 0.8).delay(delay)) { p = 1 }
            }
    }
}

enum ChartColors {
    static func lane(_ l: FactoryLane) -> Color {
        switch l {
        case .upNext: return Brand.waiting.opacity(0.45)
        case .working: return Brand.running
        case .needsYou: return Brand.attention
        case .review: return Brand.waiting
        case .done: return Brand.done
        }
    }

    static func build(_ c: BuildChip) -> Color {
        switch c {
        case .ok: return Brand.done
        case .failed: return Brand.error
        case .building: return Brand.build
        case .sent: return Brand.waiting.opacity(0.5)
        }
    }

    static func pr(_ k: PRKind) -> Color {
        switch k {
        case .waiting: return Brand.attention
        case .open: return Brand.waiting.opacity(0.55)
        case .approved: return Brand.done
        case .changes: return Brand.error
        }
    }

    static func needs(_ k: NeedsYouKind) -> Color {
        switch k {
        case .question: return Brand.attention
        case .refusal: return Brand.attention.opacity(0.62)
        case .workItem: return Brand.waiting
        case .factory: return Brand.running
        }
    }

    /// A steady palette for parts without a meaning of their own (work item states, metrics in a ring).
    static func series(_ i: Int, accent: Color) -> Color {
        let other = accent == Brand.build ? Brand.teal : Brand.build
        let all: [Color] = [accent, Brand.running, other, Brand.done, Brand.waiting, accent.opacity(0.45), other.opacity(0.45)]
        return all[i % all.count]
    }
}

// MARK: Shapes

/// Bars from the bottom, `values` 0…1; `part` picks which bars this shape draws (to colour the last one apart).
struct BarsShape: Shape {
    var values: [Double]
    var progress: Double
    var part: Part = .all

    enum Part { case all, last, allButLast }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let n = values.count
        guard n > 0 else { return p }
        let slot = r.width / CGFloat(n)
        let gap = min(max(slot * 0.25, 1), 6)
        let w = max(slot - gap, 1)
        for (i, v) in values.enumerated() {
            if part == .last && i != n - 1 { continue }
            if part == .allButLast && i == n - 1 { continue }
            let h = max(CGFloat(v * progress) * r.height, v > 0 ? 2 : 1)
            let rect = CGRect(x: r.minX + CGFloat(i) * slot + gap / 2, y: r.maxY - h, width: w, height: h)
            p.addRoundedRect(in: rect, cornerSize: CGSize(width: min(w / 2, 3), height: min(w / 2, 3)))
        }
        return p
    }
}

/// A line through `values` (0…1), or the area under it.
struct LineShape: Shape {
    var values: [Double]
    var closed = false
    var progress: Double = 1

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        guard !values.isEmpty else { return p }
        let pts: [CGPoint] = values.enumerated().map { i, v in
            let x = values.count == 1 ? r.midX : r.minX + r.width * CGFloat(i) / CGFloat(values.count - 1)
            return CGPoint(x: x, y: r.maxY - CGFloat(v * (closed ? progress : 1)) * (r.height - 2) - 1)
        }
        p.move(to: pts[0])
        for i in 1..<max(pts.count, 1) where i < pts.count {
            let a = pts[i - 1], b = pts[i]
            let mid = (a.x + b.x) / 2
            p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
        }
        if closed {
            p.addLine(to: CGPoint(x: pts.last!.x, y: r.maxY))
            p.addLine(to: CGPoint(x: pts[0].x, y: r.maxY))
            p.closeSubpath()
        }
        return p
    }
}

private func normalized(_ values: [Int]) -> [Double] {
    let most = Double(values.max() ?? 0)
    return values.map { most > 0 ? Double($0) / most : 0 }
}

// MARK: Charts

struct BarChart: View {
    let values: [Int]
    var color: Color

    var body: some View {
        let v = normalized(values)
        Reveal { p in
            ZStack {
                BarsShape(values: v, progress: p, part: .allButLast).fill(color.opacity(0.5))
                BarsShape(values: v, progress: p, part: .last).fill(color)
            }
        }
    }
}

struct LineChart: View {
    let values: [Int]
    var color: Color
    var filled = false

    var body: some View {
        let v = normalized(values)
        Reveal { p in
            ZStack {
                if filled {
                    LineShape(values: v, closed: true, progress: p)
                        .fill(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                }
                LineShape(values: v)
                    .trim(from: 0, to: p)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Slices of a ring that sweep in; a quiet track when there is nothing.
struct RingChart: View {
    let segments: [Segment]
    let color: (Segment) -> Color
    var lineWidth: CGFloat = 8

    var body: some View {
        Reveal { p in
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.14), lineWidth: lineWidth)
                ForEach(segments, id: \.key) { s in
                    Circle()
                        .trim(from: s.start * p, to: s.end * p)
                        .stroke(color(s), style: StrokeStyle(lineWidth: lineWidth, lineCap: segments.count > 1 ? .butt : .round))
                }
            }
            .rotationEffect(.degrees(-90))
            .padding(lineWidth / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A ring of one segment per running session that slowly turns while anything runs.
struct SpinningRing: View {
    let count: Int
    var color: Color = Brand.running
    var lineWidth: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = false

    var body: some View {
        RingChart(segments: Segments.equal(count), color: { _ in color }, lineWidth: lineWidth)
            .rotationEffect(.degrees(turn ? 360 : 0))
            .onAppear { spin() }
            .onChange(of: count) { _, _ in spin() }
    }

    private func spin() {
        guard !reduceMotion, count > 0, !turn else { return }
        withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) { turn = true }
    }
}

/// Days as cells, a column per week, Monday on top; darker for more.
struct HeatmapChart: View {
    let grid: HeatmapGrid
    var color: Color

    var body: some View {
        GeometryReader { g in
            let cols = max(grid.weeks.count, 1)
            let gap: CGFloat = 2
            let cell = max(2, min((g.size.width - gap * CGFloat(cols - 1)) / CGFloat(cols), (g.size.height - gap * 6) / 7))
            Reveal { p in
                HStack(alignment: .top, spacing: gap) {
                    ForEach(Array(grid.weeks.enumerated()), id: \.offset) { wi, week in
                        VStack(spacing: gap) {
                            ForEach(0..<7, id: \.self) { d in
                                let v = d < week.count ? week[d] : nil
                                RoundedRectangle(cornerRadius: min(3, cell / 3), style: .continuous)
                                    .fill(v == nil ? Color.clear : v == 0 ? Color.secondary.opacity(0.12) : color.opacity(0.25 + 0.75 * grid.level(v!)))
                                    .frame(width: cell, height: cell)
                                    .opacity(p >= Double(wi) / Double(cols) ? 1 : 0)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// A bar split into parts that grow in from the left.
struct SegmentBar: View {
    let segments: [Segment]
    let color: (Segment) -> Color
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            Reveal { p in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    ForEach(segments, id: \.key) { s in
                        Rectangle()
                            .fill(color(s))
                            .frame(width: max(0, CGFloat(s.end - s.start) * g.size.width * p - (segments.count > 1 ? 1.5 : 0)))
                            .offset(x: CGFloat(s.start) * g.size.width * p)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: height)
    }
}

/// The last builds as squares, oldest on the left; one that is building shimmers. Empty places are outlined.
struct BuildStripView: View {
    let chips: [BuildChip]
    var slots = 10
    var square: CGFloat = 14

    var body: some View {
        Reveal { p in
            HStack(spacing: max(2, square * 0.25)) {
                ForEach(0..<slots, id: \.self) { i in
                    let at = i - (slots - chips.count)
                    if at >= 0 {
                        let c = chips[at]
                        RoundedRectangle(cornerRadius: square * 0.28, style: .continuous)
                            .fill(ChartColors.build(c))
                            .frame(width: square, height: square)
                            .modifier(BuildingShimmer(on: c == .building))
                            .scaleEffect(p >= Double(i + 1) / Double(slots + 1) ? 1 : 0.2)
                            .opacity(p >= Double(i + 1) / Double(slots + 1) ? 1 : 0)
                    } else {
                        RoundedRectangle(cornerRadius: square * 0.28, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .frame(width: square, height: square)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(BuildStrip.spoken(chips))
    }
}

private struct BuildingShimmer: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.modifier(Shimmer()) } else { content }
    }
}

/// How much of a limit is used, as a three-quarter arc.
struct GaugeArc: View {
    let fraction: Double
    var color: Color
    var lineWidth: CGFloat = 8

    var body: some View {
        Reveal { p in
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color.secondary.opacity(0.14), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                Circle().trim(from: 0, to: 0.75 * min(max(fraction, 0), 1) * p)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }
            .rotationEffect(.degrees(135))
            .padding(lineWidth / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Today from morning to evening: meetings as blocks, and a marker where now is that moves with the clock.
struct DayTimelineView: View {
    let events: [CalendarEvent]
    var accent: Color
    var labels = true

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let t = DayTimeline.make(events, now: ctx.date)
            VStack(alignment: .leading, spacing: 3) {
                GeometryReader { g in
                    Reveal { p in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.12))
                            ForEach(t.blocks, id: \.id) { b in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(b.live ? Brand.running : accent.opacity(b.end < (t.now ?? 0) ? 0.35 : 0.85))
                                    .frame(width: max(3, CGFloat(b.end - b.start) * g.size.width) * p)
                                    .offset(x: CGFloat(b.start) * g.size.width)
                            }
                            if let n = t.now {
                                Capsule().fill(Color.primary).frame(width: 2, height: g.size.height + 6)
                                    .offset(x: CGFloat(n) * g.size.width - 1)
                                    .animation(.easeInOut(duration: 0.6), value: n)
                            }
                        }
                    }
                }
                if labels {
                    HStack {
                        Text(verbatim: "\(t.startHour):00")
                        Spacer()
                        Text(verbatim: "\(t.endHour):00")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// What waits for the user, as overlapping coral icons by kind.
struct KindStack: View {
    let summary: NeedsYouSummary
    var size: CGFloat = 26

    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(Array(summary.shown.enumerated()), id: \.element.0) { i, kc in
                Image(icon: kc.0.symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Brand.attention.opacity(1 - Double(i) * 0.14), in: Circle())
                    .overlay { Circle().strokeBorder(Color(uiColor: .systemBackground).opacity(0.9), lineWidth: 1.5) }
                    .zIndex(Double(10 - i))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(summary.shown.map { "\($0.1) \($0.0.title)" }.joined(separator: ", "))
    }
}

/// A legend: a dot, a name and a number per part; wraps whole.
struct ChartLegend: View {
    let items: [(String, Int, Color)]
    var font: Font = .caption

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 4) {
                    Circle().fill(it.2).frame(width: 7, height: 7)
                    Text(it.0).foregroundStyle(.secondary)
                    Text(verbatim: "\(it.1)").fontWeight(.semibold)
                }
                .font(font)
                .lineLimit(1)
            }
        }
    }
}

/// A placeholder in the chart's shape while it loads.
struct ChartSkeleton: View {
    enum Shape { case bars, ring, strip, bar, line }
    let shape: Shape

    var body: some View {
        Group {
            switch shape {
            case .bars:
                BarsShape(values: [0.4, 0.7, 0.5, 0.9, 0.6, 0.8, 0.5], progress: 1).fill(Color.secondary.opacity(0.14))
            case .ring:
                Circle().stroke(Color.secondary.opacity(0.14), lineWidth: 8).padding(4).aspectRatio(1, contentMode: .fit)
            case .strip:
                HStack(spacing: 4) { ForEach(0..<10, id: \.self) { _ in RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.14)).frame(width: 14, height: 14) } }
            case .bar:
                Capsule().fill(Color.secondary.opacity(0.14)).frame(height: 10)
            case .line:
                LineShape(values: [0.3, 0.6, 0.4, 0.8, 0.5, 0.7]).stroke(Color.secondary.opacity(0.18), lineWidth: 2)
            }
        }
        .modifier(Shimmer())
        .accessibilityHidden(true)
    }
}

/// A short bar with a light sliding along it while something works; still with reduced motion.
struct WorkingBar: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                Capsule().fill(color)
                    .frame(width: g.size.width * 0.35)
                    .offset(x: reduceMotion ? 0 : (on ? g.size.width * 0.65 : 0))
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { on = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: More visuals

/// Bars per day with their parts stacked (good and failed builds), the last day full strength.
struct StackedBarChart: View {
    let lines: [TileSeries.Line]
    /// Names under the columns when they are things (factories) rather than days.
    var columns: [String]? = nil
    let color: (Int) -> Color

    var body: some View {
        if let columns {
            named(columns)
        } else {
            chart
        }
    }

    /// One column per named thing: its count on top, its stack (never thinner than a few points, so a small one
    /// still shows) and its name wrapping underneath.
    private func named(_ columns: [String]) -> some View {
        let sums = columns.indices.map { i in lines.reduce(0) { $0 + (i < $1.values.count ? $1.values[i] : 0) } }
        let most = Double(max(sums.max() ?? 0, 1))
        return HStack(alignment: .bottom, spacing: 12) {
            ForEach(Array(columns.enumerated()), id: \.offset) { i, name in
                VStack(spacing: 4) {
                    Text(verbatim: "\(sums[i])").font(.caption.weight(.semibold).monospacedDigit())
                    GeometryReader { g in
                        let floor: CGFloat = sums[i] > 0 ? 12 : 0
                        let scale = max(CGFloat(Double(sums[i]) / most) * g.size.height, floor) / max(CGFloat(Double(sums[i]) / most) * g.size.height, 1)
                        VStack(spacing: 1) {
                            Spacer(minLength: 0)
                            ForEach(Array(lines.enumerated().reversed()), id: \.offset) { li, line in
                                let v = i < line.values.count ? line.values[i] : 0
                                if v > 0 {
                                    Rectangle().fill(color(li))
                                        .frame(height: max(2, CGFloat(Double(v) / most) * g.size.height * scale - 1))
                                }
                            }
                        }
                        .frame(width: min(g.size.width, 44))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .frame(maxWidth: .infinity)
                    }
                    .frame(minHeight: 30)
                    Text(name).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var chart: some View {
        let n = lines.map(\.values.count).max() ?? 0
        let sums = (0..<n).map { i in lines.reduce(0) { $0 + (i < $1.values.count ? $1.values[i] : 0) } }
        let most = Double(max(sums.max() ?? 0, 1))
        Reveal { p in
            GeometryReader { g in
                let slot = g.size.width / CGFloat(max(n, 1))
                let gap = columns == nil ? min(max(slot * 0.25, 1), 6) : slot - min(slot * 0.5, 40)
                let w = max(slot - gap, 1)
                ZStack(alignment: .bottomLeading) {
                    ForEach(0..<n, id: \.self) { i in
                        VStack(spacing: 1) {
                            ForEach(Array(lines.enumerated().reversed()), id: \.offset) { li, line in
                                let v = i < line.values.count ? line.values[i] : 0
                                if v > 0 {
                                    Rectangle().fill(color(li).opacity(i == n - 1 || columns != nil ? 1 : 0.75))
                                        .frame(height: max(1, CGFloat(Double(v) / most * p) * g.size.height - 1))
                                }
                            }
                        }
                        .frame(width: w)
                        .clipShape(RoundedRectangle(cornerRadius: min(w / 2, 3), style: .continuous))
                        .frame(height: g.size.height, alignment: .bottom)
                        .overlay(alignment: .bottom) {
                            if sums[i] == 0 { Capsule().fill(Color.secondary.opacity(0.18)).frame(width: w, height: 1.5) }
                        }
                        .offset(x: CGFloat(i) * slot + gap / 2)
                    }
                }
            }
        }
    }
}

/// One bar per part, from the bottom, with their names under them.
struct CategoryBars: View {
    let parts: [(String, Int, Color)]
    var values = true

    var body: some View {
        let most = Double(max(parts.map(\.1).max() ?? 0, 1))
        Reveal { p in
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        VStack(spacing: 3) {
                            if values { Text(verbatim: "\(part.1)").font(.caption2.weight(.semibold).monospacedDigit()).lineLimit(1) }
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(part.2.gradient)
                                .frame(height: max(2, CGFloat(Double(part.1) / most * p) * max(g.size.height - (values ? 32 : 18), 4)))
                            Text(part.0).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
        }
    }
}

/// Horizontal bars: a name, the bar and its number, a line each.
struct HorizontalBars: View {
    let parts: [(String, Int, Color)]
    var values = true
    var rowHeight: CGFloat = 22

    var body: some View {
        let most = Double(max(parts.map(\.1).max() ?? 0, 1))
        Reveal { p in
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    HStack(spacing: 8) {
                        Text(part.0).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(width: 86, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.10))
                                Capsule().fill(part.2.gradient).frame(width: max(part.1 > 0 ? 6 : 0, g.size.width * CGFloat(Double(part.1) / most * p)))
                            }
                        }
                        .frame(height: min(rowHeight * 0.45, 10))
                        if values {
                            Text(verbatim: "\(part.1)").font(.caption.weight(.semibold).monospacedDigit()).frame(minWidth: 18, alignment: .trailing)
                        }
                    }
                    .frame(height: rowHeight - 6)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A grid of dots, one per thing, coloured by what it is; outlined places where there is room for more.
struct WaffleGrid: View {
    let dots: [Color]
    var capacity: Int? = nil

    var body: some View {
        GeometryReader { g in
            let slots = max(capacity ?? dots.count, dots.count, 1)
            let (cols, size) = Self.fit(slots, in: g.size)
            let gap = size * 0.28
            let rows = Int(ceil(Double(slots) / Double(cols)))
            Reveal { p in
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: gap) {
                            ForEach(0..<cols, id: \.self) { c in
                                let i = r * cols + c
                                if i < slots {
                                    Group {
                                        if i < dots.count {
                                            Circle().fill(dots[i].gradient)
                                                .scaleEffect(p >= Double(i + 1) / Double(slots + 1) ? 1 : 0.2)
                                                .opacity(p >= Double(i + 1) / Double(slots + 1) ? 1 : 0)
                                        } else {
                                            Circle().strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                                        }
                                    }
                                    .frame(width: size, height: size)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Columns and dot size so `n` dots fill the room as fully as they can, 26 pt at most.
    static func fit(_ n: Int, in size: CGSize) -> (Int, CGFloat) {
        var best = (1, CGFloat(4))
        for cols in 1...max(n, 1) {
            let rows = CGFloat(Int(ceil(Double(n) / Double(cols))))
            let d = min(size.width / (CGFloat(cols) * 1.28), size.height / (rows * 1.28), 22)
            if d > best.1 { best = (cols, d) }
        }
        return best
    }
}

/// One value against its limit, as a bar.
struct ProgressBarView: View {
    let fraction: Double
    var color: Color
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { g in
            Reveal { p in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule().fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(height, g.size.width * CGFloat(min(max(fraction, 0), 1) * p)))
                        .shadow(color: color.opacity(0.4), radius: 4)
                }
            }
        }
        .frame(height: height)
    }
}
