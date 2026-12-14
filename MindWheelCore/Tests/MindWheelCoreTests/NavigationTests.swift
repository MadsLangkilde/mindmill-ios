import XCTest
@testable import MindWheelCore

final class NavigationTests: XCTestCase {
    func testStartsOnTheModesStart() {
        XCTAssertEqual(NavState(mode: .plan).top, .home)
        XCTAssertEqual(NavState(mode: .build).top, .myWork)
        XCTAssertFalse(NavState(mode: .plan).canGoUp)
    }

    func testGoPushesOnTheCurrentPlaceOnce() {
        var n = NavState(mode: .plan)
        n.go(.backlog)
        n.go(.backlog)
        XCTAssertEqual(n.place.path, [.backlog])
        XCTAssertTrue(n.canGoUp)
        XCTAssertEqual(n.place.root, .home)
    }

    func testEachPlaceKeepsItsStack() {
        var n = NavState(mode: .plan)
        n.select(.meetings)
        n.go(.meetingDetail(id: "m", title: "M"))
        n.select(.backlog)
        n.go(.workItem(id: 4))
        n.select(.meetings)
        XCTAssertEqual(n.top, .meetingDetail(id: "m", title: "M"))
        n.select(.meetings)
        XCTAssertEqual(n.top, .meetings)
        n.select(.backlog)
        XCTAssertEqual(n.top, .workItem(id: 4))
    }

    func testModesKeepTheirOwnPlaces() {
        var n = NavState(mode: .plan)
        n.go(.backlog)
        n.switchMode(.build)
        XCTAssertEqual(n.top, .myWork)
        n.switchMode(.plan)
        XCTAssertEqual(n.top, .backlog)
    }

    func testBackRules() {
        var n = NavState(mode: .plan)
        n.select(.meetings)
        n.go(.macMeeting)
        XCTAssertTrue(n.back())
        XCTAssertEqual(n.top, .meetings)
        XCTAssertTrue(n.back())
        XCTAssertEqual(n.top, .home)
        XCTAssertFalse(n.back())
    }

    func testBackAfterAModeSwitchGoesBackOnce() {
        var n = NavState(mode: .plan)
        n.switchMode(.build)
        XCTAssertTrue(n.back())
        XCTAssertEqual(n.mode, .plan)
        XCTAssertFalse(n.back())
        n.switchMode(.build)
        n.go(.test)
        XCTAssertTrue(n.back())
        XCTAssertFalse(n.back())
        XCTAssertEqual(n.mode, .build)
    }

    func testDrawerReplacesASessionOnScreen() {
        var n = NavState(mode: .plan)
        n.go(.backlog)
        n.openFromDrawer(.sessionChat(id: "a", title: "A"))
        n.openFromDrawer(.sessionChat(id: "b", title: "B"))
        XCTAssertEqual(n.place.path, [.backlog, .sessionChat(id: "b", title: "B")])
        n.openFromDrawer(.newSession(space: "plan", ask: false))
        XCTAssertEqual(n.place.path, [.backlog, .newSession(space: "plan", ask: false)])
    }

    func testReplaceAndSetPath() {
        var n = NavState(mode: .plan)
        n.replace(.liveMeeting)
        XCTAssertEqual(n.place.path, [.liveMeeting])
        n.replace(.meetingDetail(id: "x", title: "X"))
        XCTAssertEqual(n.place.path, [.meetingDetail(id: "x", title: "X")])
        n.setPath([])
        XCTAssertFalse(n.canGoUp)
    }

    func testRestartForgetsEverythingButTheMode() {
        var n = NavState(mode: .build)
        n.select(.factories)
        n.go(.test)
        n.restart()
        XCTAssertEqual(n.mode, .build)
        XCTAssertEqual(n.top, .myWork)
        XCTAssertTrue(n.atStart)
    }
}

final class NewSessionFromTests: XCTestCase {
    func testFactoryScreensStartASessionAboutTheFactory() {
        XCTAssertEqual(Route.factoryBoard(id: "f1", name: "Bugs").newSessionFrom(mode: .plan),
                       .newSession(space: "build", ask: true, factory: "f1", factoryName: "Bugs"))
        XCTAssertEqual(Route.factoryItem(factory: "f1", workItem: 3, title: "x").newSessionFrom(mode: .plan),
                       .newSession(space: "build", ask: true, factory: "f1"))
        XCTAssertEqual(Route.factoryEditor(id: "f1", duplicate: false).newSessionFrom(mode: .plan),
                       .newSession(space: "build", ask: true, factory: "f1"))
        XCTAssertEqual(Route.factoryEditor(id: "f1", duplicate: true).newSessionFrom(mode: .plan), .newSession(space: "plan", ask: true))
    }

    func testElsewhereInTheMode() {
        XCTAssertEqual(Route.backlog.newSessionFrom(mode: .build, ask: false), .newSession(space: "build", ask: false))
    }

    func testHistoryIsTheWayBack() {
        var n = NavState(mode: .plan)
        n.go(.sessionChat(id: "a", title: "A"))
        n.select(.backlog)
        n.go(.workItem(id: 4))
        XCTAssertEqual(n.history, [.home, .sessionChat(id: "a", title: "A"), .backlog, .workItem(id: 4)])
        n.switchMode(.build)
        XCTAssertEqual(n.history, [.home, .sessionChat(id: "a", title: "A"), .backlog, .workItem(id: 4), .myWork])
        n.go(.test)
        XCTAssertEqual(n.history.suffix(2), [.myWork, .test])
        XCTAssertEqual(n.history.count, 2)
    }

    func testLiveVoiceKeepsTalkingWhileItsSessionIsOnTheWayBack() {
        var n = NavState(mode: .plan)
        n.go(.sessionChat(id: "a", title: "A"))
        XCTAssertTrue(n.keepsLive(talking: "a", startingNew: false))
        n.go(.entry(id: "e"))
        XCTAssertTrue(n.keepsLive(talking: "a", startingNew: false))
        n.back()
        n.back()
        XCTAssertFalse(n.keepsLive(talking: "a", startingNew: false))
        XCTAssertTrue(n.keepsLive(talking: nil, startingNew: false))
    }

    func testANewLiveChatKeepsTalkingOnlyOnNewSession() {
        var n = NavState(mode: .plan)
        n.go(.newSession(space: "plan"))
        XCTAssertTrue(n.keepsLive(talking: nil, startingNew: true))
        XCTAssertTrue(n.keepsLive(talking: "b", startingNew: false))
        n.replace(.sessionChat(id: "b", title: "B"))
        XCTAssertTrue(n.keepsLive(talking: "b", startingNew: false))
        n.back()
        XCTAssertFalse(n.keepsLive(talking: "b", startingNew: false))
        n.go(.newSession(space: "plan"))
        n.back()
        XCTAssertFalse(n.keepsLive(talking: nil, startingNew: true))
    }

    func testAGuardedScreenIsLeftOnlyOnceAnswered() {
        var n = NavState(mode: .plan)
        n.go(.sessionChat(id: "s1", title: "Question"))
        let gate = LeaveGate()
        var pending: (() -> Void)?
        let g = LeaveGuard { leave in pending = leave; return true }
        gate.hold(g)
        gate.leave { n.back() }
        XCTAssertEqual(n.top, .sessionChat(id: "s1", title: "Question"))
        pending?()
        XCTAssertEqual(n.top, .home)
        XCTAssertNil(gate.held)
    }

    func testAGuardThatDoesNotAskLetsTheUserLeave() {
        var n = NavState(mode: .plan)
        n.go(.sessionChat(id: "s1", title: "Question"))
        let gate = LeaveGate()
        let g = LeaveGuard { _ in false }
        gate.hold(g)
        gate.leave { n.select(.backlog) }
        XCTAssertEqual(n.top, .backlog)
        XCTAssertNotNil(gate.held)
        gate.release(LeaveGuard { _ in true })
        XCTAssertNotNil(gate.held)
        gate.release(g)
        XCTAssertNil(gate.held)
    }
}
