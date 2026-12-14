import XCTest
@testable import MindWheelCore

final class ActionTests: XCTestCase {
    let listJSON = #"""
    {"areas":["Backlog","Factories"],"actions":[
      {"name":"workitem.create","area":"Backlog","risk":"external","about":"Create.","input":{"type":"object","required":["title"],
        "properties":{"scope":{"type":"string"},"title":{"type":"string"},"kind":{"type":"string","enum":["pbi","bug"]},"max_parallel":{"type":"integer"},"tags":{"type":"array"},"urgent":{"type":"boolean"}}}},
      {"name":"factory.start","area":"Factories","risk":"write","about":"Start.","input":{"type":"object","required":["factory"],"properties":{"factory":{"type":"string"}}}},
      {"name":"zzz.other","risk":"read","about":"Other."},
      {"name":""}
    ]}
    """#

    func testCatalogParsesAndGroupsInTheMacsOrder() {
        let r = parseJSONObject(listJSON)!
        let actions = ActionInfo.list(r)
        XCTAssertEqual(actions.map(\.name), ["workitem.create", "factory.start", "zzz.other"])
        let create = actions[0]
        XCTAssertTrue(create.isRisky)
        XCTAssertEqual(create.params.map(\.name), ["title", "kind", "max_parallel", "tags", "urgent", "scope"], "required first, scope last, else schema order")
        XCTAssertEqual(create.params[1].choices, ["pbi", "bug"])
        XCTAssertEqual(create.title, "Workitem create")
        let grouped = ActionInfo.grouped(actions, order: ActionInfo.areaOrder(r))
        XCTAssertEqual(grouped.map(\.area), ["Backlog", "Factories", "zzz"])
        XCTAssertTrue(actions[2].matches("other"))
        XCTAssertFalse(actions[2].matches("factory"))
    }

    func testFormChecksAndTypesValues() {
        let create = ActionInfo.list(parseJSONObject(listJSON)!)[0]
        var v = ActionForm.initial(create.params, defaults: ["scope": "acme"])
        XCTAssertEqual(ActionForm.problems(create.params, v)["title"], "Needed")
        v["title"] = "Apple Pay"
        v["kind"] = "story"
        v["max_parallel"] = "two"
        XCTAssertEqual(ActionForm.problems(create.params, v), ["kind": "One of pbi, bug", "max_parallel": "A whole number"])
        v["kind"] = "bug"
        v["max_parallel"] = "3"
        v["tags"] = "a, b\nc"
        v["urgent"] = "true"
        XCTAssertTrue(ActionForm.problems(create.params, v).isEmpty)
        XCTAssertEqual(ActionForm.toParams(create.params, v).encoded,
                       #"{"title":"Apple Pay","kind":"bug","max_parallel":3,"tags":["a","b","c"],"urgent":true,"scope":"acme"}"#)
    }

    @MainActor
    func testRunnerAsksBeforeRiskyActions() async throws {
        var calls: [String] = []
        var answer = true
        let runner = ActionRunner(call: { method, params in
            calls.append(method)
            switch method {
            case "action.run": return parseJSONObject(#"{"status":"needs_confirmation","speech":"Stop it?","token":"t1"}"#)!
            case "action.confirm": return parseJSONObject(#"{"status":"done","speech":"Stopped."}"#)!
            default: return parseJSONObject(#"{"status":"cancelled"}"#)!
            }
        }, ask: { q in XCTAssertEqual(q, "Stop it?"); return answer })
        let yes = try await runner.run("factory.stop")
        XCTAssertEqual(yes.status, .done)
        XCTAssertEqual(calls, ["action.run", "action.confirm"])
        calls = []
        answer = false
        let no = try await runner.run("factory.stop")
        XCTAssertEqual(no.status, .cancelled)
        XCTAssertEqual(calls, ["action.run", "action.cancel"])
    }

    func testDataViewShowsRowsFieldsAndLinks() {
        let data = JSON.parse(#"{"day":"2026-11-23","items":[{"id":4211,"title":"Apple Pay","state":"Active"},{"id":"acme/facts/x","section":"facts","title":"A fact"}],"notes":"short"}"#)
        let blocks = DataView.blocks(data)
        guard case let .fields(nil, fields) = blocks[0], case let .rows(label, rows) = blocks[1] else { return XCTFail("\(blocks)") }
        XCTAssertEqual(fields.map(\.key), ["Day", "Notes"])
        XCTAssertEqual(label, "Items")
        XCTAssertEqual(rows[0].title, "#4211 Apple Pay")
        XCTAssertEqual(rows[0].link, .workItem(id: 4211))
        XCTAssertEqual(rows[1].link, .entry(id: "acme/facts/x"))
        XCTAssertEqual(humanize("maxParallel"), "Max parallel")
        XCTAssertEqual(humanize("open_prs"), "Open PRs")
    }
}

final class StructureTests: XCTestCase {
    func testPhoneStructureAddsHomeAndMergesBuildSessions() {
        let o = parseJSONObject(#"""
        {"modes":[{"id":"plan","sections":[{"id":"sessions","needsYou":true,"count":3},{"id":"facts","group":"Planning"}]},
                  {"id":"build","sections":[{"id":"factories"},{"id":"scope:ios","count":2,"needsYou":1},{"id":"scope:web","count":1},{"id":"testing"},{"id":"archived","count":4}]}]}
        """#)!
        let s = AppStructure.parse(o)!.forPhone()
        XCTAssertEqual(s.sections(.plan).map(\.id), ["home", "sessions", "facts"])
        XCTAssertEqual(s.sections(.plan)[1].needsYou, 3)
        XCTAssertEqual(s.sections(.build).map(\.id), ["overview", "factories", "sessions", "testing"])
        XCTAssertEqual(s.sections(.build)[2].count, 3)
        XCTAssertEqual(s.needsYou(.build), 1)
    }

    func testOlderMacsGetTheBuiltInStructure() {
        XCTAssertNil(AppStructure.parse(JSONObject()))
        let s = AppStructure.default(kbSections: ["facts"]).forPhone()
        XCTAssertTrue(s.sections(.plan).contains { $0.id == "facts" })
        XCTAssertFalse(s.sections(.plan).contains { $0.id == "research" })
        XCTAssertEqual(s.sections(.plan).first?.id, "home")
    }

    func testTabBarTakesTheMostImportantSections() {
        let plan = ["home", "today", "sessions", "facts", "backlog", "meetings"].map { NavSection(id: $0, title: NavSection.defaultTitle($0)) }
        XCTAssertEqual(PhoneBar.primary(.plan, plan).map(\.id), ["home", "sessions", "backlog", "meetings"])
        XCTAssertEqual(PhoneBar.overflow(.plan, plan).map(\.id), ["today", "facts"])
        XCTAssertEqual(PhoneBar.label(NavSection(id: "pullRequests", title: "Pull requests")), "PRs")
        XCTAssertEqual(PhoneBar.label(NavSection(id: "factories", title: "Software Factories")), "Factories")
    }

    func testSectionsGoToTheirScreens() {
        XCTAssertEqual(NavSection(id: "sessions", title: "").route(mode: .build), .sessions(space: "build"))
        XCTAssertEqual(NavSection(id: "overview", title: "").route(mode: .build), .myWork)
        XCTAssertEqual(NavSection(id: "research", title: "").route(mode: .plan), .facts(section: "research", proposed: false))
        XCTAssertEqual(NavSection(id: "custom", title: "Custom").route(mode: .plan), .allActions(area: "Custom"))
        XCTAssertEqual(NavSection(id: "custom", title: "Custom").route(mode: .plan, kbSections: ["custom"]), .facts(section: "custom", proposed: false))
    }
}

final class SessionGroupTests: XCTestCase {
    let now: TimeInterval = 1_000_000_000

    func testPlanSessionsGroupByKindWithOlderAndArchivedFolded() {
        let all = [
            SessionInfo(id: "a", space: "plan", role: "assistant", updated: now - 10),
            SessionInfo(id: "r", space: "plan", updated: now - 20, kind: "research"),
            SessionInfo(id: "old", space: "plan", updated: now - 30 * 86400, kind: "research"),
            SessionInfo(id: "oldWaiting", space: "plan", state: "waiting", updated: now - 30 * 86400, kind: "ideas"),
            SessionInfo(id: "arch", space: "plan", updated: now - 5, kind: "ideas", archived: true),
            SessionInfo(id: "x", space: "plan", updated: now - 1, kind: "brandNew"),
            SessionInfo(id: "b", space: "build"),
        ]
        let g = SessionGroups.plan(all, now: now)
        XCTAssertEqual(g.groups.map(\.id), ["assistant", "research", "ideas", "brandNew"])
        XCTAssertEqual(g.groups.last?.title, "Brand new")
        XCTAssertEqual(g.older.map(\.id), ["old"])
        XCTAssertEqual(g.archived.map(\.id), ["arch"])
        XCTAssertFalse(g.archived[0].needsYou)
        XCTAssertEqual(SessionGroups.withOverrides(all, ["r": true]).first { $0.id == "r" }?.archived, true)
        XCTAssertEqual(SessionGroups.originTitle("acme/research/2026-x"), "From Research")
        XCTAssertEqual(SessionGroups.originTitle("goals/run"), "From Goals")
    }

    func testBuildSessionsGroupByProjectWithHelpersUnderTheirLead() {
        let all = [
            SessionInfo(id: "lead", space: "build", role: "lead", updated: 3, scope: "ios"),
            SessionInfo(id: "help", space: "build", role: "member", updated: 4, scope: "ios", lead: "lead"),
            SessionInfo(id: "web", space: "build", updated: 2, scope: "web"),
            SessionInfo(id: "none", space: "build", updated: 1),
            SessionInfo(id: "boss", space: "build", role: "overseer"),
        ]
        let g = SessionGroups.build(all, scopes: [("web", "Web"), ("ios", "iOS")])
        XCTAssertEqual(g.groups.map(\.title), ["Web", "iOS", "No project"])
        XCTAssertEqual(g.groups[1].rows.map(\.id), ["lead", "help"])
        XCTAssertEqual(g.groups[1].rows[1].indent, 1)
    }
}

final class ChatLogTests: XCTestCase {
    func testAppliesSinceAndPendingMessagesGiveWay() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"session":{"busy":true,"title":"T"},"items":[{"role":"user","text":"hi"},{"role":"assistant","text":"hello"}],"count":2}"#)!, askedSince: 0)
        XCTAssertEqual(log.since, 2)
        XCTAssertTrue(log.busy)
        log.addPending("next")
        XCTAssertEqual(log.items.last?.pending, true)
        _ = log.apply(parseJSONObject(#"{"items":[{"role":"user","text":"next "}],"count":3}"#)!, askedSince: 2)
        XCTAssertEqual(log.items.map(\.text), ["hi", "hello", "next "])
        XCTAssertFalse(log.items.contains { $0.pending })
        XCTAssertFalse(log.isBehind(count: 3))
        XCTAssertTrue(log.isBehind(count: 4))
    }

    func testStartsOverWhenTheMacHasFewer() {
        var log = ChatLog()
        _ = log.apply(parseJSONObject(#"{"items":[{"role":"user","text":"a"},{"role":"user","text":"b"}],"count":2}"#)!, askedSince: 0)
        XCTAssertTrue(log.apply(parseJSONObject(#"{"items":[],"count":1}"#)!, askedSince: 2))
    }
}

final class ModelParsingTests: XCTestCase {
    func testCalendarDaysAndClock() {
        let today = Date()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        XCTAssertEqual(CalendarEvent.dayTitle(f.string(from: today), today: today), "Today")
        XCTAssertEqual(CalendarEvent.clock("2026-11-23T09:30:00+01:00"), "09:30")
        let e = CalendarEvent.parse(parseJSONObject(#"{"id":"e","title":"Sync","date":"x","start":"14:00","end":"14:30","online":true,"status":"live"}"#)!)
        XCTAssertFalse(e.canStart)
        XCTAssertEqual(e.whenText(), "x · 14:00–14:30 · online · live now")
    }

    func testSessionNeedsYouFromStateWhenTheMacDoesNotSay() {
        XCTAssertTrue(SessionInfo.parse(parseJSONObject(#"{"id":"s","state":"blocked"}"#)!).needsYou)
        XCTAssertFalse(SessionInfo.parse(parseJSONObject(#"{"id":"s","state":"blocked","needsYou":false}"#)!).needsYou)
        XCTAssertTrue(SessionInfo.parse(parseJSONObject(#"{"id":"link:x","link":{"screen":"meeting","id":"m"}}"#)!).isLink)
    }
}
