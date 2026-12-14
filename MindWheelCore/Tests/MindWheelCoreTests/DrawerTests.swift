import XCTest
@testable import MindWheelCore

final class DrawerTests: XCTestCase {
    private func s(_ id: String, space: String = "plan", state: String = "idle", updated: Double = 0, needs: Bool? = nil,
                   archived: Bool = false, role: String = "solo", ask: Bool = false, busy: Bool = false) -> SessionInfo {
        var x = SessionInfo(id: id, title: id, space: space, role: role, state: state, busy: busy, updated: updated, archived: archived, needsYouFlag: needs)
        x.ask = ask
        return x
    }

    func testDestinationsLeaveOutOwnPartsAndEndWithMore() {
        let sections = [NavSection(id: "home", title: "Home"), NavSection(id: "sessions", title: "Sessions"),
                        NavSection(id: "project", title: "Project"), NavSection(id: "backlog", title: "Backlog")]
        XCTAssertEqual(DrawerModel.destinations(sections).map(\.id), ["home", "backlog", "more"])
    }

    func testMeetingNotesFollowMeetingsUnderItsHeading() {
        let sections = [NavSection(id: "meetings", title: "Meetings", group: "Planning"), NavSection(id: "ideas", title: "Ideas", group: "Planning")]
        let d = DrawerModel.destinations(sections, meetingNotes: true)
        XCTAssertEqual(d.map(\.id), ["meetings", "meetingNotes", "ideas", "more"])
        XCTAssertEqual(d[1].group, "Planning")
        XCTAssertEqual(d[1].title, "Meeting notes")
        XCTAssertEqual(DrawerModel.destinations(sections, meetingNotes: false).map(\.id), ["meetings", "ideas", "more"])
        let listed = sections + [NavSection(id: "meetingNotes", title: "Notes")]
        XCTAssertEqual(DrawerModel.destinations(listed, meetingNotes: true).filter { $0.id == "meetingNotes" }.count, 1)
    }

    func testSessionsNeedYouFirstThenRecent() {
        let all = [s("a", updated: 10), s("b", state: "waiting", updated: 1), s("c", updated: 30), s("d", updated: 20, archived: true),
                   s("e", space: "build", updated: 50)]
        XCTAssertEqual(DrawerModel.sessions(all, mode: .plan, recent: 1).map(\.id), ["b", "c"])
    }

    func testBuildLeavesOutOverseerAndQuestionsUnlessTheyNeedYou() {
        let all = [s("o", space: "build", updated: 3, role: "overseer"), s("q", space: "build", updated: 2, ask: true),
                   s("w", space: "build", updated: 1), s("qn", space: "build", state: "waiting", updated: 0, ask: true)]
        XCTAssertEqual(DrawerModel.sessions(all, mode: .build).map(\.id), ["qn", "w"])
    }

    func testBadgesOnlyWhereTheScreenListsWhatWaits() {
        let sessions = NavSection(id: "sessions", title: "Sessions", count: 9, needsYou: 2)
        let today = NavSection(id: "today", title: "Today", count: 3, needsYou: 3)
        let overview = NavSection(id: "overview", title: "Overview", needsYou: 1)
        let inbox = NavSection(id: "inbox", title: "Inbox", count: 7)
        XCTAssertEqual(DrawerModel.badge(sessions, mode: .plan), 2)
        XCTAssertEqual(DrawerModel.badge(today, mode: .plan), 0)
        XCTAssertEqual(DrawerModel.badge(overview, mode: .build), 1)
        XCTAssertEqual(DrawerModel.badge(overview, mode: .plan), 0)
        XCTAssertEqual(DrawerModel.badge(inbox, mode: .plan, inbox: 4), 4)
        XCTAssertEqual(DrawerModel.badge(inbox, mode: .build, inbox: 4), 0)
        XCTAssertEqual(DrawerModel.modeBadge([sessions, today, sessions, inbox], mode: .plan, inbox: 4), 6)
    }

    func testBadgeText() {
        XCTAssertEqual(DrawerModel.badgeText(7), "7")
        XCTAssertEqual(DrawerModel.badgeText(99), "99")
        XCTAssertEqual(DrawerModel.badgeText(120), "99+")
    }

    func testStatusSaysWhyAndWhichFactory() {
        var w = s("w", state: "waiting")
        w.waitsFor = "Asks: Which database?"
        w.factoryName = "Bugs"
        XCTAssertEqual(DrawerModel.status(w), "Asks: Which database? · Bugs")
        XCTAssertEqual(DrawerModel.status(s("b", state: "blocked")), "Needs permission")
        XCTAssertEqual(DrawerModel.status(s("r", busy: true)), "Working")
        XCTAssertEqual(DrawerModel.status(s("i")), "")
    }

    func testSessionFilters() {
        let all = [s("n", space: "build", state: "waiting"), s("w", space: "build", busy: true), s("q", space: "build", ask: true, busy: true),
                   s("p", state: "waiting"), s("a", space: "build", state: "waiting", archived: true)]
        XCTAssertEqual(SessionFilter.needsYou.pick(all, space: .build).map(\.id), ["n"])
        XCTAssertEqual(SessionFilter.working.pick(all, space: .build).map(\.id), ["w"])
        XCTAssertEqual(SessionFilter.needsYou.pick(all, space: .plan).map(\.id), ["p"])
        XCTAssertEqual(SessionFilter.of("working"), .working)
        XCTAssertNil(SessionFilter.of("other"))
        XCTAssertEqual(SessionFilter.needsYou.title, "Need you")
    }
}

final class PendingFactsTests: XCTestCase {
    func testParse() {
        let o = parseJSONObject("""
        {"entries": [{"id": "acme/facts/a", "title": " Uses Postgres ", "scope": "acme", "kind": "new", "reason": "Said in a meeting"},
                     {"id": "home/facts/b", "title": "Deploys on Fridays", "scope": "home", "kind": "change", "updates": "home/facts/c",
                      "updatesTitle": "Deploys on Thursdays", "proposedBy": "Session “Release”"},
                     {"title": "No id"}, {"id": "x", "text": "  "}]}
        """)!
        let p = PendingFacts.parse(o)
        XCTAssertTrue(p.supported)
        XCTAssertEqual(p.entries.count, 3)
        XCTAssertEqual(p.entries[0].title, "Uses Postgres")
        XCTAssertFalse(p.entries[0].isChange)
        XCTAssertTrue(p.entries[1].isChange)
        XCTAssertEqual(p.entries[1].updates, "home/facts/c")
        XCTAssertEqual(p.entries[2].title, "Untitled fact")
        XCTAssertNil(p.entries[2].text)
    }

    func testByScopeInTheMacsOrderThenOthersThenNone() {
        let p = PendingFacts(supported: true, entries: [
            PendingFact(id: "1", title: "a", scope: "z"), PendingFact(id: "2", title: "b", scope: ""),
            PendingFact(id: "3", title: "c", scope: "home"), PendingFact(id: "4", title: "d", scope: "acme"),
        ])
        XCTAssertEqual(p.byScope(["acme", "home"]).map(\.scope), ["acme", "home", "z", ""])
    }

    func testDoneText() {
        let new = PendingFact(id: "1", title: "Uses Postgres")
        let change = PendingFact(id: "2", title: "Deploys Fri", isChange: true, updatesTitle: "Deploys Thu")
        XCTAssertEqual(PendingFacts.doneText(new, approve: true), "Added “Uses Postgres”.")
        XCTAssertEqual(PendingFacts.doneText(new, approve: false), "Declined “Uses Postgres”.")
        XCTAssertEqual(PendingFacts.doneText(change, approve: true), "Updated “Deploys Thu”.")
        XCTAssertEqual(PendingFacts.doneText(change, approve: false), "Kept “Deploys Thu” as it is.")
    }

    func testOlderMacGivesMissing() async throws {
        let p = try await PendingFacts.load { _, _ in throw RemoteError(ErrorCode.unknownMethod, "") }
        XCTAssertFalse(p.supported)
    }

    func testDecidePrefersTheMacsWords() async throws {
        let f = PendingFact(id: "1", title: "Uses Postgres")
        var sent: JSONObject?
        let m = try await PendingFacts.decide(f, approve: true) { _, p in sent = p; return jsonOf(("done", true), ("message", "Added it to Acme.")) }
        XCTAssertEqual(m, "Added it to Acme.")
        XCTAssertEqual(sent?.string("decision"), "approve")
        let fallback = try await PendingFacts.decide(f, approve: false) { _, _ in jsonOf(("done", true)) }
        XCTAssertEqual(fallback, "Declined “Uses Postgres”.")
    }
}

final class UsageTests: XCTestCase {
    func testParseAndBanner() {
        let u = Usage.parse(parseJSONObject("""
        {"brain": "Claude", "limited": true, "limit": {"title": "5-hour", "text": "Claude's 5-hour limit is reached. Stopped sessions carry on at 14:00.", "resetsAt": 100},
         "windows": [{"id": "five_hour", "title": "5-hour", "percent": 99.6, "status": "rejected"}, {"id": "seven_day", "percent": 40}, {"title": "no id"}]}
        """)!)
        XCTAssertTrue(u.limited)
        XCTAssertEqual(u.windows.map(\.id), ["five_hour", "seven_day"])
        XCTAssertEqual(u.windows[0].percent, 100)
        XCTAssertTrue(u.windows[0].nearlyFull)
        XCTAssertFalse(u.windows[1].nearlyFull)
        XCTAssertEqual(u.windows[1].title, "seven_day")
        let b = u.banner()
        XCTAssertEqual(b?.heading, "Claude's 5-hour limit is reached")
        XCTAssertEqual(b?.text, "Stopped sessions carry on at 14:00.")
    }

    func testBannerWithoutHeadingInText() {
        let u = Usage(brain: "Claude", limited: true, limit: .init(title: "Weekly", text: "Try again on Monday.", resetsAt: nil, resumeAt: nil))
        XCTAssertEqual(u.banner()?.heading, "Claude's weekly limit is reached")
        XCTAssertEqual(u.banner()?.text, "Try again on Monday.")
    }

    func testLockLine() {
        let tz = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNil(Usage().lockLine())
        XCTAssertEqual(Usage(limited: true).lockLine(), "You can send again when the limit resets.")
        let u = Usage(limited: true, limit: .init(title: nil, text: "", resetsAt: 1_000_000 + 3600, resumeAt: nil))
        XCTAssertEqual(u.lockLine(now: now, timeZone: tz), "You can send again when the limit resets at 14:46.")
    }
}
