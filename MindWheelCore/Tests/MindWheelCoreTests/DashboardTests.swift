import XCTest
@testable import MindWheelCore

final class DashboardConfigTests: XCTestCase {
    func testTheStandardHomeHasFiveCardsInOrder() {
        XCTAssertEqual(DashboardConfig.standard.cards, [.ask, .needsYou, .working, .recent, .factories])
        XCTAssertEqual(DashboardConfig.parse("").cards, HomeCard.defaults)
        XCTAssertEqual(DashboardConfig.standard.serialized, "")
    }

    func testOrderAndSwitchesSurviveARoundTrip() {
        var c = DashboardConfig.standard
        c.set(.today, on: true)
        c.set(.recent, on: false)
        c.move(from: IndexSet(integer: HomeCard.allCases.firstIndex(of: .today)!), to: 0)
        XCTAssertEqual(c.cards, [.today, .ask, .needsYou, .working, .factories])
        let back = DashboardConfig.parse(c.serialized)
        XCTAssertEqual(back, c)
        XCTAssertFalse(back.isStandard)
    }

    func testUnknownCardsGoAndNewOnesComeAtTheEndSwitchedOff() {
        let c = DashboardConfig.parse("factories,ask,-needsYou,gone")
        XCTAssertEqual(c.cards, [.factories, .ask])
        XCTAssertEqual(c.order.prefix(3), [.factories, .ask, .needsYou])
        XCTAssertEqual(c.order.count, HomeCard.allCases.count)
        XCTAssertFalse(c.isOn(.working))
    }

    func testMovingDown() {
        var c = DashboardConfig.standard
        c.move(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(Array(c.order.prefix(4)), [.needsYou, .working, .ask, .recent])
    }
}

final class HomeAndDrawerSessionsTests: XCTestCase {
    private func s(_ id: String, _ updated: Double, state: String = "", busy: Bool = false, archived: Bool = false) -> SessionInfo {
        SessionInfo(id: id, state: state, busy: busy, updated: updated, archived: archived)
    }

    func testHomeSessionCards() {
        let all = [s("a", 1), s("b", 5, state: "waiting"), s("c", 4, busy: true), s("d", 3), s("e", 9, archived: true), s("f", 2)]
        XCTAssertEqual(HomeSessions.waiting(all).map(\.id), ["b"])
        XCTAssertEqual(HomeSessions.working(all).map(\.id), ["c"])
        XCTAssertEqual(HomeSessions.recent(all, count: 2).map(\.id), ["d", "f"])
    }

    func testDrawerListsNeedsYouThenWorkingThenRecentAtMostSix() {
        let all = (1...8).map { s("r\($0)", Double($0)) } + [s("w", 0.5, state: "waiting"), s("b", 0.2, busy: true)]
        let shown = DrawerModel.drawerSessions(all)
        XCTAssertEqual(shown.count, 6)
        XCTAssertEqual(shown.prefix(3).map(\.id), ["w", "b", "r8"])
    }

    func testMoreHoldsEveryOtherPlaceOnce() {
        let plan = [NavSection(id: "home", title: "Home"), NavSection(id: "knowledge", title: "Knowledge"), NavSection(id: "meetings", title: "Meetings"),
                    NavSection(id: "sessions", title: "Sessions")]
        let build = [NavSection(id: "overview", title: "Overview"), NavSection(id: "factories", title: "Factories"),
                     NavSection(id: "testing", title: "Testing"), NavSection(id: "prs", title: "Pull requests"), NavSection(id: "meetings", title: "Meetings")]
        let more = DrawerModel.more(plan: plan, build: build)
        XCTAssertEqual(more.map(\.section.id), ["knowledge", "meetings", "prs", "overview"])
        XCTAssertEqual(more.last?.mode, .build)
    }

    func testFactoryLine() {
        var f = Factory.parse(jsonOf(("id", "f"), ("name", "Bugs"), ("status", "running")))
        f.lanes = ["working": 2, "review": 1, "done": 0]
        XCTAssertEqual(FactoryLine.text(f), "Running · 2 working · 1 in review")
    }
}
