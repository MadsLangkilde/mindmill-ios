import XCTest
@testable import MindWheelCore

final class AsksTests: XCTestCase {
    func testYesNoQuestionsGetButtons() {
        XCTAssertEqual(YesNo.options("Should I merge it into main?", given: []), ["Yes", "No"])
        XCTAssertEqual(YesNo.options("The tests pass. Do you want me to open a pull request?", given: []), ["Yes", "No"])
        XCTAssertEqual(YesNo.options("Move it to Done (yes/no)", given: []), ["Yes", "No"])
        XCTAssertEqual(YesNo.options("Which database should it use?", given: []), [])
        XCTAssertEqual(YesNo.options("Should it use Postgres or SQLite?", given: []), [], "a choice between two isn't yes or no")
        XCTAssertEqual(YesNo.options("Should I go on?", given: ["Go on", "Stop"]), ["Go on", "Stop"], "the Mac's options win")
        XCTAssertEqual(YesNo.options("", given: []), [])
    }

    func testTrackerAskParsesAndAnswers() throws {
        let o = JSON.parse("""
        {"workItem": 4211, "title": "Apple Pay in checkout", "type": "Product Backlog Item", "event": "start", "current": "New",
         "suggested": "Active", "states": [{"name": "New", "category": "Proposed"}, {"name": "Active", "category": "InProgress"},
         {"name": "Resolved", "category": "Resolved"}, {"name": "Removed", "category": "Removed"}],
         "question": "Implementation started on #4211. Move it on the board?",
         "remember": [{"title": "Every time for PBIs in Shop"}, {"title": "Every time for PBIs tagged web in Shop", "tag": "web"}],
         "reason": "No rule for PBIs in Shop yet.", "tracker": "Azure DevOps"}
        """)?.object
        let ask = try XCTUnwrap(TrackerAsk.parse(o))
        XCTAssertEqual(ask.suggested, "Active")
        XCTAssertEqual(ask.otherStates, ["Active", "Resolved"], "not the current one, not Removed")
        XCTAssertEqual(ask.rememberChoices.count, 3)
        let move = TrackerAsk.params(session: "s9", state: "Active", choice: 2, ask: ask)
        XCTAssertEqual(move.string("state"), "Active")
        XCTAssertEqual(move.string("remember"), "always")
        XCTAssertEqual(move.string("tag"), "web")
        let leave = TrackerAsk.params(session: "s9", state: nil, choice: 0, ask: ask)
        XCTAssertEqual(leave.bool("leave"), true)
        XCTAssertEqual(leave.string("remember"), "once")
        XCTAssertNil(leave.string("tag"))

        var session = SessionInfo.parse(jsonOf(("id", "s9"), ("state", "idle"), ("needsYou", false), ("trackerAsk", JSON.object(o!))))
        XCTAssertTrue(session.needsYou, "a tracker ask counts as Needs you")
        session.archived = true
        XCTAssertFalse(session.needsYou)
    }

    func testTrackerAskOffersTheBoardColumn() throws {
        let o = JSON.parse("""
        {"workItem": 7311, "title": "Login fails offline", "type": "Bug", "event": "pr", "current": "In Progress",
         "suggested": "Resolved", "column": "Active", "suggestedColumn": "In PR", "tracker": "Azure DevOps",
         "columns": [{"name": "New", "state": "New"}, {"name": "Active", "state": "In Progress"}, {"name": "In PR", "state": "In Progress"},
                     {"name": "Resolved", "state": "Resolved"}],
         "states": [{"name": "New", "category": "Proposed"}, {"name": "In Progress", "category": "InProgress"}]}
        """)?.object
        let ask = try XCTUnwrap(TrackerAsk.parse(o))
        XCTAssertEqual(ask.header, "Move #7311 on the board?")
        XCTAssertEqual(ask.context, "Bug · In Progress · column Active · Azure DevOps")
        XCTAssertEqual(ask.happened, "A pull request was made")
        XCTAssertEqual(ask.primary, .column("In PR"))
        XCTAssertEqual(ask.title(.column("In PR")), "Move to In PR (stays In Progress)")
        XCTAssertEqual(ask.title(.column("Resolved")), "Move to Resolved")
        XCTAssertEqual(ask.title(.state("Resolved")), "Set to Resolved")
        XCTAssertEqual(ask.otherColumns, ["New", "In PR", "Resolved"])
        let move = TrackerAsk.params(session: "s", target: .column("In PR"), choice: 0, ask: ask)
        XCTAssertEqual(move.string("column"), "In PR")
        XCTAssertNil(move.string("state"))
        XCTAssertNil(move.bool("leave"))
        XCTAssertEqual(TrackerAsk.dismiss(session: "s").bool("dismiss"), true)

        var noBoard = ask
        noBoard.suggestedColumn = nil
        noBoard.columns = []
        noBoard.column = nil
        XCTAssertEqual(noBoard.primary, .state("Resolved"))
        XCTAssertEqual(noBoard.context, "Bug · In Progress · Azure DevOps")
    }

    func testNeedsYouNeverOpensOntoNothing() {
        var s = SessionInfo(id: "s1", state: "waiting", needsYouFlag: true)
        XCTAssertEqual(NeedsYouAnswer.of(s, answerable: true, lastReply: "Pick one"), .shown)
        XCTAssertEqual(NeedsYouAnswer.of(s, answerable: false, lastReply: "I've finished the plan. Shall I start on it?"),
                       .question(text: "I've finished the plan. Shall I start on it?", options: ["Yes", "No"]))
        s.question = SessionQuestion(text: "Which colour?", options: ["Teal", "Violet"])
        XCTAssertEqual(NeedsYouAnswer.of(s, answerable: false, lastReply: nil), .question(text: "Which colour?", options: ["Teal", "Violet"]))
        s.question = nil
        if case let .question(text, options) = NeedsYouAnswer.of(s, answerable: false, lastReply: nil) {
            XCTAssertFalse(text.isEmpty, "prose with a reply field, never nothing")
            XCTAssertEqual(options, [])
        } else { XCTFail() }
        s.busy = true
        XCTAssertEqual(NeedsYouAnswer.of(s, answerable: false, lastReply: nil), .none)
    }

    func testUnknownLandingsShowNoChip() {
        XCTAssertNil(Landing.known(jsonOf(("state", "unknown"), ("title", "Not known"))))
        XCTAssertNil(Landing.known(jsonOf(("state", "pushed"), ("title", "Not known"))))
        XCTAssertNotNil(Landing.known(jsonOf(("state", "main"), ("title", "In main"))))
        let s = SessionInfo.parse(jsonOf(("id", "s1"), ("landing", JSON.object(jsonOf(("state", "unknown"), ("title", "Not known"))))))
        XCTAssertNil(s.landing)
    }

    func testWorkingCardsPulseOrSayWhatTheyWaitFor() {
        let board = FactoryBoard.parse(JSON.parse("""
        {"factory": {"id": "f1", "name": "Night shift", "status": "running"},
         "lanes": [{"id": "working", "title": "Working", "cards": [
            {"workItem": 1, "title": "A", "lane": "working", "busy": true, "landing": {"state": "unknown", "title": "Not known"}},
            {"workItem": 2, "title": "B", "lane": "working", "busy": false, "now": "Running the test suite"},
            {"workItem": 3, "title": "C", "lane": "working", "busy": false, "waitsFor": "Waits for the test suite"},
            {"workItem": 4, "title": "D", "lane": "working", "busy": false}]},
          {"id": "review", "title": "In review", "cards": [
            {"workItem": 5, "title": "E", "lane": "review", "canFinish": true},
            {"workItem": 6, "title": "F", "lane": "review", "canFinish": true,
             "waits": {"kind": "question", "text": "Move #6 to Done?", "question": "q6"}}]}]}
        """)!.object!)
        XCTAssertEqual(board.card(1)?.activity, .working)
        XCTAssertNil(board.card(1)?.landing, "no Not known chip")
        XCTAssertEqual(board.card(2)?.activity, .waiting("Waiting · Running the test suite"))
        XCTAssertEqual(board.card(3)?.activity, .waiting("Waits for the test suite"))
        XCTAssertEqual(board.card(4)?.activity, .waiting("Waiting for its session to go on"))
        XCTAssertNil(board.card(5)?.activity)
        XCTAssertFalse(board.card(5)!.offersFinish, "merged items move to Done by themselves")
        XCTAssertTrue(board.card(6)!.offersFinish, "only where the factory asks")
    }
}

final class MacUpdateTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1000)

    func testCheckParses() {
        let c = MacUpdate.Check.parse(JSON.parse("""
        {"running": "2026.12.10", "available": true, "latest": {"version": "2026.12.18", "title": "Steadier phones",
         "notes": ["Reconnects quietly", "Violet Build"], "beta": false}, "canInstall": true, "state": "idle"}
        """)!.object!)
        XCTAssertEqual(c.latest?.version, "2026.12.18")
        XCTAssertEqual(c.latest?.notes.count, 2)
        XCTAssertTrue(c.canInstall)
        XCTAssertEqual(c.headline, "MindWheel 2026.12.18 is available")
        let none = MacUpdate.Check.parse(jsonOf(("running", "2026.12.18"), ("available", false), ("canInstall", true)))
        XCTAssertNil(none.latest)
        XCTAssertEqual(none.headline, "MindWheel 2026.12.18 is up to date")
        XCTAssertEqual(MacUpdate.confirmation(mac: "Studio"), "MindWheel on Studio restarts when the update is done. Sessions that are working stop; they carry on when you send them a message.")
        XCTAssertEqual(HelloInfo.parse(jsonOf(("name", "Studio"), ("appVersion", "2026.12.18"))).appVersion, "2026.12.18")
    }

    func testAnUpdateRunsRestartsAndIsDoneWhenTheNewVersionSaysHello() {
        var f = UpdateFlow()
        XCTAssertFalse(f.hidesOverlay)
        f.started("2026.12.18")
        XCTAssertTrue(f.showsScreen)
        XCTAssertTrue(f.hidesOverlay)
        f.progress(MacUpdate.Progress(version: "2026.12.18", phase: .downloading, fraction: 0.4, message: ""), now: t0)
        XCTAssertEqual(f.fraction, 0.4)
        XCTAssertEqual(f.title, "Downloading MindWheel 2026.12.18…")
        f.progress(MacUpdate.Progress(version: "2026.12.18", phase: .installing), now: t0)
        f.disconnected(now: t0)
        XCTAssertEqual(f.title, "Restarting MindWheel…", "a drop after installing is the restart")
        XCTAssertTrue(f.hidesOverlay, "no offline overlay for this restart")
        f.connected(running: "v2026.12.18")
        XCTAssertEqual(f.step, .done(version: "2026.12.18"))
        XCTAssertEqual(f.title, "MindWheel is updated to 2026.12.18")
        XCTAssertFalse(f.hidesOverlay)
        f.finish()
        XCTAssertFalse(f.showsScreen)
    }

    func testFailuresAreSaidPlainly() {
        var f = UpdateFlow()
        f.started("2026.12.18")
        f.progress(MacUpdate.Progress(version: "2026.12.18", phase: .failed, message: ""), now: t0)
        guard case let .failed(_, m) = f.step else { return XCTFail() }
        XCTAssertFalse(m.isEmpty)
        var slow = UpdateFlow()
        slow.started("2026.12.18")
        slow.progress(MacUpdate.Progress(version: "2026.12.18", phase: .restarting), now: t0)
        slow.tick(t0.addingTimeInterval(60))
        if case .restarting = slow.step {} else { XCTFail("still waiting") }
        slow.tick(t0.addingTimeInterval(MacUpdate.comeBackPatience + 1))
        if case .failed = slow.step {} else { XCTFail("gave up") }
        var old = UpdateFlow()
        old.started("2026.12.18")
        old.progress(MacUpdate.Progress(version: "2026.12.18", phase: .restarting), now: t0)
        old.connected(running: "2026.12.10")
        if case let .failed(_, m) = old.step { XCTAssertTrue(m.contains("2026.12.10")) } else { XCTFail() }
    }

}

final class QuietReplyTests: XCTestCase {
    func testWaitsForReplyIsQuietAndAskReplacesTheReplyText() {
        let s = SessionInfo.parse(jsonOf(("id", "x"), ("state", "idle"), ("needsYou", false), ("waitsForReply", "Shall I go on?")))
        XCTAssertEqual(s.waitsForReply, "Shall I go on?")
        XCTAssertEqual(s.needsYou, false)
        let q = SessionQuestion.parse(jsonOf(("text", "Here are three ways:\n1. A\n2. B\n3. C"), ("options", ["A", "B", "C"]), ("ask", "Which should I take?")))
        XCTAssertEqual(q?.text, "Which should I take?")
        XCTAssertEqual(q?.options, ["A", "B", "C"])
    }
}
