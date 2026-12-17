import XCTest
@testable import MindWheelCore

final class OutsideSessionsTests: XCTestCase {
    private let list = parseJSONObject(#"""
    {"sessions":[
      {"id":"x1","title":"Fix the login crash","origin":"terminal","originTitle":"Terminal","scope":"ios","cwd":"~/src/shop-ios",
       "updated":1000,"activeNow":true,"ignored":false},
      {"id":"x2","title":"","origin":"desktop","scope":"web","updated":3000,"ignored":false},
      {"id":"x3","title":"Old idea","origin":"zed","originTitle":"Zed","scope":"ios","updated":2000,"ignored":true},
      {"id":"x1","title":"Twice","origin":"terminal","updated":5000},
      {"title":"No id"}
    ],"sources":["desktop","terminal"]}
    """#)!

    func testListParsesNewestFirstEachOnce() {
        let all = OutsideSession.list(list)
        XCTAssertEqual(all.map(\.id), ["x2", "x3", "x1"])
        let x1 = all.first { $0.id == "x1" }!
        XCTAssertEqual(x1.title, "Fix the login crash")
        XCTAssertEqual(x1.cwd, "~/src/shop-ios")
        XCTAssertTrue(x1.activeNow)
        XCTAssertEqual(x1.symbol, "terminal")
        let x2 = all.first { $0.id == "x2" }!
        XCTAssertEqual(x2.title, "Session")
        XCTAssertEqual(x2.originTitle, "Claude desktop")
        XCTAssertEqual(x2.symbol, "macwindow")
        XCTAssertTrue(all.first { $0.id == "x3" }!.ignored)
        XCTAssertEqual(all.first { $0.id == "x3" }!.symbol, "app.connected.to.app.below.fill")
    }

    func testAnOlderMacThatSendsNothingListsNothing() {
        XCTAssertTrue(OutsideSession.list(nil).isEmpty)
        XCTAssertTrue(OutsideSession.list(JSONObject()).isEmpty)
    }

    func testCaptionSaysWhereAndWhen() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var o = OutsideSession(id: "a", title: "T", originTitle: "Terminal", updated: 1_000_000 - 300)
        XCTAssertEqual(o.caption(now: now), "Started in Terminal · 5m ago")
        o.activeNow = true
        XCTAssertEqual(o.caption(now: now), "Started in Terminal · active now")
        XCTAssertNotNil(o.activeWarning)
        XCTAssertEqual(TimeAgo.text(1_000_000 - 10, now: now), "just now")
        XCTAssertEqual(TimeAgo.text(1_000_000 - 7200, now: now), "2h ago")
        XCTAssertEqual(TimeAgo.text(1_000_000 - 3 * 86_400, now: now), "3d ago")
    }

    func testExplanationsNameWhereItStarted() {
        let o = OutsideSession(id: "a", title: "T", origin: "desktop", originTitle: "Claude desktop")
        XCTAssertTrue(o.togetherText.contains("shared with Claude desktop"))
        XCTAssertTrue(o.takeOverText.contains("stays as it was"))
        XCTAssertNil(o.activeWarning)
    }

    func testContinueParamsAndAnswer() {
        XCTAssertEqual(OutsideSession.continueParams(id: "x1", carry: .together), jsonOf(("id", "x1"), ("carry", "together")))
        XCTAssertEqual(OutsideSession.continueParams(id: "x1", carry: .takeOver, message: "  "), jsonOf(("id", "x1"), ("carry", "takeOver")))
        XCTAssertEqual(OutsideSession.continueParams(id: "x1", carry: .together, message: " Go on \n"),
                       jsonOf(("id", "x1"), ("carry", "together"), ("message", "Go on")))
        XCTAssertEqual(OutsideSession.continuedSession(jsonOf(("session", "w9"))), "w9")
        XCTAssertEqual(OutsideSession.continuedSession(jsonOf(("session", jsonOf(("id", "w8"))))), "w8")
        XCTAssertNil(OutsideSession.continuedSession(jsonOf(("session", ""))))
    }

    func testItemsReadAsChatItemsWithTimes() {
        let data = parseJSONObject(#"""
        {"items":[{"role":"user","text":"Why does it crash?","at":1765000000},{"role":"tool","text":"Read\tLogin.swift"},
                  {"role":"assistant","text":"A nil token.","at":"2026-12-16T10:00:00Z"}]}
        """#)!
        let items = OutsideSession.items(data)
        XCTAssertEqual(items.map(\.role), ["user", "tool", "assistant"])
        XCTAssertEqual(items.map(\.id), [0, 1, 2])
        XCTAssertNotNil(items[0].date)
        XCTAssertNil(items[1].at)
        XCTAssertEqual(items[2].at, "2026-12-16T10:00:00Z")
        XCTAssertEqual(ChatRows.group(items).count, 3)
    }

    func testBuildListShowsThemUnderTheirScopeAndIgnoredApart() {
        let sessions = [SessionInfo(id: "b1", space: "build", role: "solo", updated: 10, scope: "ios")]
        let g = SessionGroups.build(sessions, scopes: [("ios", "iOS"), ("web", "Web")], outside: OutsideSession.list(list))
        XCTAssertEqual(g.groups.map(\.id), ["ios", "web"])
        XCTAssertEqual(g.groups[0].outside.map(\.id), ["x1"])
        XCTAssertEqual(g.groups[0].heading, "iOS · 1 + 1 outside")
        XCTAssertEqual(g.groups[1].rows.count, 0)
        XCTAssertEqual(g.groups[1].heading, "Web · 0 + 1 outside")
        XCTAssertEqual(g.ignoredOutside.map(\.id), ["x3"])
        XCTAssertEqual(g.groups[0].needsYou, 0)
    }

    func testOnlyIgnoredOnesStillMakeTheListNotEmpty() {
        let g = SessionGroups.build([], scopes: [], outside: [OutsideSession(id: "o", title: "T", ignored: true)])
        XCTAssertTrue(g.groups.isEmpty)
        XCTAssertFalse(g.isEmpty)
    }
}

final class ForeignFolderTests: XCTestCase {
    func testParsedFromTheSession() {
        let s = SessionInfo.parse(jsonOf(("id", "b1"), ("foreignFolder", "~/src/tools"), ("carry", "together")))
        XCTAssertEqual(s.foreignFolder, "~/src/tools")
        XCTAssertEqual(s.carry, "together")
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "b2"), ("foreignFolder", " "))).foreignFolder)
    }

    func testAnswersMakeTheParams() {
        XCTAssertEqual(ForeignFolderAnswer.addProject.params(session: "b1"), jsonOf(("id", "b1"), ("add", true)))
        XCTAssertEqual(ForeignFolderAnswer.addTo(scope: "ios").params(session: "b1"),
                       jsonOf(("id", "b1"), ("add", true), ("include_in", "ios")))
        XCTAssertEqual(ForeignFolderAnswer.notNow.params(session: "b1"), jsonOf(("id", "b1"), ("add", false)))
        XCTAssertEqual(ForeignFolderAnswer.never.params(session: "b1"), jsonOf(("id", "b1"), ("add", false), ("never", true)))
        XCTAssertTrue(ForeignFolderAnswer.addTo(scope: "x").adds)
        XCTAssertFalse(ForeignFolderAnswer.never.adds)
    }

    func testWording() {
        XCTAssertEqual(ForeignFolderAnswer.text("~/src/tools"), "This session works in ~/src/tools, which isn't a project in MindWheel.")
        XCTAssertEqual(ForeignFolderAnswer.name("~/src/tools/"), "tools")
    }
}

final class CanBeArchivedTests: XCTestCase {
    func testDoneSessionsOnlyWaitingToBeArchivedDontNeedYou() {
        let s = SessionInfo.parse(jsonOf(("id", "b1"), ("space", "build"), ("state", "idle"), ("needsYou", false), ("offersArchive", true)))
        XCTAssertTrue(s.canBeArchived)
        XCTAssertFalse(s.needsYou)
        let g = SessionGroups.build([s], scopes: [])
        XCTAssertEqual(g.groups.first?.needsYou, 0)
        let waiting = SessionInfo.parse(jsonOf(("id", "b2"), ("space", "build"), ("state", "waiting"), ("needsYou", false), ("offersArchive", true)))
        XCTAssertEqual(SessionGroups.subtitle(waiting, updated: "14:00"), "14:00")
        XCTAssertEqual(RecentSessions.status(waiting), "Can be archived")
    }

    func testAnOlderMacStillSaysNeedsYou() {
        let s = SessionInfo.parse(jsonOf(("id", "b1"), ("space", "build"), ("state", "waiting"), ("needsYou", true), ("offersArchive", true)))
        XCTAssertFalse(s.canBeArchived)
        XCTAssertTrue(s.needsYou)
    }

    func testNotWhileWorkingArchivedOrWithoutTheOffer() {
        XCTAssertFalse(SessionInfo.parse(jsonOf(("id", "a"), ("busy", true), ("needsYou", false), ("offersArchive", true))).canBeArchived)
        XCTAssertFalse(SessionInfo.parse(jsonOf(("id", "a"), ("archived", true), ("offersArchive", true))).canBeArchived)
        XCTAssertFalse(SessionInfo.parse(jsonOf(("id", "a"), ("needsYou", false))).canBeArchived)
    }
}

final class RefusalAndSuggestionDecisionTests: XCTestCase {
    func testARefusalShowsWhatTheMacSays() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"session":{"id":"s","state":"blocked"},"items":[],"count":0,"denials":["Bash(rm -rf x)"]}"#)!, askedSince: 0)
        XCTAssertTrue(log.refused)
        log.addPending("Never mind, carry on")
        XCTAssertTrue(log.refused)
        _ = log.apply(parseJSONObject(#"{"session":{"id":"s","state":"blocked"},"items":[{"role":"user","text":"Never mind, carry on"}],"count":1,"denials":["Bash(rm -rf x)"]}"#)!, askedSince: 0)
        XCTAssertTrue(log.refused)
        _ = log.apply(parseJSONObject(#"{"session":{"id":"s","state":"idle"},"items":[],"count":1,"denials":[]}"#)!, askedSince: 1)
        XCTAssertFalse(log.refused)
    }

    func testANoteGoesWithOneSuggestionOnly() {
        XCTAssertEqual(SuggestionDecision.approveParams(ids: ["a"], note: "  Say it's for iOS only \n"),
                       jsonOf(("ids", ["a"]), ("note", "Say it's for iOS only")))
        XCTAssertEqual(SuggestionDecision.approveParams(ids: ["a"], note: "   "), jsonOf(("ids", ["a"])))
        XCTAssertEqual(SuggestionDecision.approveParams(ids: ["a", "b"], note: "x"), jsonOf(("ids", ["a", "b"])))
        XCTAssertEqual(SuggestionDecision.rejectParams(ids: ["a", "b"]), jsonOf(("ids", ["a", "b"])))
    }

    func testTheAddButtonSaysWhenANoteGoesWithIt() {
        XCTAssertEqual(SuggestionDecision.addTitle(note: nil), "Add")
        XCTAssertEqual(SuggestionDecision.addTitle(note: " \n"), "Add")
        XCTAssertEqual(SuggestionDecision.addTitle(note: "only iOS"), "Add with Note")
        XCTAssertGreaterThan(SuggestionDecision.noteTimeout, 60)
    }
}
