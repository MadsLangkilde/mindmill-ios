import XCTest
@testable import MindWheelCore

final class KnowledgeGraphTests: XCTestCase {
    func testEdgesAreUndirectedAndOnce() {
        let e = FactGraph.edges(["b": ["a", "c", "b"], "a": ["b"], "c": ["z"]], among: ["a", "b", "c"])
        XCTAssertEqual(e, [FactGraph.Edge("a", "b"), FactGraph.Edge("b", "c")])
        XCTAssertEqual(FactGraph.edges(["c": ["z"]]).count, 1)
    }

    func testNeighbourhood() {
        let e = FactGraph.edges(["a": ["b"], "b": ["c"], "c": ["d"]])
        XCTAssertEqual(FactGraph.neighbourhood(of: "a", edges: e, depth: 1), ["a", "b"])
        XCTAssertEqual(FactGraph.neighbourhood(of: "a", edges: e, depth: 2), ["a", "b", "c"])
        XCTAssertEqual(FactGraph.distances(from: "b", edges: e, depth: 2), ["b": 0, "a": 1, "c": 1, "d": 2])
    }

    func testLayoutKeepsLinkedFactsCloseAndIsStable() {
        let nodes = ["a", "b", "c", "d", "e", "f"]
        let edges = FactGraph.edges(["a": ["b", "c"], "b": ["c"], "d": ["e"]])
        let p = FactGraph.layout(nodes: nodes, edges: edges)
        XCTAssertEqual(Set(p.keys), Set(nodes))
        XCTAssertTrue(p.values.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        let linked = p["a"]!.distance(p["b"]!)
        let apart = p["a"]!.distance(p["f"]!)
        XCTAssertLessThan(linked, apart)
        XCTAssertEqual(p, FactGraph.layout(nodes: nodes.reversed(), edges: edges), "the same facts give the same picture")
        for (i, x) in nodes.enumerated() { for y in nodes.dropFirst(i + 1) { XCTAssertGreaterThan(p[x]!.distance(p[y]!), 5) } }
        XCTAssertEqual(FactGraph.layout(nodes: [], edges: []), [:])
        XCTAssertEqual(FactGraph.layout(nodes: ["x"], edges: []), ["x": FactGraph.Point(0, 0)])
    }

    func testRadialPutsRingsRoundTheFact() {
        let edges = FactGraph.edges(["m": ["a", "b"], "a": ["c"], "c": ["far"]])
        let p = FactGraph.radial(center: "m", edges: edges, depth: 2, ring: 100)
        XCTAssertEqual(Set(p.keys), ["m", "a", "b", "c"])
        XCTAssertEqual(p["m"], FactGraph.Point(0, 0))
        XCTAssertEqual(p["a"]!.distance(p["m"]!), 100, accuracy: 0.001)
        XCTAssertEqual(p["c"]!.distance(p["m"]!), 200, accuracy: 0.001)
        XCTAssertEqual(FactGraph.radial(center: "lone", edges: []), ["lone": FactGraph.Point(0, 0)])
    }

    func testFitHitColourAndLabel() {
        let pts = [FactGraph.Point(-100, -50), FactGraph.Point(100, 50)]
        let f = FactGraph.fit(pts, width: 280, height: 500, margin: 40)
        XCTAssertEqual(f.scale, 1, accuracy: 0.001)
        XCTAssertEqual(f.cx, 0)
        XCTAssertEqual(FactGraph.fit([FactGraph.Point(0, 0)], width: 300, height: 300).scale, 1.6)
        let at = ["a": FactGraph.Point(0, 0), "b": FactGraph.Point(30, 0)]
        XCTAssertEqual(FactGraph.hit(FactGraph.Point(4, 3), in: at, radius: 10), "a")
        XCTAssertNil(FactGraph.hit(FactGraph.Point(15, 20), in: at, radius: 10))
        XCTAssertEqual(FactGraph.colourSlot("Auth", count: 10), FactGraph.colourSlot("auth", count: 10))
        XCTAssertTrue((0..<10).contains(FactGraph.colourSlot("payments", count: 10)))
        XCTAssertEqual(FactGraph.fit(pts, width: 400, height: 500, margin: 40, marginX: 100).scale, 1, accuracy: 0.001)
        XCTAssertEqual(FactGraph.clampLabel(x: 10, width: 100, bounds: 300), 54)
        XCTAssertEqual(FactGraph.clampLabel(x: 290, width: 100, bounds: 300), 246)
        XCTAssertEqual(FactGraph.clampLabel(x: 150, width: 100, bounds: 300), 150)
        XCTAssertEqual(FactGraph.clampLabel(x: 0, width: 400, bounds: 300), 150)
        XCTAssertEqual(FactGraph.label("short"), "short")
        XCTAssertEqual(FactGraph.label(String(repeating: "x", count: 40), max: 10).count, 10)
    }
}
