import XCTest
@testable import MindWheelCore

@MainActor
final class LoadsTests: XCTestCase {
    func testLastLoadedForgetsTheLeastRecentlyUsed() {
        let l = LastLoaded(max: 2)
        l["a"] = 1
        l["b"] = 2
        XCTAssertEqual(l["a"] as? Int, 1)
        l["c"] = 3
        XCTAssertNil(l["b"])
        XCTAssertEqual(l["a"] as? Int, 1)
        XCTAssertEqual(l["c"] as? Int, 3)
        l.clear()
        XCTAssertEqual(l.count, 0)
    }

    func testAsksDuringARunWaitForItAndRunOnce() async {
        let r = Reloads()
        var runs: [String] = []
        var release: CheckedContinuation<Void, Never>?
        let first = r.ask {
            await withCheckedContinuation { release = $0 }
            runs.append("first")
        }
        await Task.yield()
        let second = r.ask { runs.append("second") }
        let third = r.ask { runs.append("third") }
        XCTAssertTrue(r.isRunning)
        while release == nil { await Task.yield() }
        release?.resume()
        await first.value
        await second.value
        await third.value
        XCTAssertEqual(runs, ["first", "third"])
        XCTAssertFalse(r.isRunning)
        await r.ask { runs.append("later") }.value
        XCTAssertEqual(runs.last, "later")
    }

    func testABurstOfAsksIsOneRunAndTheNextWaitsItsTurn() async throws {
        let c = Coalesce(every: 0.2)
        var runs = 0
        for _ in 0..<5 { c.ask { runs += 1 } }
        XCTAssertTrue(c.isWaiting)
        while c.isWaiting { await Task.yield() }
        XCTAssertEqual(runs, 1)
        let start = Date()
        c.ask { runs += 1 }
        c.ask { runs += 1 }
        while c.isWaiting { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(runs, 2)
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 0.1)
    }

    func testABurstOfSessionEventsIsOneListLoadAfterItSettles() async throws {
        let c = Coalesce(every: 2, settle: 0.05)
        var loads = 0
        let start = Date()
        for i in 0..<12 {
            c.ask { loads += 1 }
            if i % 3 == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
        }
        while c.isWaiting { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(loads, 1, "one sessions.list for the whole burst")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.05, "it waited for the burst to settle")
        XCTAssertEqual(Coalesce.burst, 0.3)
    }

    func testACancelledRunNeverHappens() async throws {
        let c = Coalesce(every: 10)
        var runs = 0
        c.ask { runs += 1 }
        while c.isWaiting { await Task.yield() }
        c.ask { runs += 1 }
        c.cancel()
        XCTAssertFalse(c.isWaiting)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(runs, 1)
    }

    func testCancellationIsNotAProblem() {
        XCTAssertTrue(CancellationError().isCancellation)
        XCTAssertTrue(URLError(.cancelled).isCancellation)
        XCTAssertFalse(URLError(.timedOut).isCancellation)
        XCTAssertFalse(RemoteError(ErrorCode.offline, "").isCancellation)
    }

    func testTheEndIsLeftFarAndReachedClose() {
        XCTAssertTrue(ScrollEnd.atEnd(gap: 40, was: true))
        XCTAssertFalse(ScrollEnd.atEnd(gap: 80, was: true))
        XCTAssertFalse(ScrollEnd.atEnd(gap: 40, was: false))
        XCTAssertTrue(ScrollEnd.atEnd(gap: 3, was: false))
    }
}
