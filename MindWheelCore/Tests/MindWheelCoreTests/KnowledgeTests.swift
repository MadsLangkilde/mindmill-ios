import XCTest
@testable import MindWheelCore

final class KnowledgeTests: XCTestCase {
    func entry(_ id: String, _ title: String, tags: [String] = [], fields: [String: String] = [:]) -> EntrySummary {
        EntrySummary(id: id, section: "facts", title: title, date: "", summary: "", tags: tags, fields: fields)
    }

    func testEntryDocReadsFrontmatterBodyAndLinks() {
        let o = parseJSONObject(#"""
        {"id":"acme/facts/a","frontmatter":{"title":"Tokens","summary":"The BFF issues them","tags":["auth","bff"],"waiting_on":"Sam","status":"open"},
         "body":"# Head\ntext","extra":{"linked":[{"id":"acme/facts/b","title":"BFF","tags":["bff"]}]}}
        """#)!
        let d = EntryDoc.parse(o, id: "x")
        XCTAssertEqual(d.id, "acme/facts/a")
        XCTAssertEqual(d.title, "Tokens")
        XCTAssertEqual(d.tags, ["auth", "bff"])
        XCTAssertEqual(d.fm("tags"), "auth, bff")
        XCTAssertEqual(d.section, "facts")
        XCTAssertTrue(d.isFact)
        XCTAssertEqual(d.linked.map(\.id), ["acme/facts/b"])
        XCTAssertEqual(d.infoChips, ["status: open", "waiting on: Sam"])
        XCTAssertEqual(EntryDoc.parse(JSONObject(), id: "acme/decisions/x").title, "acme/decisions/x")
    }

    func testEntrySaveSendsOnlyWhatChanged() {
        let d = EntryDoc(id: "e", frontmatter: parseJSONObject(#"{"title":"T","summary":"S","tags":["a"]}"#)!, body: "B")
        let same = d.changes(title: "T ", summary: "S", tags: ["#a"], body: "B")
        XCTAssertEqual(same.obj("frontmatter")?.isEmpty, true)
        XCTAssertNil(same["body"])
        let changed = d.changes(title: "New", summary: "", tags: ["a", "b"], body: "B2")
        XCTAssertEqual(changed.obj("frontmatter")?.string("title"), "New")
        XCTAssertEqual(changed.obj("frontmatter")?.string("summary"), "", "an emptied field is removed by the Mac")
        XCTAssertEqual(changed.obj("frontmatter")?.strings("tags"), ["a", "b"])
        XCTAssertEqual(changed.string("body"), "B2")
    }

    func testTagsParseCountAndFilter() {
        XCTAssertEqual(Tags.parse(" #auth, bff,,Auth , ios\nweb"), ["auth", "bff", "ios", "web"])
        let es = [entry("1", "a", tags: ["auth", "ios"]), entry("2", "b", tags: ["auth"]), entry("3", "c", tags: ["web", "web"])]
        XCTAssertEqual(Tags.counts(es).map(\.tag), ["auth", "ios", "web"])
        XCTAssertEqual(Tags.counts(es).map(\.count), [2, 1, 1])
        XCTAssertEqual(Tags.filter(es, picked: ["auth", "ios"]).map(\.id), ["1"])
        XCTAssertEqual(Tags.filter(es, picked: []).count, 3)
        let many = (1...20).map { "t\($0)" }
        XCTAssertEqual(Tags.visible(many, picked: ["t15"], expanded: false).count, 13)
        XCTAssertEqual(Tags.visible(many, picked: [], expanded: true).count, 20)
    }

    func testMarkdownLines() {
        let lines = MarkdownLine.lines("# Title\n\n\nSome **text**\n- one\n  - two\n1. first\n- [ ] todo\n```\ncode here\n```\n\n")
        XCTAssertEqual(lines.map(\.kind), [.heading, .blank, .text, .bullet, .bullet, .bullet, .bullet, .code])
        XCTAssertEqual(lines[0].text, "Title")
        XCTAssertEqual(lines[4].indent, 1)
        XCTAssertEqual(lines[5].text, "1. first")
        XCTAssertEqual(lines[6].text, "☐ todo")
        XCTAssertEqual(lines[7].text, "code here")
    }

    func testSectionsFollowTheMac() {
        XCTAssertEqual(KnowledgeSections.shown(macSections: []).count, KnowledgeSections.all.count)
        XCTAssertEqual(KnowledgeSections.shown(macSections: ["followups", "facts", "inbox"]).map(\.id), ["facts", "followups"])
        XCTAssertEqual(KnowledgeSections.newTitle("facts"), "New fact")
        XCTAssertEqual(KnowledgeSections.newTitle("research"), "New research")
    }

    func testDiscussionsAndPeople() {
        let d = Discussion.list(JSON.parse(#"[{"id":"x/discussions/a","title":"Pricing","status":"open","waiting_on":"others","updated":"2026-11-20","channel":"mail"},{"title":"no id"}]"#))
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d[0].subtitle, "open · waiting on others · 2026-11-20 · mail")
        let people = Person.list(JSON.parse(#"{"people":[{"name":"Sam Hill","email":"sam@example.com"},{"name":"Sam Hill","email":"sam@example.com"},{"name":"Kim","initials":"KI","known":true}]}"#))
        XCTAssertEqual(people.map(\.name), ["Sam Hill", "Kim"])
        XCTAssertTrue(people[0].matches("EXAMPLE"))
        XCTAssertFalse(people[1].matches("sam"))
        XCTAssertEqual(people[1].subtitle, "KI · added by you")
    }

    func testQuizRound() {
        let qs = QuizQuestion.list(parseJSONObject(#"{"questions":[{"fact":"f1","question":"Q1?","answer":"A1"},{"fact":"f2","question":"Q2?","answer":"A2"},{"question":"no fact"}]}"#)!)
        XCTAssertEqual(qs.count, 2)
        var r = QuizRound(qs)
        XCTAssertEqual(r.progress, "Question 1 of 2")
        XCTAssertNil(r.answer(true), "the answer is shown before it counts")
        r.reveal()
        XCTAssertEqual(r.answer(true)?.fact, "f1")
        XCTAssertFalse(r.revealed)
        r.reveal()
        XCTAssertEqual(r.answer(false)?.fact, "f2")
        XCTAssertTrue(r.finished)
        XCTAssertNil(r.current)
        XCTAssertEqual(r.score, "1 of 2 right")
        XCTAssertEqual(r.verdict, "The ones you missed come back tomorrow.")
        XCTAssertFalse(QuizRound([]).finished)
    }
}
