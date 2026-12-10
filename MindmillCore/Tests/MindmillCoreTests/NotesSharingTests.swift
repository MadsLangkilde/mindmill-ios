import XCTest
@testable import MindmillCore

final class NotesSharingTests: XCTestCase {
    func testSharingParsesStateAndWords() {
        let s = EntrySharing.parse(parseJSONObject(#"{"state":"pushed","title":"Shared · in the repository","canChange":true,"repo":"shop-ios"}"#))
        XCTAssertEqual(s?.shared, true)
        XCTAssertEqual(s?.title, "Shared · in the repository")
        XCTAssertEqual(s?.canChange, true)
        XCTAssertEqual(s?.repo, "shop-ios")
        XCTAssertEqual(s?.privateQuestion(), "Making it private removes it from the shop-ios repository. It stays in your knowledge base on the Mac.")
    }

    func testSharingDefaultsWhenTheMacSaysLittle() {
        let s = EntrySharing.parse(parseJSONObject(#"{"state":"private","repo":" "}"#))
        XCTAssertEqual(s?.shared, false)
        XCTAssertEqual(s?.title, "Private")
        XCTAssertEqual(s?.canChange, false)
        XCTAssertNil(s?.repo)
        XCTAssertEqual(s?.privateQuestion(), "Making it private removes it from the project's repository. It stays in your knowledge base on the Mac.")
        XCTAssertNil(EntrySharing.parse(nil))
        XCTAssertEqual(EntrySharing.parse(parseJSONObject(#"{"state":"unpushed"}"#))?.title, "Shared")
    }

    func testShareAnswerTakesTheMacsSharingOrSwitches() {
        let s = EntrySharing(state: "private", title: "Private", shared: false, canChange: true)
        XCTAssertEqual(s.after(parseJSONObject(#"{"sharing":{"state":"uncommitted","title":"Shared · not committed yet"}}"#)!, shared: true).title,
                       "Shared · not committed yet")
        XCTAssertEqual(s.after(parseJSONObject(#"{"state":"pushed","shared":true}"#)!, shared: true).state, "pushed")
        let fallback = s.after(JSONObject(), shared: true)
        XCTAssertTrue(fallback.shared)
        XCTAssertEqual(fallback.state, "private")
    }

    func testSharingDefaults() {
        let d = SharingDefaults.parse(parseJSONObject(#"{"scope":"acme","repo":"shop","defaults":[{"section":"facts","title":"Facts","visibility":"shared"},{"section":"notes","visibility":"private"},{"section":""}]}"#)!)
        XCTAssertTrue(d.canShare)
        XCTAssertEqual(d.defaults.map(\.section), ["facts", "notes"])
        XCTAssertEqual(d.defaults.map(\.shared), [true, false])
        XCTAssertEqual(d.defaults[1].title, "Notes")
        XCTAssertEqual(d.with("notes", shared: true).defaults.map(\.shared), [true, true])
        XCTAssertFalse(SharingDefaults.parse(parseJSONObject(#"{"defaults":[]}"#)!).canShare)
        XCTAssertEqual(SharingDefaults.visibility(true), "shared")
        XCTAssertEqual(SharingDefaults.doneText(title: "Facts", shared: true, changed: 3), "New facts are shared from now on. 3 already there changed too.")
        XCTAssertEqual(SharingDefaults.doneText(title: "Notes", shared: false, changed: 0), "New notes are private from now on.")
    }

    func testSuggestionsOnAnEntry() {
        let doc = EntryDoc.parse(parseJSONObject(#"{"id":"acme/notes/2026-12-01-x","frontmatter":{"title":"X","status":"open"},"body":"b","sharing":{"state":"private"},"suggestions":[{"id":"acme/inbox/a","section":"facts","title":"A fact","reason":"Said twice"},{"id":"acme/inbox/a"},{"title":"no id"}]}"#)!, id: "acme/notes/2026-12-01-x")
        XCTAssertEqual(doc.suggestions.map(\.id), ["acme/inbox/a"])
        XCTAssertEqual(doc.suggestions.first?.reason, "Said twice")
        XCTAssertEqual(doc.sharing?.shared, false)
        XCTAssertTrue(doc.isNote)
        XCTAssertFalse(doc.infoChips.contains { $0.hasPrefix("status") })
        XCTAssertEqual(Suggestion.doneText([doc.suggestions[0]], added: true), "Added “A fact”.")
        XCTAssertEqual(Suggestion.doneText(doc.suggestions + doc.suggestions, added: false), "Dismissed 2 suggestions.")
    }

    func testEntryIds() {
        XCTAssertEqual(EntryIds.section("acme/notes/2026-11-20-x"), "notes")
        XCTAssertNil(EntryIds.section("notes"))
        XCTAssertNil(EntryIds.section("goals/x"))
    }

    func testNoteTitles() {
        XCTAssertEqual(NoteText.titleFrom("\n\n## Call the bank\nabout the card"), "Call the bank")
        XCTAssertEqual(NoteText.titleFrom("   "), "Note")
        let long = "Ask the design team whether the checkout flow still needs three steps, now that Apple Pay is in"
        let t = NoteText.titleFrom(long)
        XCTAssertTrue(t.hasSuffix("…"))
        XCTAssertLessThanOrEqual(t.count, NoteText.titleLength + 1)
        XCTAssertEqual(t, "Ask the design team whether the checkout flow still needs…")
        XCTAssertEqual(NoteText.statusTitle("filed"), "Filed")
        XCTAssertEqual(NoteText.statusTitle(nil), "Open")
    }
}

final class SkillsTests: XCTestCase {
    private let skills = SkillInfo.list(parseJSONObject(#"""
    {"skills":[
      {"name":"idea","command":"/mindmill:idea","description":" Capture an idea ","source":"plugin","plugin":"mindmill"},
      {"name":"release-notes","command":"/release-notes","source":"user","location":"user","editable":true},
      {"name":"lint","command":"lint","source":"project","location":"project","scope":"acme"},
      {"name":"review","command":"/review","source":"command"},
      {"name":"x","command":"/mindmill:idea"},
      {"description":"nameless"}
    ]}
    """#))

    func testParse() {
        XCTAssertEqual(skills.map(\.command), ["/mindmill:idea", "/release-notes", "/lint", "/review"])
        XCTAssertEqual(skills[0].description, "Capture an idea")
        XCTAssertEqual(skills.map(\.sourceLabel), ["mindmill", "Mine", "This project", "Command"])
        XCTAssertEqual(skills.map(\.isOwn), [false, true, true, false])
        XCTAssertEqual(SkillInfo.parse(parseJSONObject(#"{"command":"/a:b"}"#)!)?.sourceLabel, "a")
        XCTAssertEqual(SkillInfo.parse(parseJSONObject(#"{"name":"solo"}"#)!)?.command, "/solo")
    }

    func testSlash() {
        XCTAssertEqual(SlashSkills.query("/rel"), "rel")
        XCTAssertNil(SlashSkills.query("/rel notes"))
        XCTAssertNil(SlashSkills.query("rel"))
        XCTAssertEqual(SlashSkills.matches(skills, "idea").map(\.command), ["/mindmill:idea"])
        XCTAssertEqual(SlashSkills.matches(skills, "re").map(\.command), ["/review", "/release-notes"])
        XCTAssertEqual(SlashSkills.matches(skills, "").count, 4)
        XCTAssertEqual(SlashSkills.matches(skills, "int").map(\.command), ["/lint"])
        XCTAssertEqual(SlashSkills.insert(skills[1]), "/release-notes ")
    }

    func testGroups() {
        let g = SkillGroups.of(skills)
        XCTAssertEqual(g.map(\.title), ["Mine", "This project", "From plugins", "Commands"])
        XCTAssertEqual(g.map { $0.skills.count }, [1, 1, 1, 1])
        XCTAssertEqual(SkillGroups.of([]).count, 0)
    }

    func testPluginsAndServers() {
        let p = Plugins.parse(parseJSONObject(#"{"plugins":[{"id":"a@m","enabled":false,"version":1.2},{"id":""}],"available":[{"id":"a@m"},{"id":"b@m","name":"Bee","installs":1200}]}"#)!)
        XCTAssertEqual(p.installed.map(\.name), ["a"])
        XCTAssertEqual(p.installed[0].enabled, false)
        XCTAssertEqual(p.available.map(\.name), ["Bee"])
        XCTAssertEqual(p.available[0].installs, 1200)
        let m = McpServers.parse(parseJSONObject(#"{"servers":[{"name":"docs","status":"needsAuth","origin":"claude.ai"},{"name":" "}],"connectorsURL":"javascript:x"}"#)!)
        XCTAssertEqual(m.servers.map(\.statusTitle), ["Needs sign-in"])
        XCTAssertEqual(m.servers[0].originTitle, "Connector")
        XCTAssertNil(m.connectorsURL)
        XCTAssertEqual(McpServers.parse(parseJSONObject(#"{"connectorsURL":"https://example.com/c"}"#)!).connectorsURL, "https://example.com/c")
        XCTAssertEqual(McpServers.problem(name: "", url: "https://x"), "Give it a name.")
        XCTAssertEqual(McpServers.problem(name: "a b", url: "https://x"), "The name can't have spaces.")
        XCTAssertEqual(McpServers.problem(name: "a", url: "ftp://x"), "The address starts with https://.")
        XCTAssertNil(McpServers.problem(name: "a", url: " https://x "))
    }
}

final class DiagramsTests: XCTestCase {
    func testSplitsTextAndDiagrams() {
        let md = "Intro\n\n```mermaid\ngraph TD\n  A-->B\n```\nMiddle\n~~~~ Mermaid\nsequenceDiagram\n~~~~\n"
        XCTAssertEqual(Diagrams.split(md), [.text("Intro"), .diagram(source: "graph TD\n  A-->B", index: 0), .text("Middle"),
                                            .diagram(source: "sequenceDiagram", index: 1)])
    }

    func testUnclosedRunsToTheEndAndOtherCodeStays() {
        XCTAssertEqual(Diagrams.split("```swift\nlet a = 1\n```"), [.text("```swift\nlet a = 1\n```")])
        XCTAssertEqual(Diagrams.split("a\r\n```mermaid\ngraph LR\nA-->B"), [.text("a"), .diagram(source: "graph LR\nA-->B", index: 0)])
        XCTAssertFalse(Diagrams.hasDiagram("no diagrams"))
        XCTAssertTrue(Diagrams.hasDiagram("```mermaid\npie\n```"))
    }

    func testPageAndTitle() {
        let page = Diagrams.page("A-->B & <C>", dark: true, thumb: false, template: "{{THEME}}|{{MODE}}|{{SOURCE}}")
        XCTAssertEqual(page, "dark|full|A--&gt;B &amp; &lt;C&gt;")
        XCTAssertTrue(Diagrams.page("x", dark: false, thumb: true).contains("mermaid"))
        XCTAssertFalse(Diagrams.page("x", dark: false, thumb: true).contains("{{"))
        XCTAssertEqual(Diagrams.title("Login", index: 1, count: 2), "Login · diagram 2")
        XCTAssertEqual(Diagrams.title("Login", index: 0, count: 1), "Login")
    }
}
