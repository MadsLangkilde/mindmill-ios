import XCTest
@testable import MindWheelCore

final class MeetingNotesTests: XCTestCase {
    private let answer = parseJSONObject("""
    {"kinds": [{"key": "standup", "title": "Stand-up", "count": 2}, {"key": "refinement", "title": "Refinement", "count": 1},
               {"key": "other", "title": "Other", "count": 1}, {"title": "no key"}],
     "notes": [
       {"id": "beta/meetings/2026-12-08-refinement", "title": "Weekly refinement", "date": "2026-12-08", "scope": "beta",
        "kind": "refinement", "kindTitle": "Refinement", "summary": "Done.", "notes": "", "preview": "Done."},
       {"id": "alpha/meetings/2026-12-07-stand-up-2", "title": "Late stand-up", "date": "2026-12-07", "start": "2026-12-07T15:30:00",
        "scope": "alpha", "kind": "standup", "kindTitle": "Stand-up", "summary": "", "notes": "- a\\n- **b**"},
       {"id": "alpha/meetings/2026-12-07-stand-up", "title": "", "date": "2026-12-07", "start": "09:00",
        "scope": "alpha", "kind": "standup", "summary": "We met.", "notes": "- a", "preview": "We met."},
       {"id": "", "title": "no id: skipped"},
       {"id": "alpha/meetings/2026-11-30-chat", "title": "Chat", "date": "2026-11-30", "scope": "alpha", "notes": "x"}
     ],
     "total": 9}
    """)!

    private let uk = Locale(identifier: "en_GB")
    private let d1 = MeetingDay(year: 2026, month: 12, day: 7)
    private let d2 = MeetingDay(year: 2026, month: 12, day: 11)
    private let d3 = MeetingDay(year: 2026, month: 12, day: 2)

    func testParsesKindsNotesAndTotal() {
        let p = MeetingNotesPage.parse(answer)
        XCTAssertEqual(p.kinds.map(\.key), ["standup", "refinement", "other"])
        XCTAssertEqual(p.total, 9)
        XCTAssertEqual(p.notes.count, 4)
        XCTAssertEqual(p.notes[0].title, "Weekly refinement")
        XCTAssertEqual(p.notes[0].kindTitle, "Refinement")
        XCTAssertEqual(p.notes[0].summary, "Done.")
        XCTAssertNil(p.notes[0].time)
        XCTAssertEqual(p.notes[1].time, "15:30")
        XCTAssertEqual(p.notes[1].preview, "a · b")
        XCTAssertEqual(p.notes[2].time, "09:00")
        XCTAssertEqual(p.notes[2].title, "Meeting")
        XCTAssertEqual(p.notes[2].kindTitle, "Standup")
        XCTAssertEqual(p.notes[3].kind, "other")
        XCTAssertEqual(p.notes[3].day, MeetingDay(year: 2026, month: 11, day: 30))
    }

    func testGroupsByDayKeepingTheMacsOrder() {
        let days = MeetingNotesPage.parse(answer).byDay()
        XCTAssertEqual(days.map(\.day), ["2026-12-08", "2026-12-07", "2026-11-30"])
        XCTAssertEqual(days[1].notes.map(\.title), ["Late stand-up", "Meeting"])
    }

    func testAPickedKindStaysAChipWhenTheFilterLeavesNoneOfIt() {
        let p = MeetingNotesPage.parse(answer)
        XCTAssertEqual(p.chips(nil), p.kinds)
        XCTAssertEqual(p.chips("standup"), p.kinds)
        let chips = p.chips("retrospective")
        XCTAssertEqual(chips.last?.key, "retrospective")
        XCTAssertEqual(chips.last?.count, 0)
    }

    func testFilterSendsOnlyWhatIsSet() {
        XCTAssertEqual(MeetingNotesFilter().params(), jsonOf(("limit", 300)))
        let f = MeetingNotesFilter(scope: "alpha", kind: "standup", range: DayRange.of(MeetingDay(year: 2026, month: 12, day: 9), MeetingDay(year: 2026, month: 12, day: 1)), query: " retro ")
        let p = f.params()
        XCTAssertEqual(p.string("scope"), "alpha")
        XCTAssertEqual(p.string("kind"), "standup")
        XCTAssertEqual(p.string("from"), "2026-12-01")
        XCTAssertEqual(p.string("to"), "2026-12-09")
        XCTAssertEqual(p.string("query"), "retro")
        XCTAssertTrue(f.narrowed)
        XCTAssertFalse(MeetingNotesFilter(scope: "alpha").narrowed)
    }

    func testAnOlderMacHasNoMeetingNotesButOtherErrorsAreErrors() async throws {
        let older: MeetingNotesApi.Call = { _, _ in throw RemoteError(ErrorCode.unknownMethod, "no") }
        let page = try await MeetingNotesApi.load(MeetingNotesFilter(), call: older)
        XCTAssertNil(page)
        let supported = try await MeetingNotesApi.supported(call: older)
        XCTAssertFalse(supported)
        do {
            _ = try await MeetingNotesApi.load(MeetingNotesFilter()) { _, _ in throw RemoteError(ErrorCode.failed, "boom") }
            XCTFail("a failure isn't an older Mac")
        } catch let e as RemoteError {
            XCTAssertEqual(e.code, ErrorCode.failed)
        }
        let answer = self.answer
        nonisolated(unsafe) var asked: JSONObject?
        let yes = try await MeetingNotesApi.supported { m, p in
            XCTAssertEqual(m, "meetings.notes")
            asked = p
            return answer
        }
        XCTAssertTrue(yes)
        XCTAssertEqual(asked?.int("limit"), 1)
    }

    func testFindsOneNoteOnItsDayInItsProject() async throws {
        let answer = self.answer
        nonisolated(unsafe) var sent: JSONObject?
        let found = try await MeetingNotesApi.find(id: "alpha/meetings/2026-12-07-stand-up", title: "Stand-up", date: nil, scope: nil) { _, p in sent = p; return answer }
        XCTAssertTrue(found.supported)
        XCTAssertEqual(found.note?.summary, "We met.")
        XCTAssertEqual(sent?.string("scope"), "alpha")
        XCTAssertEqual(sent?.string("from"), "2026-12-07")
        XCTAssertNil(sent?.string("query"))

        let byTitle = try await MeetingNotesApi.find(id: "odd-id", title: "Weekly refinement", date: nil, scope: nil) { _, p in sent = p; return answer }
        XCTAssertNil(byTitle.note)
        XCTAssertEqual(sent?.string("query"), "Weekly refinement")
        XCTAssertNil(sent?.string("scope"))

        let older = try await MeetingNotesApi.find(id: "x/meetings/y", title: "Y", date: nil, scope: nil) { _, _ in throw RemoteError(ErrorCode.unknownMethod, "no") }
        XCTAssertFalse(older.supported)
    }

    func testSavingSendsOnlyThePartsThatChanged() async throws {
        let note = MeetingNotesPage.parse(answer).notes[2]
        XCTAssertNil(MeetingNotesApi.saveParams(id: note.id, before: note, summary: " We met.\n", notes: "- a"))
        let notesOnly = try XCTUnwrap(MeetingNotesApi.saveParams(id: note.id, before: note, summary: "We met.", notes: "- a\n- b"))
        XCTAssertEqual(notesOnly.string("id"), note.id)
        XCTAssertNil(notesOnly["summary"])
        XCTAssertEqual(notesOnly.string("notes"), "- a\n- b")
        let cleared = try XCTUnwrap(MeetingNotesApi.saveParams(id: note.id, before: note, summary: "", notes: "- a"))
        XCTAssertEqual(cleared.string("summary"), "")
        let fresh = try XCTUnwrap(MeetingNotesApi.saveParams(id: "a/meetings/b", before: nil, summary: "S", notes: ""))
        XCTAssertEqual(fresh.string("summary"), "S")
        XCTAssertNil(fresh["notes"])

        let back = try await MeetingNotesApi.save(notesOnly) { m, p in
            XCTAssertEqual(m, "meeting.notes.save")
            XCTAssertEqual(p, notesOnly)
            return jsonOf(("saved", true), ("note", jsonOf(("id", note.id), ("title", "Team stand-up"), ("notes", "- a\n- b"), ("kind", "standup"))))
        }
        XCTAssertEqual(back?.title, "Team stand-up")
        XCTAssertEqual(back?.notes, "- a\n- b")
        let none = try await MeetingNotesApi.save(notesOnly) { _, _ in jsonOf(("saved", true)) }
        XCTAssertNil(none)
    }

    func testIdsSayTheirProjectAndDay() {
        XCTAssertEqual(MeetingNote.scopeOf("alpha/meetings/2026-12-07-stand-up"), "alpha")
        XCTAssertEqual(MeetingNote.dateOf("alpha/meetings/2026-12-07-stand-up"), "2026-12-07")
        XCTAssertNil(MeetingNote.scopeOf("event-123"))
        XCTAssertNil(MeetingNote.dateOf("alpha/meetings/stand-up"))
    }

    func testFirstTapPicksADayAnotherMakesTheRangeTheNextStartsAgain() {
        let one = DayRange.tapping(d1, nil)
        XCTAssertEqual(one, DayRange(from: d1, to: d1))
        XCTAssertTrue(one.isDay)
        XCTAssertEqual(DayRange.tapping(d2, one), DayRange(from: d1, to: d2))
        XCTAssertEqual(DayRange.tapping(d3, one), DayRange(from: d3, to: d1))
        XCTAssertEqual(DayRange.tapping(d2, DayRange(from: d1, to: d2)), DayRange(from: d2, to: d2))
        XCTAssertEqual(DayRange.tapping(d1, one), one)
        XCTAssertTrue(DayRange(from: d3, to: d2).contains(d1))
        XCTAssertFalse(DayRange(from: d3, to: d2).contains(MeetingDay(year: 2026, month: 12, day: 12)))
    }

    func testRangesReadAsOnTheMac() {
        let today = MeetingDay(year: 2026, month: 12, day: 9)
        XCTAssertEqual(DayRange.of(d1).label(today: today, locale: uk), "Mon 7 Dec")
        XCTAssertEqual(DayRange.of(d1, d2).label(today: today, locale: uk), "Mon 7 Dec – Fri 11 Dec")
        XCTAssertEqual(DayRange.of(MeetingDay(year: 2025, month: 12, day: 31)).label(today: today, locale: uk), "Wed 31 Dec 2025")
    }

    func testDayHeadingsSayTodayAndYesterday() {
        let today = MeetingDay(year: 2026, month: 12, day: 9)
        XCTAssertEqual(dayHeading("2026-12-09", today: today, locale: uk), "Today")
        XCTAssertEqual(dayHeading("2026-12-08", today: today, locale: uk), "Yesterday")
        XCTAssertEqual(dayHeading("2026-12-07", today: today, locale: uk), "Monday 7 December")
        XCTAssertEqual(dayHeading("", today: today, locale: uk), "No date")
    }

    func testMonthGridStartsOnTheWeeksFirstDay() {
        let dec = MonthGrid.weeks(MeetingMonth(year: 2026, month: 12), firstWeekday: 2)
        XCTAssertEqual(dec.count, 5)
        XCTAssertTrue(dec.allSatisfy { $0.count == 7 })
        XCTAssertEqual(Array(dec[0].prefix(2)), [nil, MeetingDay(year: 2026, month: 12, day: 1)])
        XCTAssertEqual(dec[4][3], MeetingDay(year: 2026, month: 12, day: 31))
        XCTAssertNil(dec[4][4])
        let sunday = MonthGrid.weeks(MeetingMonth(year: 2026, month: 2), firstWeekday: 1)
        XCTAssertEqual(sunday[0][0], MeetingDay(year: 2026, month: 2, day: 1))
        XCTAssertEqual(sunday.count, 4)
        XCTAssertEqual(MonthGrid.weekdays(firstWeekday: 1).first, 1)
        XCTAssertEqual(MonthGrid.weekdays(firstWeekday: 1).last, 7)
        XCTAssertEqual(MonthGrid.weekdays(firstWeekday: 2), [2, 3, 4, 5, 6, 7, 1])
    }

    func testMonthsStepAcrossYears() {
        let dec = MeetingMonth(year: 2026, month: 12)
        XCTAssertEqual(dec.adding(1), MeetingMonth(year: 2027, month: 1))
        XCTAssertEqual(MeetingMonth(year: 2026, month: 1).adding(-1), MeetingMonth(year: 2025, month: 12))
        XCTAssertEqual(dec.length, 31)
        XCTAssertEqual(MeetingMonth(year: 2028, month: 2).length, 29)
        XCTAssertEqual(dec.title(locale: uk), "December 2026")
    }
}

final class MeetingReviewTests: XCTestCase {
    private let meeting = parseJSONObject("""
    {"meeting": "alpha/meetings/2026-12-04-sync", "title": "Sync", "notes": "ship friday", "state": "done", "stage": "review",
     "transcript": [{"time": "10:01", "speaker": "Room", "text": "we should ship on Friday"}],
     "review": {
       "summary": {"id": "summary", "text": "**Context:** release sync.", "accepted": true},
       "parts": [{"id": "part:0", "title": "Release", "text": "Ann owns it.", "accepted": true},
                 {"id": "part:1", "title": "Hiring", "text": "Two roles.", "accepted": false}],
       "proposals": [{"id": "alpha/inbox/20261204-ship", "project": "alpha", "section": "decisions", "title": "Ship on Friday",
                      "summary": "Friday release", "reason": "From the transcript: Ann said so", "fromTranscript": true, "accepted": true},
                     {"id": "alpha/backlog/2026-12-04-crash", "project": "alpha", "section": "backlog", "kind": "bug",
                      "title": "Crash on start", "summary": "", "fromTranscript": false, "accepted": false},
                     {"title": "no id: left out"}],
       "keepTranscript": true, "looking": false, "reply": "1 new suggestion: pricing"}}
    """)!

    func testParsesEverySuggestionWithItsChoice() throws {
        let r = try XCTUnwrap(MeetingReview.parse(meeting))
        XCTAssertEqual(r.summary?.text, "**Context:** release sync.")
        XCTAssertEqual(r.parts.map(\.title), ["Release", "Hiring"])
        XCTAssertEqual(r.proposals.map(\.label), ["Decision", "Bug"])
        XCTAssertTrue(r.proposals[0].fromTranscript)
        XCTAssertNil(r.proposals[1].reason)
        XCTAssertEqual(r.items, ["summary", "part:0", "part:1", "alpha/inbox/20261204-ship", "alpha/backlog/2026-12-04-crash"])
        XCTAssertEqual(r.acceptedCount, 3)
        XCTAssertEqual(r.reply, "1 new suggestion: pricing")
    }

    func testAcceptingAndRejectingChangesOnlyThatSuggestion() throws {
        let r = try XCTUnwrap(MeetingReview.parse(meeting))
        let changed = r.with("summary", accepted: false).with("part:1", accepted: true).with("alpha/backlog/2026-12-04-crash", accepted: true)
        XCTAssertFalse(changed.accepted("summary"))
        XCTAssertTrue(changed.accepted("part:1"))
        XCTAssertTrue(changed.accepted("alpha/backlog/2026-12-04-crash"))
        XCTAssertTrue(changed.accepted("alpha/inbox/20261204-ship"))
        XCTAssertEqual(changed.acceptedCount, 4)
    }

    func testNoReviewOutsideTheReviewStage() {
        XCTAssertNil(MeetingReview.parse(parseJSONObject(#"{"title": "Sync", "state": "live", "review": null}"#)))
        XCTAssertNil(MeetingReview.parse(parseJSONObject(#"{"title": "Sync", "state": "done"}"#)))
    }

    func testAnOlderMacsReviewHasNoSuggestedSummary() throws {
        let r = try XCTUnwrap(MeetingReview.parse(parseJSONObject(#"{"review": {"summary": null, "parts": [], "proposals": []}}"#)))
        XCTAssertNil(r.summary)
        XCTAssertTrue(r.isEmpty)
        XCTAssertTrue(r.keepTranscript)
    }

    func testTranscriptLinesFromEitherShapeAndFound() {
        let lines = TranscriptLine.list(meeting["transcript"])
        XCTAssertEqual(lines, [TranscriptLine(time: "10:01", speaker: "Room", text: "we should ship on Friday")])
        XCTAssertEqual(lines[0].label, "10:01 · Room")
        XCTAssertEqual(TranscriptLine.list(parseJSONObject(#"{"transcript": ["a", "b", " "]}"#)?["transcript"]).map(\.text), ["a", "b"])
        XCTAssertEqual(TranscriptLine.filter(lines, " friday ").count, 1)
        XCTAssertEqual(TranscriptLine.filter(lines, "room").count, 1)
        XCTAssertTrue(TranscriptLine.filter(lines, "pricing").isEmpty)
    }

    func testMeetingDetailCarriesTheReviewAndSaysWhenNotesCanBeEdited() {
        let d = MeetingDetail.meeting(meeting)
        XCTAssertEqual(d.stage, "review")
        XCTAssertEqual(d.review?.parts.count, 2)
        XCTAssertFalse(d.isEmpty)
        XCTAssertFalse(d.canEditNotes(id: "alpha/meetings/2026-12-04-sync", notesSupported: true))
        let filed = MeetingDetail.meeting(jsonOf(("state", "done"), ("stage", "filed"), ("summary", "S")))
        XCTAssertTrue(filed.canEditNotes(id: "alpha/meetings/2026-12-04-sync", notesSupported: true))
        XCTAssertFalse(filed.canEditNotes(id: "alpha/meetings/2026-12-04-sync", notesSupported: false))
        XCTAssertFalse(filed.canEditNotes(id: "e-calendar-1", notesSupported: true))
        XCTAssertFalse(MeetingDetail.meeting(jsonOf(("state", "live"))).canEditNotes(id: "a/meetings/x", notesSupported: true))
    }
}
