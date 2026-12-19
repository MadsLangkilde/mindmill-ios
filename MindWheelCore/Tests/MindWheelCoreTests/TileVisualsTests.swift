import XCTest
@testable import MindWheelCore

final class TileVisualsTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// Friday 18 December 2026, 15:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_797_606_000)

    // MARK: Bucketing

    func testDaysEndTodayOldestFirst() {
        XCTAssertEqual(DayBuckets.dates(days: 3, now: now, calendar: utc), ["2026-12-16", "2026-12-17", "2026-12-18"])
    }

    func testCountsFallOnTheirDayAndOutsideIsLeftOut() {
        let today = now.timeIntervalSince1970
        let times = [today, today - 3600, today - 86400, today - 86400 * 10, 0]
        XCTAssertEqual(DayBuckets.count(times, days: 3, now: now, calendar: utc), [0, 1, 2])
        XCTAssertEqual(DayBuckets.count(dates: ["2026-12-16T10:00", "2026-12-18", "2026-11-01"], days: 3, now: now, calendar: utc), [1, 0, 1])
    }

    func testSpokenSummaryNamesTheTotalAndTheBusiestDay() {
        let dates = DayBuckets.dates(days: 3, now: now, calendar: utc)
        XCTAssertEqual(ChartSpeech.perDay(.factoryDone, values: [1, 5, 2], dates: dates, calendar: utc),
                       "Factory done per day, last 3 days: 8 in total, most on Thursday.")
        XCTAssertEqual(ChartSpeech.perDay(.sessions, values: [0, 0], dates: dates, calendar: utc), "Sessions per day, last 2 days: none.")
    }

    func testHeatmapStartsTheWeekOnMonday() {
        let dates = DayBuckets.dates(days: 4, now: now, calendar: utc)
        let g = HeatmapGrid.make(values: [1, 2, 3, 4], dates: dates, calendar: utc)
        XCTAssertEqual(g.weeks, [[nil, 1, 2, 3, 4, nil, nil]])
        XCTAssertEqual(HeatmapGrid.make(values: Array(repeating: 1, count: 8), dates: DayBuckets.dates(days: 8, now: now, calendar: utc), calendar: utc).weeks.count, 2)
        XCTAssertEqual(g.level(2), 0.5)
    }

    // MARK: Stats

    func testStatsSummaryParsesAndSlices() {
        let o = parseJSONObject(#"""
        {"days":[{"date":"2026-12-17","sessions":3,"factoryDone":1},{"date":"2026-12-16","sessions":1,"buildsFailed":2}],
         "totals":{"sessions":4},"generated":1797606000}
        """#)!
        let s = StatsSummary.parse(o)
        XCTAssertEqual(s.dates, ["2026-12-16", "2026-12-17"])
        XCTAssertEqual(s.series(.sessions), [1, 3])
        XCTAssertEqual(s.total(.buildsFailed), 2)
        XCTAssertEqual(s.last(1).dates, ["2026-12-17"])
        XCTAssertTrue(s.knows(.prsMerged))
        XCTAssertEqual(StatsSummary.params(days: 400).int("days"), 90)
    }

    func testAnOlderMacIsCountedOnThePhone() {
        let t = now.timeIntervalSince1970
        let sessions = [SessionInfo.parse(jsonOf(("id", "a"), ("updated", t))), SessionInfo.parse(jsonOf(("id", "b"), ("updated", t - 86400)))]
        let builds = [delivery("1", state: "installed", created: t), delivery("2", state: "failed", created: t),
                      delivery("3", state: "building", created: t)]
        let s = StatsSummary.fallback(sessions: sessions, builds: builds, days: 2, now: now, calendar: utc)
        XCTAssertTrue(s.fromPhone)
        XCTAssertEqual(s.series(.sessions), [1, 1])
        XCTAssertEqual(s.series(.buildsOk), [0, 1])
        XCTAssertEqual(s.series(.buildsFailed), [0, 1])
        XCTAssertTrue(s.knows(.sessions))
        XCTAssertFalse(s.knows(.factoryDone))
    }

    // MARK: Rings and lanes

    func testRingSegmentsShareTheCircleWithoutZeros() {
        let s = Segments.make([("a", 1), ("b", 0), ("c", 3)])
        XCTAssertEqual(s.map(\.key), ["a", "c"])
        XCTAssertEqual(s[0].start, 0)
        XCTAssertEqual(s[0].end, 0.25, accuracy: 1e-9)
        XCTAssertEqual(s[1].end, 1, accuracy: 1e-9)
        XCTAssertTrue(Segments.make([("a", 0)]).isEmpty)
        let gapped = Segments.make([("a", 1), ("b", 1)], gap: 0.1)
        XCTAssertEqual(gapped[1].start - gapped[0].end, 0.1, accuracy: 1e-9)
        XCTAssertEqual(Segments.equal(3).count, 3)
        XCTAssertEqual(Segments.equal(1).first?.end ?? 0, 1, accuracy: 1e-9)
    }

    func testLaneBarCountsQuestionsAsNeedsYouInBoardOrder() {
        var f = Factory.parse(jsonOf(("id", "f"), ("name", "F"), ("status", "running"),
                                     ("lanes", jsonOf(("done", 3), ("working", 2), ("needsYou", 0))),
                                     ("questions", [jsonOf(("id", "q"), ("text", "Which?"))])))
        let c = LaneBar.counts(f)
        XCTAssertEqual(c[.needsYou], 1)
        XCTAssertEqual(LaneBar.segments(c).map(\.key), ["working", "needsYou", "done"])
        XCTAssertEqual(LaneBar.spoken(c), "2 working, 1 needs you, 3 done")
        f.lanes = ["review": 1]
        XCTAssertEqual(LaneBar.counts([f, f])[.review], 2)
    }

    // MARK: Builds

    func testBuildStripIsOldestFirstWithEachState() {
        let builds = [delivery("4", state: "building"), delivery("3", state: "sent"), delivery("2", state: "failed"),
                      delivery("1", state: "installed")]
        XCTAssertEqual(BuildStrip.chips(builds), [.ok, .failed, .sent, .building])
        XCTAssertEqual(BuildStrip.chips(builds, count: 2), [.sent, .building])
        XCTAssertEqual(BuildStrip.spoken([.ok, .failed, .building]), "Last 3 builds: 1 good, 1 failed, 1 building")
        let mixed = [delivery("a", state: "installed", target: "ios"), delivery("b", state: "installed", target: "android")]
        XCTAssertEqual(BuildStrip.targets(mixed), ["ios", "android"])
        XCTAssertEqual(BuildStrip.filter(mixed, target: "android").map(\.id), ["b"])
        XCTAssertEqual(BuildStrip.filter(mixed, target: nil).count, 2)
    }

    // MARK: Needs you, working, today

    func testNeedsYouKindsAndOldest() {
        let t = now.timeIntervalSince1970
        let s = [SessionInfo.parse(jsonOf(("id", "a"), ("state", "blocked"), ("updated", t - 720))),
                 SessionInfo.parse(jsonOf(("id", "b"), ("state", "waiting"), ("updated", t - 60)))]
        let n = NeedsYouSummary.make(sessions: s, factories: [Factory.parse(jsonOf(("id", "f")))])
        XCTAssertEqual(n.total, 3)
        XCTAssertEqual(n.shown.map(\.0), [.question, .refusal, .factory])
        XCTAssertEqual(n.oldestText(now: now), "oldest 12 min")
        XCTAssertEqual(WaitAge.clock(since: t - 3725, now: now), "1:02:05")
    }

    func testWorkingClockKeepsTheFirstSeenStart() {
        let clock = WorkingClock()
        let t = now.timeIntervalSince1970
        clock.observe([SessionInfo.parse(jsonOf(("id", "a"), ("busy", true), ("updated", t - 100)))], now: now)
        clock.observe([SessionInfo.parse(jsonOf(("id", "a"), ("busy", true), ("updated", t)))], now: now)
        XCTAssertEqual(clock.started("a"), t - 100)
        clock.observe([], now: now)
        XCTAssertNil(clock.started("a"))
    }

    func testDayTimelinePlacesMeetingsAndNow() {
        let e = [CalendarEvent.parse(jsonOf(("id", "1"), ("title", "Standup"), ("start", "09:00"), ("end", "10:00")))]
        let d = DayTimeline.make(e, now: now, calendar: utc)
        XCTAssertEqual(d.startHour, 8)
        XCTAssertEqual(d.endHour, 18)
        XCTAssertEqual(d.blocks.first?.start ?? 0, 0.1, accuracy: 1e-9)
        XCTAssertEqual(d.now ?? 0, 0.7, accuracy: 1e-9)
        let late = DayTimeline.make([CalendarEvent.parse(jsonOf(("id", "2"), ("start", "19:30"), ("end", "20:15")))], now: now, calendar: utc)
        XCTAssertEqual(late.endHour, 21)
    }

    // MARK: Pull requests and work items

    func testPullRequestKinds() {
        let approved = pr(votes: [10])
        let changes = pr(votes: [10, -5])
        let open = pr(votes: [0])
        XCTAssertEqual(PRKind.of(approved), .approved)
        XCTAssertEqual(PRKind.of(changes), .changes)
        XCTAssertEqual(PRKind.of(open), .open)
        let c = PRRing.counts(reviews: 2, mine: [approved, changes, open])
        XCTAssertEqual(PRRing.segments(c, gap: 0).map(\.key), ["waiting", "open", "approved", "changes"])
    }

    func testStateBarOrdersLikeTheBoard() {
        let items = ["Done", "New", "Active", "Active"].enumerated().map { i, s in
            WorkItem.parse(jsonOf(("id", i), ("state", s), ("type", i == 0 ? "Bug" : "Product Backlog Item")))
        }
        XCTAssertEqual(StateBar.parts(items).map(\.0), ["New", "Active", "Done"])
        XCTAssertEqual(StateBar.types(items).map(\.0), ["Product Backlog Item", "Bug"])
    }

    // MARK: Options

    func testOptionsRoundTripAndFallBack() {
        var o = TileOptions()
        XCTAssertEqual(o.visual(.statistics, mode: .build), .bars)
        XCTAssertEqual(o.range, 14)
        o.set(.statistics, "visual", "heatmap")
        o.set(.statistics, "metric", "prsMerged+prsMerged")
        o.set(.statistics, "days", "30")
        o.set(.factories, "factory", "f;1=x")
        let back = TileOptions.parse(o.serialized)
        XCTAssertEqual(back, o)
        XCTAssertEqual(back.visual(.statistics, mode: .build), .heatmap)
        XCTAssertEqual(back.metric, .prsMerged)
        XCTAssertNil(back.second)
        XCTAssertEqual(back.range, 30)
        XCTAssertEqual(back.factory, "f;1=x")
        o.set(.factories, "factory", nil)
        XCTAssertNil(o.factory)
        XCTAssertEqual(TileOptions.parse("statistics.days=5;nonsense;x.y=z").range, 14)
    }

    // MARK: Helpers

    private func delivery(_ id: String, state: String, created: Double? = nil, target: String = "app") -> Delivery {
        Delivery.parse(jsonOf(("id", id), ("kind", "testflight"), ("title", "App"), ("state", state), ("target", target), ("created", created)))!
    }

    private func pr(votes: [Int]) -> PullRequest {
        PullRequest.parse(jsonOf(("id", 1), ("title", "P"), ("reviewers", votes.map { jsonOf(("name", "r"), ("vote", $0)) })))
    }
}
