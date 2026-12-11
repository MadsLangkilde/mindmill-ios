import XCTest
@testable import MindmillCore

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
