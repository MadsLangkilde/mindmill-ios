import XCTest
@testable import MindWheelCore

final class FactoryBoardTests: XCTestCase {
    private let board = FactoryBoard.parse(parseJSONObject(#"""
    {"factory": {"id": "f1", "name": "Pixel", "status": "running", "lanes": {"working": 1, "needsYou": 1, "review": 1, "done": 0}},
     "summary": "Running: 1 of 3 places in use, 1 waits for you, 1 in review.",
     "rules": {"openPRs": true, "completePRs": true, "maxParallel": 3, "delivers": "Opens a pull request and completes it once it's approved."},
     "main": {"branch": "main", "inMain": [], "waiting": [5, 14], "branchOnly": [], "text": "Nothing this factory made is in main yet."},
     "checked": 1764400000,
     "lanes": [
       {"id": "done", "title": "Done", "caption": "Finished: merged, or closed", "count": 0, "cards": [], "empty": "Nothing yet."},
       {"id": "upNext", "title": "Up next", "caption": "What it takes next", "count": 22, "more": 2,
        "cards": [{"workItem": 20, "title": "Next one", "kind": "next", "lane": "upNext", "unassigned": true, "strategy": "Pair"}]},
       {"id": "needsYou", "title": "Needs you", "caption": "Waiting for your answer or OK", "count": 1,
        "cards": [{"workItem": 7, "title": "Glide", "kind": "task", "lane": "needsYou", "session": "s7", "active": true,
                   "waits": {"kind": "question", "question": "q1", "text": "Which easing?", "options": ["Ease out", "Linear"]}}]},
       {"id": "review", "title": "In review", "caption": "Pull request open", "count": 1,
        "cards": [{"workItem": 14, "title": "Chest", "kind": "task", "lane": "review", "active": false, "outcome": "Resolved",
                   "landing": {"state": "pullRequest", "title": "PR #17 open", "detail": "Pull request #17 waits to be merged.",
                               "main": "main", "inMain": false, "branch": "feature/14-chest",
                               "pr": {"number": 17, "url": "https://github.com/o/r/pull/17", "state": "open", "base": "main"}}},
                  {"title": "no number: skipped"}]},
       {"id": "working", "title": "Working", "caption": "Sessions building", "count": 1,
        "cards": [{"workItem": 9, "title": "Smooth", "kind": "task", "lane": "working", "busy": true, "bug": true,
                   "landing": {"state": "pullRequest", "title": "PR #16 open", "detail": "x", "main": "main",
                               "pr": {"number": 16, "state": "open", "base": "feature/1-buttons"}, "after": {"number": 5, "branch": "feature/1-buttons"}}}]}
     ]}
    """#)!)

    func testLanesComeInTheMacsOrderWithTheirCards() {
        XCTAssertEqual(board.lanes.map(\.id), FactoryBoard.laneOrder)
        XCTAssertEqual(board.name, "Pixel")
        XCTAssertEqual(board.needsYou, 1)
        XCTAssertEqual(board.lane("upNext")?.more, 2)
        XCTAssertEqual(board.lane("review")?.cards.map(\.workItem), [14])
        XCTAssertEqual(board.delivers, "Opens a pull request and completes it once it's approved.")
        XCTAssertEqual(board.main.waiting, [5, 14])
        XCTAssertEqual(board.lane("done")?.empty, "Nothing yet.")
    }

    func testACardSaysWhyItNeedsYouAndWhereItsCodeIs() throws {
        let q = try XCTUnwrap(board.card(7)?.waits)
        XCTAssertEqual(q.kind, "question")
        XCTAssertEqual(q.question, "q1")
        XCTAssertEqual(q.options, ["Ease out", "Linear"])
        XCTAssertEqual(q.title, "The factory asks you")
        XCTAssertEqual(board.card(7)?.line, "Asks: Which easing?")

        let chest = try XCTUnwrap(board.card(14))
        XCTAssertFalse(chest.active)
        let l = try XCTUnwrap(chest.landing)
        XCTAssertFalse(l.inMain)
        XCTAssertTrue(l.testOwnVersion)
        XCTAssertEqual(l.prNumber, 17)
        XCTAssertEqual(l.prUrl, "https://github.com/o/r/pull/17")
        XCTAssertEqual(l.branch, "feature/14-chest")
        XCTAssertEqual(board.card(9)?.landing?.after, 5)
        XCTAssertNil(board.card(9)?.landing?.prUrl)

        let next = try XCTUnwrap(board.card(20))
        XCTAssertFalse(next.isTask)
        XCTAssertTrue(next.unassigned)
        XCTAssertNil(next.landing)
    }

    func testABlockedCardSaysItNeedsAnOK() {
        let b = FactoryBoard.parse(parseJSONObject(#"{"lanes":[{"id":"needsYou","cards":[{"workItem":3,"title":"t","waits":{"kind":"blocked","text":"Bash(rm)"}}]}]}"#)!)
        XCTAssertEqual(b.card(3)?.line, "It needs your OK")
        XCTAssertEqual(b.card(3)?.waits?.title, "It needs your OK")
        XCTAssertEqual(FactoryBoard.parse(parseJSONObject(#"{"lanes":[{"id":"x","cards":[{"workItem":4,"waits":{"text":"Go?"}}]}]}"#)!).card(4)?.waits?.title,
                       "Its session asks you")
    }

    func testTheFactoryListSaysWhereItsWorkIs() {
        let f = Factory.parse(parseJSONObject(#"{"id": "f1", "name": "Pixel", "status": "running", "lanes": {"working": 2, "needsYou": 1}, "mainText": "In main: #3.", "scopes": ["shop-ios", {"id": "shop"}]}"#)!)
        XCTAssertEqual(f.lanes, ["working": 2, "needsYou": 1])
        XCTAssertEqual(f.mainText, "In main: #3.")
        XCTAssertEqual(f.scopes, ["shop-ios", "shop"])
        let c = FactoryControls.counts(f)
        XCTAssertEqual(c.needsYou, "1 needs you")
        XCTAssertEqual(c.others, ["2 working"])
        let quiet = Factory.parse(parseJSONObject(#"{"id": "f2", "tasks": [{"title": "a"}, {"title": "b"}]}"#)!)
        XCTAssertNil(FactoryControls.counts(quiet).needsYou)
        XCTAssertEqual(FactoryControls.counts(quiet).others, ["2 working"])
    }

    func testOnlyTheFactoriesOfTheProjectAreListed() {
        let scopes = [
            Scope(id: "shop", title: "Overview", project: "shop", wide: true), Scope(id: "shop-ios", title: "iOS", project: "shop"),
            Scope(id: "shop-web", title: "Web", project: "shop"), Scope(id: "blog", title: "Blog", project: "blog", wide: true),
        ]
        func f(_ id: String, _ s: [String]) -> Factory {
            var x = Factory.parse(parseJSONObject(#"{"id": "\#(id)"}"#)!)
            x.scopes = s
            return x
        }
        let all = [f("ios", ["shop-ios"]), f("web", ["shop-web"]), f("wide", ["shop"]), f("blog", ["blog"]), f("old", [])]
        XCTAssertEqual(Factory.relevant(all, scope: nil, allScopes: scopes).map(\.id), all.map(\.id))
        XCTAssertEqual(Factory.relevant(all, scope: "shop-ios", allScopes: scopes).map(\.id), ["ios", "wide", "old"])
        XCTAssertEqual(Factory.relevant(all, scope: "shop", allScopes: scopes).map(\.id), ["ios", "web", "wide", "old"])
        XCTAssertEqual(Factory.relevant(all, scope: "blog", allScopes: scopes).map(\.id), ["blog", "old"])
    }

    func testFiltersAndControlsFollowTheStatus() {
        var running = Factory.parse(parseJSONObject(#"{"id": "a", "status": "running"}"#)!)
        let asking = Factory.parse(parseJSONObject(#"{"id": "b", "status": "paused", "questions": [{"id": "q", "text": "?"}]}"#)!)
        XCTAssertEqual(FactoryControls.filtered([running, asking], "running").map(\.id), ["a"])
        XCTAssertEqual(FactoryControls.filtered([running, asking], "questions").map(\.id), ["b"])
        XCTAssertEqual(FactoryControls.filtered([running, asking], nil).count, 2)
        XCTAssertEqual(FactoryControls.buttons("windingDown").map(\.title), ["Keep Running", "Stop Now"])
        XCTAssertEqual(FactoryControls.buttons("windingDown").map(\.action), ["factory.start", "factory.stop"])
        XCTAssertEqual(FactoryControls.buttons("paused").map(\.title), ["Resume", "Stop"])
        running.status = "never"
        XCTAssertEqual(FactoryControls.buttons(running.status).map(\.title), ["Start"])
        XCTAssertEqual(FactoryControls.pendingText("factory.stop"), "Stopping…")
        XCTAssertTrue(FactoryControls.mergeMessage(pr: 17, main: "main").hasPrefix("I approve pull request #17: merge it into main now"))
    }
}

final class FactoryFinishTests: XCTestCase {
    private let json = #"""
    {"factory":{"id":"f","name":"F","status":"running"},"lanes":[
     {"id":"review","title":"In review","count":2,"cards":[{"workItem":7,"title":"A","lane":"review","canFinish":true,"session":"s"},
                                                          {"workItem":8,"title":"B","lane":"review"}]},
     {"id":"needsYou","title":"Needs you","count":1,"cards":[{"workItem":9,"title":"C","lane":"needsYou","waits":{"kind":"blocked","text":"x"}}]},
     {"id":"done","title":"Done","count":1,"cards":[{"workItem":1,"title":"Z","lane":"done"}]}]}
    """#

    func testCanFinishAndTheCardMovesToDoneAtOnce() {
        let b = FactoryBoard.parse(parseJSONObject(json)!)
        XCTAssertTrue(b.card(7)!.canFinish)
        XCTAssertFalse(b.card(8)!.canFinish)
        let moved = FactoryFinish.applying([7, 9], to: b)
        XCTAssertEqual(moved.lane("done")?.cards.map(\.workItem), [9, 7, 1])
        XCTAssertEqual(moved.lane("done")?.count, 3)
        XCTAssertEqual(moved.lane("review")?.count, 1)
        XCTAssertNil(moved.card(9)?.waits)
        XCTAssertEqual(FactoryFinish.unsettled([7, 1, 42], board: b), [7])
        XCTAssertEqual(FactoryFinish.params(factory: "f", workItem: 7).int("work_item"), 7)
    }

    func testAWaitChangesItsSignatureWhenItChanges() {
        let a = FactoryBoard.Waits(kind: "review", text: "Look", pr: FactoryBoard.ReviewPR(number: 3, url: nil, title: "t"))
        var b = a
        XCTAssertEqual(a.signature, b.signature)
        b.text = "Look again"
        XCTAssertNotEqual(a.signature, b.signature)
    }
}

final class FactoryBoardTrackerAskTests: XCTestCase {
    func testASessionWaitThatAsksAboutTheBoardCarriesItsWorkItemCard() throws {
        let b = FactoryBoard.parse(parseJSONObject(#"""
        {"factory": {"id": "f1", "name": "Pixel", "status": "running"},
         "lanes": [{"id": "needsYou", "title": "Needs you", "count": 2, "cards": [
           {"workItem": 7, "title": "Glide", "kind": "task", "lane": "needsYou", "session": "s7",
            "waits": {"kind": "session", "text": "A pull request was made for #7. Move it on the board?",
                      "options": ["Move to In PR (stays In Progress)", "Leave it"],
                      "trackerAsk": {"workItem": 7, "title": "Glide", "type": "Bug", "event": "pr", "current": "In Progress",
                                     "states": [{"name": "In Progress", "category": "InProgress"}, {"name": "Resolved", "category": "Resolved"}],
                                     "column": "Active", "columns": [{"name": "Active", "state": "In Progress"}, {"name": "In PR", "state": "In Progress"}],
                                     "suggestedColumn": "In PR", "tracker": "Azure DevOps", "remember": [{"title": "Every time for Bugs in Shop"}],
                                     "options": ["Move to In PR (stays In Progress)", "Leave it"]}}},
           {"workItem": 8, "title": "Plain", "kind": "task", "lane": "needsYou", "session": "s8",
            "waits": {"kind": "session", "text": "Which one?", "options": []}}]}]}
        """#)!)
        let w = try XCTUnwrap(b.card(7)?.waits)
        let ask = try XCTUnwrap(w.trackerAsk)
        XCTAssertEqual(ask.workItem, 7)
        XCTAssertEqual(ask.primary, .column("In PR"))
        XCTAssertEqual(ask.primary.map(ask.title), "Move to In PR (stays In Progress)")
        XCTAssertEqual(w.options, ["Move to In PR (stays In Progress)", "Leave it"])
        XCTAssertTrue(w.line.hasPrefix("Move #7 on the board? · Glide · Bug · In Progress · column Active"))
        let params = TrackerAsk.params(session: "s7", target: ask.primary, choice: 0, ask: ask)
        XCTAssertEqual(params.string("column"), "In PR")
        XCTAssertNil(b.card(8)?.waits?.trackerAsk)
        XCTAssertEqual(b.card(8)?.waits?.line, "Asks: Which one?")
    }
}

final class NeedsYouTextTests: XCTestCase {
    func testLongQuestionsFold() {
        XCTAssertFalse(NeedsYouText.isLong("Which database?"))
        XCTAssertTrue(NeedsYouText.isLong("a\nb\nc\nd\ne"))
        XCTAssertTrue(NeedsYouText.isLong(String(repeating: "word ", count: 80)))
    }

    func testTheQuestionWithoutItsOptions() {
        let q = NeedsYouText.question("Pick a logo.\n\n```choices\nA (Recommended)\nB\n```")
        XCTAssertEqual(q, "Pick a logo.")
    }

    func testPictureAndPageLinksOpenThePreviews() {
        XCTAssertTrue(NeedsYouText.opensPreviews(URL(string: "file:///tmp/a.png")!, hasPreviews: true))
        XCTAssertTrue(NeedsYouText.opensPreviews(URL(string: "mockups/b.html")!, hasPreviews: true))
        XCTAssertFalse(NeedsYouText.opensPreviews(URL(string: "https://example.com/c.png")!, hasPreviews: true))
        XCTAssertFalse(NeedsYouText.opensPreviews(URL(string: "file:///tmp/a.png")!, hasPreviews: false))
        XCTAssertFalse(NeedsYouText.opensPreviews(URL(string: "file:///tmp/a.txt")!, hasPreviews: true))
    }
}
