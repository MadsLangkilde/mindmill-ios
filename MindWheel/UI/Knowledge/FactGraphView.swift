import MindWheelCore
import SwiftUI

/// The facts as dots and their links as lines. Without `id`, every fact of the project; with it, that fact in the
/// middle and the facts up to two links away round it. Tap a dot to pick it (its neighbours light up), tap it again
/// or Open to read it; drag to move, pinch to zoom.
struct FactGraphView: View {
    @Environment(AppModel.self) private var app
    let id: String?

    struct Graph {
        var facts: [String: EntrySummary]
        var edges: [FactGraph.Edge]
        var points: [String: FactGraph.Point]
    }

    var body: some View {
        Loading(key: "\(id ?? "")#\(app.currentScope ?? "")") {
            try await load()
        } content: { graph, _ in
            FactGraphCanvas(graph: graph, center: id)
        }
        .navigationTitle(id == nil ? "Fact graph" : "Connections")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func load() async throws -> Graph {
        if let id { return try await around(id) }
        let facts = EntrySummary.list(try await app.call("entries.list", jsonOf(("scope", app.currentScope), ("section", "facts"), ("limit", 200))))
        let ids = facts.map(\.id)
        let docs = await KnowledgeCalls.links(app, of: ids)
        let edges = FactGraph.edges(docs.mapValues { $0.linked.map(\.id) }, among: Set(ids))
        let points = await Task.detached(priority: .userInitiated) { FactGraph.layout(nodes: ids, edges: edges) }.value
        return Graph(facts: Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), edges: edges, points: points)
    }

    private func around(_ id: String) async throws -> Graph {
        let doc = EntryDoc.parse(try await app.call("entry.get", jsonOf(("id", id))), id: id)
        var facts = [id: doc.asSummary]
        var links = [id: doc.linked.map(\.id)]
        for l in doc.linked { facts[l.id] = l }
        let near = await KnowledgeCalls.links(app, of: doc.linked.map(\.id))
        for (n, d) in near {
            links[n] = d.linked.map(\.id)
            for l in d.linked where facts[l.id] == nil { facts[l.id] = l }
        }
        let edges = FactGraph.edges(links)
        return Graph(facts: facts, edges: edges, points: FactGraph.radial(center: id, edges: edges, depth: 2))
    }
}

private struct FactGraphCanvas: View {
    @Environment(\.navigate) private var navigate
    let graph: FactGraphView.Graph
    let center: String?
    @State private var selected: String?
    @State private var scale: Double = 1
    @State private var baseScale: Double = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    static let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .brown, .indigo, .mint, .red]

    static func colour(_ tag: String?) -> Color {
        guard let tag else { return .secondary }
        return palette[FactGraph.colourSlot(tag, count: palette.count)]
    }

    var body: some View {
        let picked = selected ?? center
        let near = picked.map { FactGraph.neighbourhood(of: $0, edges: graph.edges, depth: 1) }
        VStack(spacing: 0) {
            controls
            if let s = selected, let f = graph.facts[s] { selection(f) }
            Divider()
            if graph.points.isEmpty {
                ListEmptyState(text: "No facts yet.", systemImage: "point.3.connected.trianglepath.dotted",
                               detail: "Facts and the links between them show here.")
                    .padding(.horizontal, 16)
                Spacer()
            } else {
                canvas(picked: picked, near: near)
            }
            legend
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 8) {
                Button { zoom(1 / 1.4) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel("Zoom out")
                Button { zoom(1.4) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel("Zoom in")
                Button("Fit") { withAnimation { scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero } }
                if center != nil { Button("Every fact") { navigate(.factGraph(id: nil)) } }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Text("\(graph.points.count) facts · \(graph.edges.count) links. Tap a dot to pick it, again to open it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func selection(_ f: EntrySummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(f.title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 8) {
                Button("Open") { navigate(.entry(id: f.id)) }.buttonStyle(.borderedProminent)
                if f.id != center { Button("Centre on it") { navigate(.factGraph(id: f.id)) }.buttonStyle(.bordered) }
                Button("Clear") { selected = nil }.buttonStyle(.borderless)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func canvas(picked: String?, near: Set<String>?) -> some View {
        GeometryReader { geo in
            let pts = Array(graph.points.values)
            let fit = FactGraph.fit(pts, width: geo.size.width, height: geo.size.height, margin: 64, marginX: 70)
            let k = fit.scale * scale
            let toScreen = { (p: FactGraph.Point) -> CGPoint in
                CGPoint(x: (p.x - fit.cx) * k + geo.size.width / 2 + offset.width, y: (p.y - fit.cy) * k + geo.size.height / 2 + offset.height)
            }
            Canvas { ctx, _ in
                for e in graph.edges {
                    guard let a = graph.points[e.a], let b = graph.points[e.b] else { continue }
                    let lit = near.map { $0.contains(e.a) && $0.contains(e.b) && (e.a == picked || e.b == picked) } ?? false
                    var path = Path()
                    path.move(to: toScreen(a))
                    path.addLine(to: toScreen(b))
                    ctx.stroke(path, with: .color(lit ? Brand.accent : Color.secondary.opacity(near == nil ? 0.45 : 0.18)), lineWidth: lit ? 2 : 1)
                }
                let labelAll = k > 1.1 || graph.points.count <= 20
                for (id, p) in graph.points.sorted(by: { $0.key < $1.key }) {
                    let s = toScreen(p)
                    let fact = graph.facts[id]
                    let dim = near.map { !$0.contains(id) } ?? false
                    let r: CGFloat = id == picked ? 9 : 6
                    let dot = Path(ellipseIn: CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2))
                    ctx.fill(dot, with: .color(Self.colour(fact?.tags.first).opacity(dim ? 0.25 : 1)))
                    if id == picked { ctx.stroke(dot, with: .color(.primary), lineWidth: 2) }
                    if labelAll || id == picked || (near?.contains(id) ?? false), let title = fact?.title {
                        Self.drawLabel(ctx, title, dim: dim, x: s.x, top: s.y + r + 4, width: geo.size.width)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in offset = CGSize(width: baseOffset.width + v.translation.width, height: baseOffset.height + v.translation.height) }
                .onEnded { _ in baseOffset = offset })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in scale = min(max(baseScale * v.magnification, 0.3), 6) }
                .onEnded { _ in baseScale = scale })
            .onTapGesture { location in
                let screen = graph.points.mapValues { p -> FactGraph.Point in
                    let s = toScreen(p)
                    return FactGraph.Point(s.x, s.y)
                }
                let hit = FactGraph.hit(FactGraph.Point(location.x, location.y), in: screen, radius: 22)
                if let hit, hit == selected {
                    navigate(.entry(id: hit))
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { selected = hit }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Fact graph: \(graph.points.count) facts, \(graph.edges.count) links")
        }
        .background(Brand.card)
        .clipped()
    }

    /// What the colours mean: a fact takes its first tag's colour.
    @ViewBuilder private var legend: some View {
        let tags = legendTags
        if !tags.isEmpty {
            Divider()
            FlowLayout(spacing: 10) {
                ForEach(tags, id: \.self) { t in
                    HStack(spacing: 4) {
                        Circle().fill(Self.colour(t)).frame(width: 8, height: 8)
                        Text(t).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 4) {
                    Circle().fill(Color.secondary).frame(width: 8, height: 8)
                    Text("no tag")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    /// A dot's label under it, wrapped to at most 40% of the graph's width and kept inside the graph.
    private static func drawLabel(_ ctx: GraphicsContext, _ title: String, dim: Bool, x: CGFloat, top: CGFloat, width: CGFloat) {
        let colour: Color = dim ? Color.secondary.opacity(0.5) : Color.primary
        let text = ctx.resolve(Text(FactGraph.label(title)).font(.caption2).foregroundStyle(colour))
        let size = text.measure(in: CGSize(width: width * 0.4, height: 200))
        let cx = FactGraph.clampLabel(x: x, width: size.width, bounds: width)
        ctx.draw(text, in: CGRect(x: cx - size.width / 2, y: top, width: size.width, height: size.height))
    }

    private var legendTags: [String] {
        var n: [String: Int] = [:]
        for f in graph.facts.values { if let t = f.tags.first { n[t, default: 0] += 1 } }
        return n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(12).map(\.key)
    }

    private func zoom(_ factor: Double) {
        withAnimation {
            scale = min(max(scale * factor, 0.3), 6)
            baseScale = scale
        }
    }
}
