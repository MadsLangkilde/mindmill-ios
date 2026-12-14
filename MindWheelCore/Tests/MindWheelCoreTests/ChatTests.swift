import XCTest
@testable import MindWheelCore

final class ChatItemTests: XCTestCase {
    private func item(_ json: String) -> ChatItem { ChatItem.parse(parseJSONObject(json)!) }

    func testFromAndBodyAndSpoken() {
        let i = item(#"{"role":"user","text":"✉ Overview\nCarry on","from":{"name":"Overview","kind":"overview"},"body":"Carry on","spoken":true}"#)
        XCTAssertEqual(i.from, Sender(name: "Overview", kind: "overview"))
        XCTAssertEqual(i.body, "Carry on")
        XCTAssertTrue(i.spoken)
    }

    func testOldSenderLinesAreSplit() {
        let a = item(#"{"role":"user","text":"✉ the overview session\nLook at #12"}"#)
        XCTAssertEqual(a.from, Sender(name: "Overview", kind: "overview"))
        XCTAssertEqual(a.body, "Look at #12")
        let b = item(#"{"role":"user","text":"✉ Login screen (lead): done?"}"#)
        XCTAssertEqual(b.from?.name, "Session “Login screen” (lead)")
        XCTAssertEqual(b.body, "done?")
        let c = item(#"{"role":"user","text":"[From the factory] next step"}"#)
        XCTAssertEqual(c.from?.kind, "factory")
        XCTAssertNil(item(#"{"role":"user","text":"[From you, via the lead] hi"}"#).from)
        XCTAssertNil(item(#"{"role":"assistant","text":"✉ x\ny"}"#).from)
    }

    func testTheMacAppIsASenderUnderItsOldNameToo() {
        for label in ["the MindWheel app", "the Mindmill app"] {
            XCTAssertEqual(item(#"{"role":"user","text":"✉ \#(label)\nBuild done"}"#).from, Sender(name: "MindWheel", kind: "app"), label)
        }
    }

    func testPreviewsAndTime() {
        let i = item(#"{"role":"assistant","text":"Pick","previews":{"id":"p1","titles":["A","","B"]},"at":"2026-12-09T10:00:00Z"}"#)
        XCTAssertEqual(i.previews, ChatPreviews(id: "p1", titles: ["A", "B"]))
        XCTAssertNotNil(i.date)
        XCTAssertNil(item(#"{"role":"assistant","text":"x","previews":{"titles":["A"]}}"#).previews)
    }
}

final class ChatLogMoreTests: XCTestCase {
    func testSessionQueuedDenialsAndSuggestions() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"""
        {"session":{"id":"s","state":"blocked","queued":2,"keeping":"incognito","asks":{"question":"Which?","options":["A (Recommended)","B"]}},
         "items":[],"count":0,"denials":["Bash(npm run build)"],
         "suggestions":[{"id":"i1","section":"facts","title":"T"},{"id":"i1","section":"facts","title":"T"}]}
        """#)!, askedSince: 0)
        XCTAssertEqual(log.queued, 2)
        XCTAssertEqual(log.denials, ["Bash(npm run build)"])
        XCTAssertEqual(log.suggestions.count, 1)
        XCTAssertEqual(log.session?.incognito, true)
        XCTAssertEqual(log.session?.asks?.options.first, ChoiceOption(label: "A", recommended: true))
        XCTAssertNil(log.fileGuess)
    }

    func testWhereAQuestionMostLikelyBelongs() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"session":{"id":"s","ask":true},"items":[],"count":0,"fileGuess":"build"}"#)!, askedSince: 0)
        XCTAssertEqual(log.fileGuess, "build")
        XCTAssertEqual(log.session?.ask, true)
        log.reset()
        XCTAssertNil(log.fileGuess)
    }

    func testFailedMessagesStayAndGoAgain() {
        var log = ChatLog()
        let k = log.addPending("hello", spoken: true)
        log.failPending(key: k)
        XCTAssertEqual(log.items.last?.failed, true)
        XCTAssertEqual(log.retryPending(key: k)?.spoken, true)
        XCTAssertEqual(log.items.last?.failed, false)
        log.dropPending(key: k)
        XCTAssertTrue(log.items.isEmpty)
    }

    func testNotesFollowTheirPendingMessage() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"items":[{"role":"assistant","text":"hi"}],"count":1}"#)!, askedSince: 0)
        log.addPending("go")
        log.note("Got it.")
        XCTAssertEqual(log.items.map(\.text), ["hi", "go", "Got it."])
        _ = log.apply(parseJSONObject(#"{"items":[{"role":"user","text":"go"},{"role":"assistant","text":"done"}],"count":3}"#)!, askedSince: 1)
        XCTAssertEqual(log.items.map(\.text), ["hi", "go", "Got it.", "done"])
        XCTAssertEqual(log.items.map(\.id), [0, 1, 2, 3])
        XCTAssertTrue(log.items[2].local)
    }

    func testMessagesFromOthersDontConfirmPending() {
        var log = ChatLog()
        log.addPending("go")
        _ = log.apply(parseJSONObject(#"{"items":[{"role":"user","text":"go","from":{"name":"Overview","kind":"overview"}}],"count":1}"#)!, askedSince: 0)
        XCTAssertEqual(log.items.filter(\.pending).count, 1)
    }
}

final class ChatRowsTests: XCTestCase {
    private func i(_ role: String, _ text: String = "x", local: Bool = false) -> ChatItem { ChatItem(id: 0, role: role, text: text, local: local) }

    func testFoldsStepsBetweenMessages() {
        let rows = ChatRows.group([i("user"), i("tool", "Read\tFoo.kt"), i("status", "note"), i("tool", "Grep\tbar"), i("assistant"), i("status", "Stopped.")])
        XCTAssertEqual(rows.map(\.id), ["m0", "s1", "m4", "m5"])
        if case .steps(_, let items) = rows[1] {
            XCTAssertEqual(items.count, 3)
            XCTAssertEqual(ChatRows.latest(items), "Searched the code for “bar”")
        } else { XCTFail() }
    }

    func testLocalNotesStayAndRepeatedRepliesGo() {
        let rows = ChatRows.group([i("tool", "Read\ta"), i("status", "Got it.", local: true), i("assistant", "Limit hit"), i("limit", "Limit hit")])
        XCTAssertEqual(rows.map(\.id), ["s0", "m1", "m3"])
    }

    func testToolStepsInWords() {
        XCTAssertEqual(ToolSteps.step("Bash\tRun the tests\tswift test").title, "Run the tests")
        XCTAssertEqual(ToolSteps.step("Bash\tswift test\tswift test").title, "Ran the tests")
        XCTAssertEqual(ToolSteps.step("Bash\tswift test").code, "swift test")
        XCTAssertEqual(ToolSteps.bash("cd x && git status"), "Checked what changed")
        XCTAssertEqual(ToolSteps.bash("kb crew send s1 \"hello there\""), "Messaged a session: “hello there”")
        XCTAssertEqual(ToolSteps.describe("mcp__github__create_issue", ""), "github: create issue")
        XCTAssertEqual(ToolSteps.describe("WebFetch", "https://example.com/a"), "Read example.com")
        XCTAssertEqual(ToolSteps.describe("Skill", "mindmill:idea now"), "Used the mindmill:idea skill")
    }
}

final class ReplyPartsTests: XCTestCase {
    func testChoicesAndHiddenPreviews() {
        let text = "Which one?\n\n```previews\nA | /tmp/a.png\n```\n\n```choices\n- Blue (Recommended)\n- Green\n```\n"
        let parts = ReplyParts.parse(text)
        XCTAssertEqual(parts, [.text("Which one?"), .choices(ReplyChoices(options: [ChoiceOption(label: "Blue", recommended: true), ChoiceOption(label: "Green")]))])
        XCTAssertEqual(ReplyParts.trailing(text)?.options.count, 2)
    }

    func testMultiStrategyAndCode() {
        XCTAssertEqual(ReplyParts.trailing("```choices multi\n1. a\n2) b\n```")?.multi, true)
        let s = ReplyParts.trailing("```strategy\ntdd\n```")!
        XCTAssertTrue(s.strategies)
        XCTAssertEqual(s.buttons.map(\.label), ["tdd", "No strategy"])
        XCTAssertEqual(ReplyParts.answer(s, picked: [ChoiceOption(label: "tdd")]), "Use the “tdd” strategy (tdd).")
        XCTAssertEqual(ReplyParts.answer(s, picked: [ChoiceOption(label: "No strategy")]), "No strategy.")
        let m = ReplyChoices(multi: true, options: [])
        XCTAssertEqual(ReplyParts.answer(m, picked: [ChoiceOption(label: "a"), ChoiceOption(label: "b")]), "a, b")
        XCTAssertEqual(ReplyParts.parse("```swift\nlet x = 1\n```"), [.text("```swift\nlet x = 1\n```")])
    }

    func testTrailingNeedsPlainTextAfter() {
        XCTAssertNotNil(ReplyParts.trailing("```choices\na\n```\nPick one."))
        XCTAssertNil(ReplyParts.trailing("```choices\na\n```\n- a list"))
        XCTAssertNil(ReplyParts.trailing("no options"))
    }

    func testCondensedKeepsTextAndOptionsWithoutFences() {
        let reply = "Which one?\n\n```choices\nRounded (Recommended)\nFlat\n```\n\n```previews\nRounded | /tmp/a.png\n```"
        XCTAssertEqual(ReplyParts.condensed(reply), "Which one?\n• Rounded\n• Flat")
        XCTAssertEqual(ReplyParts.condensed("  Just text.  "), "Just text.")
    }

    func testDismissedItemsAndArchiveAsk() {
        XCTAssertTrue(ChatItem.parse(jsonOf(("role", "assistant"), ("text", "Which?"), ("dismissed", true))).dismissed)
        XCTAssertFalse(ChatItem.parse(jsonOf(("role", "assistant"), ("text", "Which?"))).dismissed)
        let s = SessionInfo.parse(jsonOf(("id", "b1"), ("state", "waiting"), ("needsYou", true), ("asksArchive", true)))
        XCTAssertTrue(s.asksArchive)
        XCTAssertTrue(s.needsYou)
        XCTAssertFalse(SessionInfo.parse(jsonOf(("id", "b2"))).asksArchive)
    }

    func testBackgroundSessionsCarryTheirClaudeCodeSession() {
        let s = SessionInfo.parse(jsonOf(("id", "m1"), ("state", "blocked"), ("lead", "l1"),
                                         ("background", jsonOf(("id", "bg-42"), ("name", "android-twin"), ("attach", "claude --resume bg-42")))))
        XCTAssertEqual(s.background, SessionBackground(id: "bg-42", name: "android-twin", attach: "claude --resume bg-42"))
        XCTAssertEqual(s.lead, "l1")
        XCTAssertEqual(SessionInfo.parse(jsonOf(("id", "m2"), ("background", jsonOf()))).background, SessionBackground(id: "", name: "", attach: ""))
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "m3"))).background)
    }

    func testBackgroundPromptsSayWhatTheyWaitFor() {
        let s = SessionInfo.parse(jsonOf(("id", "m1"), ("state", "blocked"),
                                         ("background", jsonOf(("id", "bg-42"), ("prompt", jsonOf(
                                             ("title", "Allow Bash?"), ("detail", "./gradlew assembleDebug"),
                                             ("options", ["Yes", "Yes, and don't ask again", "No"])))))))
        XCTAssertEqual(s.background?.prompt, BackgroundPrompt(title: "Allow Bash?", detail: "./gradlew assembleDebug",
                                                             options: ["Yes", "Yes, and don't ask again", "No"]))
        let bare = SessionInfo.parse(jsonOf(("id", "m2"), ("background", jsonOf(("id", "bg"), ("prompt", jsonOf(
            ("title", "Use the new MCP server?"), ("options", ["Use it", "Not now"])))))))
        XCTAssertEqual(bare.background?.prompt, BackgroundPrompt(title: "Use the new MCP server?", options: ["Use it", "Not now"]))
        let perm = SessionInfo.parse(jsonOf(("id", "m5"), ("background", jsonOf(("id", "bg"), ("prompt", jsonOf(
            ("title", "Allow it to run a command?"), ("detail", "rm -rf build"), ("options", ["Allow", "Don’t allow"]),
            ("permission", true)))))))
        XCTAssertEqual(perm.background?.prompt, BackgroundPrompt(title: "Allow it to run a command?", detail: "rm -rf build",
                                                                 options: ["Allow", "Don’t allow"], permission: true))
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "m3"), ("background", jsonOf(("id", "bg"))))).background?.prompt)
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "m4"), ("background", jsonOf(("id", "bg"), ("prompt", jsonOf()))))).background?.prompt)
    }

    func testTrustAsksCarryFoldersAndWhy() {
        let s = SessionInfo.parse(jsonOf(("id", "t1"), ("state", "waiting"),
                                         ("trustAsk", jsonOf(("folders", ["/Users/me/projects/app", "/opt/work"]), ("why", "To start a background session")))))
        XCTAssertEqual(s.trustAsk?.folders, ["/Users/me/projects/app", "/opt/work"])
        XCTAssertEqual(s.trustAsk?.title, "Trust these folders in Claude Code?")
        XCTAssertTrue(s.trustAsk?.caption.hasPrefix("To start a background session. Claude Code can then run sessions there") == true)
        let one = SessionInfo.parse(jsonOf(("id", "t2"), ("trustAsk", jsonOf(("folders", ["/opt/work"]))))).trustAsk
        XCTAssertEqual(one?.title, "Trust this folder in Claude Code?")
        XCTAssertTrue(one?.caption.hasPrefix("Claude Code can then") == true)
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "t3"), ("trustAsk", jsonOf(("folders", [String]()))))).trustAsk)
        XCTAssertNil(SessionInfo.parse(jsonOf(("id", "t4"))).trustAsk)
        XCTAssertEqual(TrustAsk.tilde("/Users/me/projects/app"), "~/projects/app")
        XCTAssertEqual(TrustAsk.tilde("/Users/me"), "~")
        XCTAssertEqual(TrustAsk.tilde("/opt/work"), "/opt/work")
    }

    func testActiveAndWaitingIndex() {
        let items = [ChatItem(id: 0, role: "user", text: "q"), ChatItem(id: 1, role: "assistant", text: "```choices\na\n```"), ChatItem(id: 2, role: "tool", text: "Read\tx")]
        XCTAssertEqual(ReplyParts.activeIndex(items, busy: false), 1)
        XCTAssertNil(ReplyParts.activeIndex(items, busy: true))
        XCTAssertNil(ReplyParts.activeIndex(items, busy: false, leftBehind: true))
        XCTAssertEqual(ReplyParts.waitingIndex(items, busy: false), 1)
        XCTAssertNil(ReplyParts.waitingIndex(items + [ChatItem(id: 3, role: "user", text: "more", pending: true)], busy: false))
    }
}

final class SessionListTests: XCTestCase {
    func testBuildPutsFactorySessionsQuestionsAndOverview() {
        let all = [
            SessionInfo(id: "boss", space: "build", role: "overseer", state: "waiting"),
            { var s = SessionInfo(id: "about", space: "build", updated: 3, scope: "web"); s.aboutFactoryId = "f1"; return s }(),
            { var s = SessionInfo(id: "q", space: "build", updated: 2, scope: "web"); s.ask = true; return s }(),
            SessionInfo(id: "w", space: "build", updated: 1, scope: "web"),
        ]
        let f = Factory.parse(parseJSONObject(#"{"id":"f1","name":"Bugs"}"#)!)
        let g = SessionGroups.build(all, scopes: [("web", "Web")], factories: [f])
        XCTAssertEqual(g.groups.map(\.title), ["Overview", "Web", "Questions"])
        XCTAssertEqual(g.factories.first?.rows.map(\.id), ["about"])
        XCTAssertEqual(g.factories.first?.rows.first?.indent, 1)
    }

    func testFilteredListsOnlyWhatTheTileCounted() {
        let all = [
            SessionInfo(id: "a", space: "build", state: "waiting", scope: "web"),
            SessionInfo(id: "b", space: "build", state: "working", busy: true, scope: "web"),
            { var s = SessionInfo(id: "c", space: "build", busy: true); s.ask = true; return s }(),
            SessionInfo(id: "p", space: "plan", state: "waiting"),
        ]
        let needs = SessionGroups.filtered(all, filter: .needsYou, space: .build, scopes: [("web", "Web")])
        XCTAssertEqual(needs.groups.flatMap(\.rows).map(\.id), ["a"])
        let working = SessionGroups.filtered(all, filter: .working, space: .build, scopes: [("web", "Web")])
        XCTAssertEqual(working.groups.flatMap(\.rows).map(\.id), ["b"])
        XCTAssertEqual(SessionGroups.filtered(all, filter: .needsYou, space: .plan, scopes: []).groups.flatMap(\.rows).map(\.id), ["p"])
    }

    func testRestoreAndLinkHome() {
        XCTAssertEqual(RestoreOutcome.parse(parseJSONObject(#"{"gone":true,"message":"Gone."}"#)!), .gone("Gone."))
        if case .restored(let s) = RestoreOutcome.parse(parseJSONObject(#"{"restored":true,"session":{"id":"s","title":"T"}}"#)!) {
            XCTAssertEqual(s?.title, "T")
        } else { XCTFail() }
        XCTAssertEqual(RestoreOutcome.linkHome(SessionInfo(id: "link:meeting:x")), "It lives with its meeting.")
    }

    func testNewSessionSpec() {
        let plan = NewSessionSpec(mode: "plan", ask: true, factory: nil, incognito: true)
        XCTAssertEqual(plan.params(message: "hi", scope: "web"),
                       jsonOf(("space", "plan"), ("scope", "web"), ("message", "hi"), ("assistant", true), ("ask", true), ("incognito", true)))
        let f = NewSessionSpec(mode: "plan", ask: true, factory: "f1", incognito: false)
        XCTAssertEqual(f.params(message: nil, scope: "web"), jsonOf(("space", "build"), ("factory", "f1")))
    }

    func testSubtitle() {
        var s = SessionInfo(id: "s", state: "stopped", count: 3, origin: "acme/research/x")
        s.factoryName = "Bugs"
        s.factoryItem = 7
        XCTAssertEqual(SessionGroups.subtitle(s, updated: "today"), "Not running · Factory: Bugs · #7 · From Research · today · 3 messages")
    }
}
