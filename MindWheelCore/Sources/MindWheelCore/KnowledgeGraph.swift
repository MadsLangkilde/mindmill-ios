import Foundation

/// The facts as dots and their links as lines: the layout maths for the fact graph.
public enum FactGraph {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
        func distance(_ o: Point) -> Double { hypot(x - o.x, y - o.y) }
    }

    /// An undirected link, stored with the smaller id first.
    public struct Edge: Equatable, Hashable, Sendable {
        public var a: String
        public var b: String
        public init(_ a: String, _ b: String) {
            if a <= b { self.a = a; self.b = b } else { self.a = b; self.b = a }
        }
    }

    /// The links of each fact as edges, each once, without self links, and (with `among`) only between those facts.
    public static func edges(_ links: [String: [String]], among: Set<String>? = nil) -> [Edge] {
        var set = Set<Edge>()
        for (a, others) in links {
            for b in others where a != b {
                if let among, !among.contains(a) || !among.contains(b) { continue }
                set.insert(Edge(a, b))
            }
        }
        return set.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
    }

    public static func neighbours(_ edges: [Edge]) -> [String: [String]] {
        var n: [String: [String]] = [:]
        for e in edges {
            n[e.a, default: []].append(e.b)
            n[e.b, default: []].append(e.a)
        }
        return n.mapValues { $0.sorted() }
    }

    /// How many links away each fact is from `id`, up to `depth`.
    public static func distances(from id: String, edges: [Edge], depth: Int) -> [String: Int] {
        let n = neighbours(edges)
        var dist = [id: 0]
        var frontier = [id]
        for d in 1...max(1, depth) {
            var next: [String] = []
            for f in frontier { for o in n[f] ?? [] where dist[o] == nil { dist[o] = d; next.append(o) } }
            frontier = next
        }
        return dist
    }

    public static func neighbourhood(of id: String, edges: [Edge], depth: Int) -> Set<String> {
        Set(distances(from: id, edges: edges, depth: depth).keys)
    }

    /// A force-directed layout (Fruchterman–Reingold with a pull to the middle), the same for the same facts and links.
    public static func layout(nodes: [String], edges: [Edge], iterations: Int? = nil) -> [String: Point] {
        let ids = Array(Set(nodes)).sorted()
        let n = ids.count
        guard n > 0 else { return [:] }
        if n == 1 { return [ids[0]: Point(0, 0)] }
        let index = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let links = edges.compactMap { e -> (Int, Int)? in
            guard let i = index[e.a], let j = index[e.b], i != j else { return nil }
            return (i, j)
        }
        let k = 60.0
        let start = k * sqrt(Double(n)) / 2
        var x = (0..<n).map { i -> Double in
            let r = start * sqrt(Double(i + 1) / Double(n))
            return r * cos(Double(i) * 2.399963)
        }
        var y = (0..<n).map { i -> Double in
            let r = start * sqrt(Double(i + 1) / Double(n))
            return r * sin(Double(i) * 2.399963)
        }
        let rounds = iterations ?? (n > 150 ? 120 : 250)
        var temperature = start / 2
        let cooling = temperature / Double(rounds + 1)
        var dx = [Double](repeating: 0, count: n), dy = [Double](repeating: 0, count: n)
        for _ in 0..<rounds {
            for i in 0..<n { dx[i] = 0; dy[i] = 0 }
            for i in 0..<n {
                for j in (i + 1)..<n {
                    var ddx = x[i] - x[j], ddy = y[i] - y[j]
                    var d2 = ddx * ddx + ddy * ddy
                    if d2 < 0.01 { ddx = 0.1 * Double(i - j); ddy = 0.1; d2 = ddx * ddx + ddy * ddy }
                    let f = k * k / d2
                    dx[i] += ddx * f; dy[i] += ddy * f
                    dx[j] -= ddx * f; dy[j] -= ddy * f
                }
            }
            for (i, j) in links {
                let ddx = x[i] - x[j], ddy = y[i] - y[j]
                let d = max(sqrt(ddx * ddx + ddy * ddy), 0.01)
                let f = d / k
                dx[i] -= ddx * f; dy[i] -= ddy * f
                dx[j] += ddx * f; dy[j] += ddy * f
            }
            for i in 0..<n {
                dx[i] -= x[i] * 0.05
                dy[i] -= y[i] * 0.05
                let len = sqrt(dx[i] * dx[i] + dy[i] * dy[i])
                if len > 0 {
                    let step = min(len, temperature)
                    x[i] += dx[i] / len * step
                    y[i] += dy[i] / len * step
                }
            }
            temperature = max(temperature - cooling, 0.5)
        }
        return Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, Point(x[$0], y[$0])) })
    }

    /// `id` in the middle, the facts one link away on a ring round it, two links away on the next ring, each placed
    /// near the fact that leads to it. Facts further away are left out.
    public static func radial(center id: String, edges: [Edge], depth: Int = 2, ring: Double = 120) -> [String: Point] {
        let dist = distances(from: id, edges: edges, depth: depth)
        let n = neighbours(edges)
        var points = [id: Point(0, 0)]
        var angle: [String: Double] = [id: 0]
        for d in 1...max(1, depth) {
            let level = dist.filter { $0.value == d }.map(\.key)
            guard !level.isEmpty else { break }
            let parentAngle = { (f: String) -> Double in
                (n[f] ?? []).filter { dist[$0] == d - 1 }.compactMap { angle[$0] }.min() ?? 0
            }
            let ordered = level.sorted { (parentAngle($0), $0) < (parentAngle($1), $1) }
            for (i, f) in ordered.enumerated() {
                let a = 2 * Double.pi * Double(i) / Double(ordered.count) - Double.pi / 2
                angle[f] = a
                points[f] = Point(cos(a) * ring * Double(d), sin(a) * ring * Double(d))
            }
        }
        return points
    }

    public static func bounds(_ points: [Point]) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        guard let f = points.first else { return nil }
        return points.reduce((f.x, f.y, f.x, f.y)) { b, p in (min(b.0, p.x), min(b.1, p.y), max(b.2, p.x), max(b.3, p.y)) }
    }

    /// Fits the layout into a view: the scale and centre that put every point inside `width`×`height` with `margin`
    /// around, never enlarging past `maxScale`.
    public static func fit(_ points: [Point], width: Double, height: Double, margin: Double = 40, marginX: Double? = nil,
                           maxScale: Double = 1.6) -> (scale: Double, cx: Double, cy: Double) {
        guard let b = bounds(points) else { return (1, 0, 0) }
        let w = max(b.maxX - b.minX, 1), h = max(b.maxY - b.minY, 1)
        let s = min((width - 2 * (marginX ?? margin)) / w, (height - 2 * margin) / h, maxScale)
        return (max(s, 0.05), (b.minX + b.maxX) / 2, (b.minY + b.maxY) / 2)
    }

    /// The point nearest to `at` within `radius`, if any.
    public static func hit(_ at: Point, in points: [String: Point], radius: Double) -> String? {
        let best = points.min { a, b in
            let da = a.value.distance(at), db = b.value.distance(at)
            return da != db ? da < db : a.key < b.key
        }
        guard let best, best.value.distance(at) <= radius else { return nil }
        return best.key
    }

    /// A tag's colour slot, the same on every run (Swift's own hash changes per launch).
    public static func colourSlot(_ tag: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        var h: UInt64 = 0xcbf29ce484222325
        for b in tag.lowercased().utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h % UInt64(count))
    }

    /// Where a label of `width` centred on `x` goes so that it stays inside `0…bounds`.
    public static func clampLabel(x: Double, width: Double, bounds: Double, inset: Double = 4) -> Double {
        let half = width / 2
        guard bounds - 2 * inset > width else { return bounds / 2 }
        return min(max(x, half + inset), bounds - half - inset)
    }

    /// A title short enough for a dot's label.
    public static func label(_ title: String, max: Int = 28) -> String {
        title.count > max ? String(title.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…" : title
    }
}
