import XCTest
@testable import MindWheelCore

final class SessionProgressTests: XCTestCase {
    private func session(_ progress: String) -> SessionInfo {
        SessionInfo.parse(parseJSONObject(#"{"id":"s1","busy":true,"progress":\#(progress)}"#)!)
    }

    func testParsesFromSessionsList() {
        let p = session(#"{"steps":["Read the code"," Write the fix ","Run the tests"],"current":1,"now":" Editing Login.kt ","next":"Run the tests","done":false}"#).progress
        XCTAssertEqual(p, SessionProgress(steps: ["Read the code", "Write the fix", "Run the tests"], current: 1, now: "Editing Login.kt",
                                          next: "Run the tests", done: false))
    }

    func testMissingOrInvalidIsNil() {
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "s1"))).progress)
        XCTAssertNil(session("null").progress)
        XCTAssertNil(session(#""Step 2""#).progress)
        XCTAssertNil(session("[1,2]").progress)
        XCTAssertNil(session(#"{"current":0}"#).progress)
        XCTAssertNil(session(#"{"steps":"Read the code"}"#).progress)
    }

    func testFewerThanTwoStepsIsIgnored() {
        XCTAssertNil(session(#"{"steps":["Only one"],"current":0,"now":"x"}"#).progress)
        XCTAssertNil(session(#"{"steps":["Only one","  ",7,null],"current":0}"#).progress, "blank and non-string steps don't count")
        XCTAssertEqual(session(#"{"steps":["A",3,"B"],"current":1}"#).progress?.steps, ["A", "B"])
    }

    func testCurrentIsClamped() {
        XCTAssertEqual(session(#"{"steps":["A","B","C"],"current":9}"#).progress?.current, 2)
        XCTAssertEqual(session(#"{"steps":["A","B","C"],"current":-3}"#).progress?.current, 0)
        XCTAssertEqual(session(#"{"steps":["A","B","C"]}"#).progress?.current, 0)
        XCTAssertEqual(session(#"{"steps":["A","B","C"],"current":"1"}"#).progress?.current, 1)
    }

    func testEmptyNextIsNil() {
        XCTAssertNil(session(#"{"steps":["A","B"],"current":0,"next":"  "}"#).progress?.next)
        XCTAssertNil(session(#"{"steps":["A","B"],"current":0,"next":null}"#).progress?.next)
    }

    func testHeadline() {
        let p = SessionProgress(steps: ["Plan", "Write the fix", "Test", "Review", "Open a PR", "Merge"], current: 1, now: "Editing")
        XCTAssertEqual(p.headline, "Step 2 of 6 · Write the fix")
        var done = p
        done.done = true
        XCTAssertEqual(done.headline, "Done · 6 steps")
    }

    func testDetailSaysNowWhileBusyAndLastOtherwise() {
        let p = SessionProgress(steps: ["A", "B"], current: 0, now: "Reading Login.kt", next: "Write the fix")
        XCTAssertEqual(p.detail(busy: true), "Now: Reading Login.kt · Next: Write the fix")
        XCTAssertEqual(p.detail(busy: false), "Last: Reading Login.kt · Next: Write the fix")
        XCTAssertEqual(SessionProgress(steps: ["A", "B"], current: 0, now: "Reading").detail(busy: true), "Now: Reading")
        XCTAssertEqual(SessionProgress(steps: ["A", "B"], current: 0, next: "B").detail(busy: true), "Next: B")
        XCTAssertNil(SessionProgress(steps: ["A", "B"], current: 0).detail(busy: true))
    }

    func testDoneHasNoDetail() {
        let p = SessionProgress(steps: ["A", "B"], current: 1, now: "Finished", next: "Nothing", done: true)
        XCTAssertNil(p.detail(busy: false))
        XCTAssertNil(p.detail(busy: true))
    }

    func testStepStates() {
        let p = SessionProgress(steps: ["A", "B", "C"], current: 1)
        XCTAssertEqual((0..<3).map(p.state(of:)), [.done, .current, .later])
        var done = p
        done.done = true
        XCTAssertEqual((0..<3).map(done.state(of:)), [.done, .done, .done])
    }
}
