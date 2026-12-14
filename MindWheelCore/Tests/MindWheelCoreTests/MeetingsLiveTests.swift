import XCTest
@testable import MindWheelCore

final class LiveMeetingStateTests: XCTestCase {
    func testAMeetingFromStartToFinish() {
        var s = LiveMeetingState()
        XCTAssertTrue(s.start(title: "  Standup "))
        XCTAssertTrue(s.starting)
        XCTAssertFalse(s.start(title: "again"), "one at a time")
        XCTAssertNil(s.heardLine("too early"))
        s.started("meetings/m1")
        XCTAssertEqual(s.phase, .live)
        XCTAssertEqual(s.title, "Standup")
        s.heardPartial("hello ev")
        XCTAssertEqual(s.partial, "hello ev")
        XCTAssertEqual(s.heardLine(" hello everyone "), "hello everyone")
        XCTAssertEqual(s.partial, "")
        XCTAssertNil(s.heardLine("   "))
        XCTAssertEqual(s.addNote("Ask about Apple Pay"), "Ask about Apple Pay")
        XCTAssertNil(s.addNote(" "))
        XCTAssertEqual(s.recordingText, "Recording Standup. 1 line.")
        XCTAssertEqual(s.stop(), "meetings/m1")
        XCTAssertNil(s.stop(), "already stopping")
        XCTAssertEqual(s.heardLine("last words"), "last words", "lines heard while stopping still count")
        XCTAssertNil(s.addNote("late"))
        s.stopped()
        XCTAssertEqual(s.phase, .finished)
        XCTAssertEqual(s.finished, "meetings/m1")
        XCTAssertEqual(s.title, "Standup")
        XCTAssertFalse(s.isLive)
        s.clearFinished()
        XCTAssertEqual(s, LiveMeetingState())
    }

    func testFailuresKeepTheUserInControl() {
        var s = LiveMeetingState()
        _ = s.start(title: "")
        s.startFailed("Can't reach the Mac.")
        XCTAssertEqual(s.phase, .idle)
        XCTAssertEqual(s.notice, "Can't reach the Mac.")
        XCTAssertTrue(s.start(title: ""), "can try again")
        s.started("m2")
        XCTAssertEqual(s.recordingText, "Recording the meeting. 0 lines.")
        _ = s.stop()
        s.stopFailed("Timed out.")
        XCTAssertEqual(s.phase, .live, "still recording, Stop can be pressed again")
        XCTAssertEqual(s.notice, "Timed out.")
        s.dismissNotice()
        XCTAssertNil(s.notice)
        XCTAssertEqual(s.stop(), "m2")
    }

    func testAFinishedMeetingCanBeFollowedByANewOne() {
        var s = LiveMeetingState()
        _ = s.start(title: "A")
        s.started("a")
        _ = s.stop()
        s.stopped()
        XCTAssertTrue(s.start(title: "B"))
        XCTAssertNil(s.finished)
        XCTAssertEqual(s.title, "B")
    }
}

final class MeetingOutboxTests: XCTestCase {
    func testSendsInOrderOneAtATime() {
        var o = MeetingOutbox()
        o.add(.line, "one")
        o.add(.note, "two")
        let a = o.next()!
        XCTAssertEqual(a.text, "one")
        XCTAssertNil(o.next(), "waits for the first to arrive")
        o.sent(a.id)
        let b = o.next()!
        XCTAssertEqual(b.kind, .note)
        o.sent(b.id)
        XCTAssertTrue(o.isEmpty)
        XCTAssertNil(o.next())
    }

    func testKeepsWhatFailedFirstAndBacksOff() {
        var o = MeetingOutbox()
        o.add(.line, "one")
        o.add(.line, "two")
        var a = o.next()!
        XCTAssertEqual(o.failed(a.id), 1)
        XCTAssertTrue(o.shouldTell)
        XCTAssertEqual(o.waitingText, "2 waiting to reach the Mac.")
        a = o.next()!
        XCTAssertEqual(a.text, "one", "the failed one goes again, first")
        XCTAssertEqual(o.failed(a.id), 2)
        XCTAssertFalse(o.shouldTell)
        for _ in 0..<10 { o.failed(o.next()!.id) }
        XCTAssertEqual(MeetingOutbox.backoff(o.failures), 30, "never waits longer than half a minute")
        o.sent(o.next()!.id)
        XCTAssertEqual(o.failures, 0)
        XCTAssertNil(o.waitingText)
        XCTAssertEqual(o.pending.map(\.text), ["two"])
    }

    func testDropsWhatTheMacRefusesAndIgnoresStaleAnswers() {
        var o = MeetingOutbox()
        o.add(.line, "bad")
        o.add(.line, "good")
        let a = o.next()!
        o.sent(999)
        XCTAssertEqual(o.pending.count, 2)
        o.drop(a.id)
        XCTAssertEqual(o.next()?.text, "good")
    }
}

final class UtteranceSplitterTests: XCTestCase {
    func testALineAfterASilence() {
        var s = UtteranceSplitter(silenceAfter: 1.5, longest: 50)
        XCTAssertFalse(s.isDue(at: 0))
        s.heard("let's", at: 10)
        s.heard("let's start", at: 10.6)
        XCTAssertFalse(s.isDue(at: 11.9))
        s.heard("let's start", at: 11.9)
        XCTAssertTrue(s.isDue(at: 12.1), "the same text again is not new speech")
        XCTAssertEqual(s.take(), "let's start")
        XCTAssertNil(s.take())
        XCTAssertFalse(s.isDue(at: 100))
    }

    func testALongMonologueIsCutBeforeTheRecogniserStops() {
        var s = UtteranceSplitter(silenceAfter: 1.5, longest: 50)
        var t: TimeInterval = 0
        var words = ""
        while t < 49.5 {
            words += " word"
            s.heard(words, at: t)
            XCTAssertFalse(s.isDue(at: t))
            t += 0.5
        }
        s.heard(words + " more", at: 50)
        XCTAssertTrue(s.isDue(at: 50))
        XCTAssertEqual(s.take()?.hasSuffix("word more"), true)
    }

    func testBlankTextIsIgnored() {
        var s = UtteranceSplitter()
        s.heard("  ", at: 0)
        XCTAssertFalse(s.isDue(at: 10))
        XCTAssertNil(s.take())
    }
}
