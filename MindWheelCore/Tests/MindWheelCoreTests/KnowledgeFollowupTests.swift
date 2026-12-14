import XCTest
@testable import MindWheelCore

final class KnowledgeFollowupTests: XCTestCase {
    func f(_ id: String, _ title: String, _ fields: [String: String] = [:], tags: [String] = []) -> EntrySummary {
        EntrySummary(id: id, section: "followups", title: title, date: "", summary: "", tags: tags, fields: fields)
    }

    func testFilterAndMeta() {
        XCTAssertEqual(FollowupFilter.of("waiting"), .waiting)
        XCTAssertEqual(FollowupFilter.of("nonsense"), .mine)
        XCTAssertEqual(FollowupFilter.waiting.emptyText, "Nothing is waiting on others.")
        let e = f("1", "Ask Sam", ["owner": "Kim", "waiting_on": "Sam", "due": "2026-11-30", "kind": "question", "status": " "])
        XCTAssertEqual(Followups.meta(e), "Owner: Kim · Waiting on: Sam · Due 2026-11-30 · question")
        XCTAssertEqual(Followups.meta(f("2", "x")), "")
    }

    func testDue() {
        XCTAssertEqual(Followups.due(f("1", "x", ["due": "2026-11-20"]), today: "2026-11-23"), .overdue)
        XCTAssertEqual(Followups.due(f("1", "x", ["due": "2026-11-23"]), today: "2026-11-23"), .today)
        XCTAssertEqual(Followups.due(f("1", "x", ["due": "2026-12-01"]), today: "2026-11-23"), .later)
        XCTAssertNil(Followups.due(f("1", "x"), today: "2026-11-23"))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let d = Followups.date("2026-02-03", calendar: cal)!
        XCTAssertEqual(Followups.day(d, calendar: cal), "2026-02-03")
        XCTAssertNil(Followups.date("soon"))
    }

    func testDetailChanges() {
        let e = f("1", "x", ["owner": "Kim", "due": "2026-11-30"], tags: ["a"])
        XCTAssertNil(Followups.detailChanges(e, owner: "Kim", waitingOn: "", due: "2026-11-30", tags: ["a"]))
        let p = Followups.detailChanges(e, owner: "", waitingOn: "Sam", due: "2026-11-30", tags: ["a", "b"])!
        XCTAssertEqual(p.string("id"), "1")
        let fm = p.obj("frontmatter")!
        XCTAssertEqual(fm.keys, ["owner", "waiting_on", "tags"])
        XCTAssertEqual(fm.string("owner"), "")
        XCTAssertEqual(fm.string("waiting_on"), "Sam")
        XCTAssertEqual(fm.strings("tags"), ["a", "b"])
    }

    func testDuplicatesAndMergeTargets() {
        let all = [
            f("1", "Send the release notes to Sam"),
            f("2", "Ask Kim about the API keys"),
            f("3", "Send release notes to Sam"),
            f("4", "Book the room for the demo"),
            f("5", "Ask Kim about API keys"),
        ]
        let pairs = Followups.likelyDuplicates(all)
        XCTAssertEqual(pairs.map(\.id).sorted(), ["1|3", "2|5"])
        XCTAssertEqual(Followups.mergeTargets(for: all[0], in: all).first?.entry.id, "3")
        XCTAssertEqual(Followups.mergeTargets(for: all[0], in: all).count, 4)
        XCTAssertEqual(Followups.similarity(f("a", ""), f("b", "")), 0)
    }
}
