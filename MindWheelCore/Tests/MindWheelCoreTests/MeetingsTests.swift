import XCTest
@testable import MindWheelCore

final class MeetingDayTests: XCTestCase {
    func testParsesTheMacsDaysAndRefusesTheRest() {
        XCTAssertEqual(MeetingDay("2026-11-23"), MeetingDay(year: 2026, month: 11, day: 23))
        XCTAssertEqual(MeetingDay("2026-11-23T09:30:00+01:00"), MeetingDay(year: 2026, month: 11, day: 23))
        XCTAssertNil(MeetingDay("2026-02-30"))
        XCTAssertNil(MeetingDay("23-11-2026"))
        XCTAssertNil(MeetingDay("today"))
        XCTAssertNil(MeetingDay(""))
        XCTAssertEqual(MeetingDay("2026-01-05")?.string, "2026-01-05")
    }

    func testSteppingCrossesMonthsYearsAndLeapDays() {
        let d = MeetingDay(year: 2026, month: 12, day: 31)
        XCTAssertEqual(d.adding(1).string, "2027-01-01")
        XCTAssertEqual(MeetingDay(year: 2028, month: 3, day: 1).adding(-1).string, "2028-02-29")
        XCTAssertEqual(d.adding(-365).string, "2025-12-31")
        XCTAssertEqual(d.adding(0), d)
        XCTAssertTrue(d < d.adding(1))
    }

    func testSteppingSurvivesDaylightSavingChanges() {
        var day = MeetingDay(year: 2026, month: 3, day: 27)
        for _ in 0..<5 { day = day.adding(1) }
        XCTAssertEqual(day.string, "2026-04-01")
        day = MeetingDay(year: 2026, month: 10, day: 24)
        for _ in 0..<3 { day = day.adding(1) }
        XCTAssertEqual(day.string, "2026-10-27")
    }

    func testRelativeNamesAroundToday() {
        let today = MeetingDay(year: 2026, month: 11, day: 23)
        XCTAssertEqual(today.relative(to: today), "Today")
        XCTAssertEqual(today.adding(-1).relative(to: today), "Yesterday")
        XCTAssertEqual(today.adding(1).relative(to: today), "Tomorrow")
        XCTAssertNil(today.adding(2).relative(to: today))
    }

    func testTodayAndTitleUseTheGivenCalendar() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = ISO8601DateFormatter().date(from: "2026-11-23T23:30:00Z")!
        XCTAssertEqual(MeetingDay.today(date, calendar: cal).string, "2026-11-23")
        let title = MeetingDay(year: 2026, month: 11, day: 23).title(locale: Locale(identifier: "en_GB"))
        XCTAssertTrue(title.hasPrefix("Monday") && title.hasSuffix("23 November 2026"), title)
    }
}

final class MeetingListTests: XCTestCase {
    func testSubtitleJoinsWhatTheMacGave() {
        let full = EntrySummary.parse(parseJSONObject(#"{"id":"m1","title":"Sync","summary":"Ship Apple Pay","fields":{"start":"2026-11-23T14:00:00+01:00","end":"14:30","status":"filed"}}"#)!)
        XCTAssertEqual(MeetingList.subtitle(full), "14:00–14:30 · filed · Ship Apple Pay")
        let bare = EntrySummary.parse(parseJSONObject(#"{"id":"m2","title":"Chat","fields":{"start":"09:15"}}"#)!)
        XCTAssertEqual(MeetingList.subtitle(bare), "09:15")
        XCTAssertEqual(MeetingList.subtitle(EntrySummary.parse(parseJSONObject(#"{"id":"m3"}"#)!)), "")
    }

    func testComingUpLeavesOutWhatIsOver() {
        let events = ["scheduled", "live", "review", "filed", "cancelled", ""].enumerated().map { i, s in
            CalendarEvent.parse(jsonOf(("id", "e\(i)"), ("status", s)))
        }
        XCTAssertEqual(MeetingList.comingUp(events).map(\.id), ["e0", "e1", "e5"])
    }

    func testAttendeesFoldPastSix() {
        XCTAssertEqual(MeetingList.attendees(["A", "B"]), "A, B")
        XCTAssertEqual(MeetingList.attendees((1...8).map { "P\($0)" }), "P1, P2, P3, P4, P5, P6 +2")
    }
}

final class MacMeetingStatusTests: XCTestCase {
    func testNoMeetingIsNil() {
        XCTAssertNil(MacMeetingStatus.parse(JSONObject()))
        XCTAssertNil(MacMeetingStatus.parse(jsonOf(("meeting", " "))))
    }

    func testParsesALiveMeeting() {
        let o = parseJSONObject(#"""
        {"meeting":"meetings/2026-11-23-sync","title":"Checkout sync","stage":"live","transcribing":true,"lines":12,
         "notes":"# Notes\n- Apple Pay first","started":"2026-11-23T13:02:00Z",
         "transcript":[{"time":"14:02","speaker":"Mads","text":"Let's start"},{"time":"14:03","speaker":"","text":"Okay"}],"proposals":null}
        """#)!
        let s = MacMeetingStatus.parse(o)!
        XCTAssertEqual(s.meeting, "meetings/2026-11-23-sync")
        XCTAssertTrue(s.isLive)
        XCTAssertTrue(s.keepsPolling)
        XCTAssertNil(s.proposals)
        XCTAssertEqual(s.transcript.map(\.display), ["Mads: Let's start", "Okay"])
        XCTAssertEqual(s.summaryLine(timeZone: TimeZone(identifier: "Europe/Copenhagen")!), "Live · transcribing · 12 lines · started 14:02")
    }

    func testStagesReadPlainly() {
        var s = MacMeetingStatus.parse(jsonOf(("meeting", "m"), ("stage", "live"), ("transcribing", false)))!
        XCTAssertEqual(s.summaryLine(), "Live · not transcribing")
        s.stage = "review"
        XCTAssertEqual(s.summaryLine(), "Ready to review")
        XCTAssertFalse(s.keepsPolling)
        XCTAssertTrue(s.isReview)
        s.stage = "summarizing"
        XCTAssertEqual(s.summaryLine(), "Writing the summary")
        XCTAssertTrue(s.keepsPolling)
        XCTAssertEqual(MacMeetingStatus.stageTitle("prepare"), "Getting ready")
        XCTAssertEqual(MacMeetingStatus.stageTitle("filed"), "Filed")
        XCTAssertEqual(MacMeetingStatus.stageTitle("odd"), "odd")
    }

    func testLatestLinesAndNotesTail() {
        let lines = (1...20).map { JSON.object(jsonOf(("text", "line \($0)"))) }
        let s = MacMeetingStatus.parse(jsonOf(("meeting", "m"), ("transcript", JSON.array(lines)), ("notes", "  " + String(repeating: "x", count: 2000) + "END\n")))!
        XCTAssertEqual(s.latest().map(\.text).first, "line 13")
        XCTAssertEqual(s.latest().count, 8)
        XCTAssertEqual(s.notesTail().count, 1500)
        XCTAssertTrue(s.notesTail().hasSuffix("END"))
    }

    func testStartedWithFractionalSecondsOrWithout() {
        XCTAssertEqual(MacMeetingStatus.clock("2026-11-23T13:02:10.123Z", timeZone: TimeZone(identifier: "UTC")!), "13:02")
        XCTAssertNil(MacMeetingStatus.clock("soon", timeZone: .current))
    }
}

final class MeetingDetailTests: XCTestCase {
    func testMeetingGetWithStringOrObjectTranscript() {
        let a = MeetingDetail.meeting(parseJSONObject(#"{"title":"Sync","notes":"n","transcript":["Room: hi","Room: bye"],"state":"live"}"#)!)
        XCTAssertEqual(a.transcript.map(\.display), ["Room: hi", "Room: bye"])
        XCTAssertEqual(a.stateNotice, "This meeting is live.")
        let b = MeetingDetail.meeting(parseJSONObject(#"{"transcript":[{"speaker":"Room","text":"hi"}],"summary":"S","state":"summarising"}"#)!)
        XCTAssertEqual(b.transcript.map(\.display), ["Room: hi"])
        XCTAssertEqual(b.stateNotice, "The Mac is writing its suggestions. They show here to review when they're ready.")
        XCTAssertNil(MeetingDetail.meeting(jsonOf(("state", "done"))).stateNotice)
        XCTAssertTrue(MeetingDetail.meeting(jsonOf(("notes", "  \n"))).isEmpty)
    }

    func testEntryGetFallback() {
        let e = MeetingDetail.entry(parseJSONObject(#"{"id":"m","frontmatter":{"title":"Old sync"},"body":"Agenda: ship"}"#)!)
        XCTAssertEqual(e.title, "Old sync")
        XCTAssertEqual(e.body, "Agenda: ship")
        XCTAssertFalse(e.isEmpty)
        XCTAssertTrue(MeetingDetail.fallsBackToEntry(RemoteError(ErrorCode.unknownMethod, "")))
        XCTAssertTrue(MeetingDetail.fallsBackToEntry(RemoteError(ErrorCode.notFound, "")))
        XCTAssertFalse(MeetingDetail.fallsBackToEntry(RemoteError(ErrorCode.offline, "")))
        XCTAssertFalse(MeetingDetail.fallsBackToEntry(CancellationError()))
    }
}
