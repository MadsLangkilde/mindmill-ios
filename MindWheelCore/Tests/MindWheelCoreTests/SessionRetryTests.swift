import XCTest
@testable import MindWheelCore

final class SessionRetryTests: XCTestCase {
    private func session(_ fields: String) -> SessionInfo {
        SessionInfo.parse(parseJSONObject(#"{"id":"s1"\#(fields)}"#)!)
    }

    private let items = [
        ChatItem(id: 0, role: "user", text: "Fix the login"),
        ChatItem(id: 1, role: "error", text: "Request timed out"),
        ChatItem(id: 2, role: "user", text: "Try once more"),
        ChatItem(id: 3, role: "error", text: "Could not reach the API"),
        ChatItem(id: 4, role: "status", text: "Stopped"),
    ]

    func testParsesBothFields() {
        let s = session(#","connectionLost":true,"canRetry":true"#)
        XCTAssertTrue(s.connectionLost)
        XCTAssertTrue(s.canRetry)
    }

    func testOlderMacsSendNeither() {
        let s = session("")
        XCTAssertFalse(s.connectionLost)
        XCTAssertFalse(s.canRetry)
        XCTAssertNil(SessionRetry.of(items, session: s, busy: false))
        XCTAssertNil(SessionRetry.of(items, session: nil, busy: false))
    }

    func testFalseOrOddValuesAreIgnored() {
        let s = session(#","connectionLost":false,"canRetry":"yes""#)
        XCTAssertFalse(s.connectionLost)
        XCTAssertFalse(s.canRetry)
    }

    func testCanRetryGoesUnderTheLastError() {
        XCTAssertEqual(SessionRetry.of(items, session: session(#","canRetry":true"#), busy: false), SessionRetry(index: 3))
    }

    func testConnectionLostGoesUnderTheLastError() {
        let r = SessionRetry.of(items, session: session(#","connectionLost":true,"canRetry":true"#), busy: false)
        XCTAssertEqual(r, SessionRetry(index: 3))
    }

    func testConnectionLostAloneStillOffersTryAgain() {
        XCTAssertEqual(SessionRetry.of(items, canRetry: false, connectionLost: true, busy: false), SessionRetry(index: 3))
    }

    func testNothingWhileItWorks() {
        XCTAssertNil(SessionRetry.of(items, canRetry: true, connectionLost: true, busy: true))
    }

    func testNothingWithoutAnErrorItem() {
        let plain = [ChatItem(id: 0, role: "user", text: "Hi"), ChatItem(id: 1, role: "assistant", text: "Hello")]
        XCTAssertNil(SessionRetry.of(plain, canRetry: true, connectionLost: true, busy: false))
        XCTAssertNil(SessionRetry.of([], canRetry: true, connectionLost: false, busy: false))
    }

    func testThePhonesOwnItemsAreSkipped() {
        var list = items
        list.append(ChatItem(id: 5, role: "error", text: "Mine", local: true))
        list.append(ChatItem(id: 6, role: "error", text: "On its way", pending: true))
        XCTAssertEqual(SessionRetry.of(list, canRetry: true, connectionLost: false, busy: false)?.index, 3)
    }

    func testIndexCountsWhatTheChatShows() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"count":2,"session":{"id":"s1","canRetry":true,"connectionLost":true},"items":[{"role":"user","text":"Go"},{"role":"error","text":"Offline"}]}"#)!,
                      askedSince: 0)
        log.note("Got it.")
        log.addPending("And this")
        let r = SessionRetry.of(log.items, session: log.session, busy: log.busy)
        XCTAssertEqual(r?.index, 1)
        XCTAssertEqual(log.items[r!.index].text, "Offline")
    }
}
