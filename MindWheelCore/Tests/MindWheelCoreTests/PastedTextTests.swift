import XCTest
@testable import MindWheelCore

final class PastedTextTests: XCTestCase {
    let long = (1...12).map { "line \($0)" }.joined(separator: "\n")

    func testLongPastesBecomeChips() {
        XCTAssertTrue(PastedText.isLong(long))
        XCTAssertTrue(PastedText.isLong((1...8).map(String.init).joined(separator: "\n")))
        XCTAssertFalse(PastedText.isLong((1...7).map(String.init).joined(separator: "\n")))
        XCTAssertFalse(PastedText.isLong("a short\nanswer"))
        XCTAssertTrue(PastedText.isLong(String(repeating: "x", count: 800)))
        XCTAssertFalse(PastedText.isLong(String(repeating: "x", count: 799)))
    }

    func testLinesAreCountedWithoutTheNewlinesAtTheEnds() {
        XCTAssertEqual(PastedText.lineCount("\n\none\ntwo\n\n"), 2)
        XCTAssertEqual(PastedText.lineCount("one\n\nthree"), 3)
        XCTAssertEqual(PastedText.lineCount("\n\n"), 0)
        XCTAssertEqual(PastedText(long).label, "Pasted text · 12 lines")
        XCTAssertEqual(PastedText("one\n").label, "Pasted text · 1 line")
    }

    func testTheMessageHasTheTextAndTheConversationShowsTheChip() {
        let p = [PastedText(long)]
        XCTAssertEqual(PastedText.message(typed: "Look at this:", pastes: p), "Look at this:\n\n" + long)
        XCTAssertEqual(PastedText.message(typed: "  ", pastes: p), long)
        XCTAssertEqual(PastedText.message(typed: " hi ", pastes: [PastedText("\n\n  a\nb\n\n"), PastedText("\n")]), "hi\n\n  a\nb")
        XCTAssertEqual(PastedText.display(typed: "Look at this:", pastes: p), "Look at this:\n📋 Pasted text · 12 lines")
        XCTAssertEqual(PastedText.display(typed: "", pastes: p + [PastedText("x\ny")]), "📋 Pasted text · 12 lines\n📋 Pasted text · 2 lines")
    }

    func testALongInsertIsTakenOutOfTheBox() throws {
        let r = try XCTUnwrap(PastedText.takeLongInsert(old: "Hi ", new: "Hi " + long))
        XCTAssertEqual(r.kept, "Hi ")
        XCTAssertEqual(r.pasted, long)
        let mid = try XCTUnwrap(PastedText.takeLongInsert(old: "ab", new: "a" + long + "b"))
        XCTAssertEqual(mid.kept, "ab")
        XCTAssertEqual(mid.pasted, long)
        XCTAssertNil(PastedText.takeLongInsert(old: "Hi", new: "Hi there"))
        XCTAssertNil(PastedText.takeLongInsert(old: "abc", new: "x" + long))
        XCTAssertNil(PastedText.takeLongInsert(old: long + "!", new: long))
    }

    func testAPendingMessageShowsItsDisplayAndSendsItsText() throws {
        var log = ChatLog()
        let k = log.addPending("Look\n\n" + long, display: "Look\n📋 Pasted text · 12 lines")
        XCTAssertEqual(log.items.last?.text, "Look\n📋 Pasted text · 12 lines")
        log.failPending(key: k)
        let again = try XCTUnwrap(log.retryPending(key: k))
        XCTAssertEqual(again.text, "Look\n\n" + long)
        XCTAssertEqual(again.display, "Look\n📋 Pasted text · 12 lines")
        let plain = log.addPending("hi")
        XCTAssertNil(log.retryPending(key: plain)?.display)
    }
}

final class CaptureBlockTests: XCTestCase {
    func testACaptureBlockBecomesItsLinks() {
        let reply = "Open it below.\n\n```capture\nhttps://example.com/a\n  https://example.com/b  \nnot a link\n```"
        XCTAssertEqual(ReplyParts.parse(reply), [.text("Open it below."), .capture(["https://example.com/a", "https://example.com/b"])])
        XCTAssertEqual(ReplyParts.parse("Hm.\n```capture\n```"), [.text("Hm.")])
        XCTAssertEqual(ReplyParts.condensed(reply), "Open it below.\nhttps://example.com/a\nhttps://example.com/b")
    }

    func testChoicesBeforeACaptureBlockStillAsk() {
        let reply = "Which?\n```choices\nA\nB\n```\n```capture\nhttps://example.com\n```"
        XCTAssertEqual(ReplyParts.trailing(reply)?.options.map(\.label), ["A", "B"])
    }

    func testACaptureBlockIsNotSaid() {
        XCTAssertFalse(SpokenText.of("Open it.\n```capture\nhttps://example.com\n```", language: .en).contains("example"))
    }
}

final class PageShareTests: XCTestCase {
    func testThePageTextGoesToTheSession() throws {
        let p = try XCTUnwrap(PageShare.of(#"{"title":" Plan ","text":"one two"}"#, url: "https://example.com/doc"))
        XCTAssertEqual(p.title, "Plan")
        let params = p.params(session: "s1")
        XCTAssertEqual(params.string("id"), "s1")
        XCTAssertEqual(params.string("url"), "https://example.com/doc")
        XCTAssertEqual(params.string("title"), "Plan")
        XCTAssertEqual(params.string("text"), "one two")
        XCTAssertNil(PageShare.of(#"{"title":"","text":"x"}"#, url: "u")?.params(session: "s").string("title"))
    }

    func testAPageWithoutTextIsNotShared() {
        XCTAssertNil(PageShare.of(#"{"title":"Sign in","text":"  \n"}"#, url: "u"))
        XCTAssertNil(PageShare.of("not json", url: "u"))
    }
}
