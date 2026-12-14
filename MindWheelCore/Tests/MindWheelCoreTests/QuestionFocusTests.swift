import XCTest
@testable import MindWheelCore

final class QuestionFocusTests: XCTestCase {
    private let asks = "Which database?\n```choices\nPostgres (Recommended)\nSQLite\n```"
    private let asking: Set<String> = [MacFeature.asking]

    /// Claude asked (item 1), then a helper of its own reported back and Claude wrote more (items 2–4).
    private var wentOn: [ChatItem] {
        [ChatItem(id: 0, role: "user", text: "Set it up"), ChatItem(id: 1, role: "assistant", text: asks),
         ChatItem(id: 2, role: "user", text: "Helper: found the schema", from: Sender(name: "Helper", kind: "session")),
         ChatItem(id: 3, role: "tool", text: "Read\tschema.sql"), ChatItem(id: 4, role: "assistant", text: "The schema has 12 tables.")]
    }

    func testAskingPointsAtAnEarlierReply() {
        let f = QuestionFocus.of(wentOn, busy: false, leftBehind: false, asking: 1, features: asking)
        XCTAssertEqual(f, QuestionFocus(waiting: 1, active: 1))
    }

    func testAskingStaysAnswerableWhileBusy() {
        let f = QuestionFocus.of(wentOn, busy: true, leftBehind: false, asking: 1, features: asking, needsYou: false)
        XCTAssertEqual(f, QuestionFocus(waiting: 1, active: 1))
    }

    func testNoAskingWithTheFeatureMeansNothingToAnswer() {
        let items = [ChatItem(id: 0, role: "user", text: "Set it up"), ChatItem(id: 1, role: "assistant", text: asks)]
        XCTAssertEqual(QuestionFocus.of(items, busy: false, leftBehind: false, asking: nil, features: asking), QuestionFocus())
    }

    func testWithoutTheFeatureTheLastReplyWhileNotBusy() {
        let items = [ChatItem(id: 0, role: "user", text: "Set it up"), ChatItem(id: 1, role: "assistant", text: asks),
                     ChatItem(id: 2, role: "tool", text: "Read\tx")]
        XCTAssertEqual(QuestionFocus.of(items, busy: false, leftBehind: false, asking: nil, features: []), QuestionFocus(waiting: 1, active: 1))
        XCTAssertEqual(QuestionFocus.of(items, busy: true, leftBehind: false, asking: nil, features: []), QuestionFocus())
        XCTAssertEqual(QuestionFocus.of(items, busy: false, leftBehind: true, asking: nil, features: []), QuestionFocus())
        XCTAssertEqual(QuestionFocus.of(items, busy: false, leftBehind: false, asking: nil, features: [], needsYou: false), QuestionFocus(active: 1))
        XCTAssertEqual(QuestionFocus.of(wentOn, busy: false, leftBehind: false, asking: 1, features: []), QuestionFocus(waiting: 4))
    }

    func testAQuestionWithoutOptionsGetsTheCrossButNoButtons() {
        var items = wentOn
        items[1] = ChatItem(id: 1, role: "assistant", text: "Which database should it use?")
        XCTAssertEqual(QuestionFocus.of(items, busy: false, leftBehind: false, asking: 1, features: asking), QuestionFocus(waiting: 1))
        XCTAssertEqual(QuestionFocus.of(wentOn, busy: false, leftBehind: false, asking: 1, features: asking, asksArchive: true),
                       QuestionFocus(active: 1))
    }

    func testAskingThatNamesNoReplyIsIgnored() {
        XCTAssertEqual(QuestionFocus.of(wentOn, busy: false, leftBehind: false, asking: 0, features: asking), QuestionFocus())
        XCTAssertEqual(QuestionFocus.of(wentOn, busy: false, leftBehind: false, asking: 9, features: asking), QuestionFocus())
        XCTAssertEqual(QuestionFocus.of(wentOn, busy: false, leftBehind: true, asking: 1, features: asking), QuestionFocus())
    }

    func testAskingCountsOnlyTheMacsItems() {
        var log = ChatLog()
        _ = log.apply(jsonOf(("count", 2), ("items", [jsonOf(("role", "user"), ("text", "Set it up"))])), askedSince: 0)
        log.note("Got it.")
        _ = log.apply(jsonOf(("count", 2), ("items", [jsonOf(("role", "assistant"), ("text", asks))]),
                             ("session", jsonOf(("id", "s1"), ("state", "working"), ("busy", true), ("asking", 1)))), askedSince: 1)
        log.addPending("Postgres")
        let items = log.items
        XCTAssertEqual(items.map(\.role), ["user", "status", "assistant", "user"])
        XCTAssertEqual(log.session?.asking, 1)
        XCTAssertEqual(QuestionFocus.position(ofMacItem: 1, in: items), 2)
        XCTAssertNil(QuestionFocus.position(ofMacItem: 2, in: items))
        XCTAssertEqual(QuestionFocus.of(items, session: log.session, busy: log.busy, features: asking), QuestionFocus(waiting: 2, active: 2))
    }

    func testSessionsParseAsking() {
        XCTAssertEqual(SessionInfo.parse(jsonOf(("id", "a"), ("asking", 3))).asking, 3)
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "b"))).asking)
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "c"), ("asking", -1))).asking)
    }

    func testThePreviewViewerFollowsAsking() {
        let roles = wentOn.map(\.role)
        let texts = wentOn.map(\.text)
        XCTAssertTrue(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: true, leftBehind: false, asking: 1, features: asking))
        XCTAssertFalse(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: false, leftBehind: false, asking: nil, features: asking))
        XCTAssertFalse(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: false, leftBehind: false))
    }
}
