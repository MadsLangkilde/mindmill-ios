import XCTest
@testable import MindWheelCore

final class FactoryReviewTests: XCTestCase {
    private let board = FactoryBoard.parse(parseJSONObject(#"""
    {"lanes": [{"id": "needsYou", "cards": [
      {"workItem": 8, "title": "Badge", "kind": "task", "lane": "needsYou", "session": "s8", "active": false,
       "waits": {"kind": "review", "text": "Pull request !41 waits for your review.",
                 "options": ["Approve and complete", "Ask for changes", "Review it with Claude", "Someone else reviews it"],
                 "pr": {"number": 41, "url": "https://github.com/o/r/pull/41", "title": "Badge count"}}},
      {"workItem": 9, "title": "Look", "kind": "task", "lane": "needsYou", "session": "s9", "active": true,
       "waits": {"kind": "session", "text": "Which look?", "options": ["Rounded", "Flat"],
                 "previews": {"id": "pv9", "titles": ["Rounded", "Flat"]}}},
      {"workItem": 10, "title": "Odd", "kind": "task", "lane": "needsYou",
       "waits": {"kind": "review", "text": "", "pr": {"url": "  "}}}
    ]}]}
    """#)!)

    func testAReviewWaitCarriesItsPullRequestAndSaysSo() throws {
        let w = try XCTUnwrap(board.card(8)?.waits)
        XCTAssertTrue(w.isReview)
        XCTAssertEqual(w.pr, FactoryBoard.ReviewPR(number: 41, url: "https://github.com/o/r/pull/41", title: "Badge count"))
        XCTAssertEqual(w.title, "It waits for your review")
        XCTAssertEqual(board.card(8)?.line, "Pull request !41 waits for your review.")
        XCTAssertNil(w.shownPreviews)

        let odd = try XCTUnwrap(board.card(10)?.waits)
        XCTAssertNil(odd.pr)
        XCTAssertEqual(board.card(10)?.line, "It waits for your review")
    }

    func testTheButtonsShowOnlyOnMacsThatTakeReviews() {
        let w = board.card(8)?.waits
        XCTAssertTrue(FactoryReview.answerable(w, features: [MacFeature.factoryReview, MacFeature.quickWork]))
        XCTAssertFalse(FactoryReview.answerable(w, features: [MacFeature.quickWork]))
        XCTAssertFalse(FactoryReview.answerable(board.card(9)?.waits, features: [MacFeature.factoryReview]))
        XCTAssertFalse(FactoryReview.answerable(nil, features: [MacFeature.factoryReview]))
    }

    func testEachDecisionSendsWhatTheMacExpects() throws {
        let approve = try XCTUnwrap(FactoryReview.params(factory: "f1", workItem: 8, decision: .approve, note: "ignored"))
        XCTAssertEqual(approve.string("factory"), "f1")
        XCTAssertEqual(approve.int("work_item"), 8)
        XCTAssertEqual(approve.string("decision"), "approve")
        XCTAssertNil(approve["note"])

        XCTAssertNil(FactoryReview.params(factory: "f1", workItem: 8, decision: .changes, note: "  \n"))
        XCTAssertNil(FactoryReview.params(factory: "f1", workItem: 8, decision: .changes))
        let changes = try XCTUnwrap(FactoryReview.params(factory: "f1", workItem: 8, decision: .changes, note: " Rename it \n"))
        XCTAssertEqual(changes.string("decision"), "changes")
        XCTAssertEqual(changes.string("note"), "Rename it")
        XCTAssertFalse(FactoryReview.canSend(note: " "))
        XCTAssertTrue(FactoryReview.canSend(note: "x"))

        XCTAssertEqual(FactoryReview.Decision.allCases.map(\.rawValue), ["approve", "changes", "claude", "others"])
        XCTAssertEqual(FactoryReview.Decision.approve.title, "Approve and complete")
        XCTAssertEqual(FactoryReview.Decision.approve.pendingText, "Approving…")
    }

    func testAClaudeReviewOpensTheSessionItStarted() {
        XCTAssertEqual(FactoryReview.session(ActionOutcome(status: .done, speech: "Started.", data: jsonOf(("session", "r1")))), "r1")
        XCTAssertNil(FactoryReview.session(ActionOutcome(status: .done, speech: "Approved.")))
        XCTAssertNil(FactoryReview.session(ActionOutcome(status: .failed, speech: "No.", data: jsonOf(("session", "r1")))))
    }

    func testASessionWaitOffersItsPreviews() throws {
        let w = try XCTUnwrap(board.card(9)?.waits)
        XCTAssertEqual(w.shownPreviews, ChatPreviews(id: "pv9", titles: ["Rounded", "Flat"]))
        XCTAssertEqual(w.shownPreviews?.heading, "Review options (2)")
        XCTAssertEqual(board.card(9)?.line, "Asks: Which look?")
        let blocked = FactoryBoard.Waits(kind: "blocked", text: "x", previews: ChatPreviews(id: "p", titles: []))
        XCTAssertNil(blocked.shownPreviews)
        XCTAssertEqual(ChatPreviews(id: "p", titles: []).heading, "Review options")
        XCTAssertEqual(ChatPreviews(id: "p", titles: ["A"]).heading, "Review options (1)")
    }

    func testTheMacsPreviewsShowAboveTheReplyEvenWithoutAPreviewsBlock() {
        let linked = "Which look?\n\n- [Rounded](/Users/me/out/rounded.png)\n- /Users/me/out/flat.html\n\n```choices\nRounded\nFlat\n```"
        let shown = ReplyPreviews.of(role: "assistant", text: linked, previewsId: "pv2", titles: ["rounded.png", "flat.html"])
        XCTAssertEqual(shown, .slideshow(id: "pv2", titles: ["rounded.png", "flat.html"]))
        XCTAssertEqual(shown?.showsAbove, true)
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: linked)?.showsAbove, false)
    }
}
