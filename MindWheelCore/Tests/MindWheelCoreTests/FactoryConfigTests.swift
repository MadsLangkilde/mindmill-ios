import XCTest
@testable import MindWheelCore

final class FactoryConfigTests: XCTestCase {
    let answer = parseJSONObject(#"""
    {"factory": {"id": "f1", "name": "Night shift", "status": "paused", "running": true},
     "rules": {"scopes": ["billing"], "assignedToMe": true, "pbis": true, "bugs": false, "sprint": "any",
               "questions": "checkpointsOnly", "checkpoints": ["planReady", "beforePR"],
               "customCheckpoints": [{"id": "C1", "title": "Before touching payments", "instruction": "", "on": true}, "Legacy ask"],
               "strategyRules": [{"id": "R1", "match": "tag", "value": "ble", "strategy": "tdd"}],
               "askTexts": {"planReady": "Show me the plan"},
               "maxParallel": 2, "duration": "until", "until": "2026-11-24T06:00:00Z",
               "futureRule": {"x": 1}},
     "problems": ["Pick at least one scope", {"message": "Nothing to ask at"}],
     "options": {"strategies": [{"slug": "tdd", "title": "Test first"}],
                 "checkpoints": [{"id": "planReady", "title": "Plan ready", "detail": "Steps first"}],
                 "maxParallel": [1, 2, 3]}}
    """#)!

    let until = ISO8601DateFormatter().date(from: "2026-11-24T06:00:00Z")!

    func testParsesTheEditorAnswer() {
        let c = FactoryConfig.parse(answer)
        XCTAssertEqual(c.draft.id, "f1")
        XCTAssertEqual(c.draft.name, "Night shift")
        XCTAssertEqual(c.status, "paused")
        XCTAssertTrue(c.running)
        XCTAssertEqual(c.problems, ["Pick at least one scope", "Nothing to ask at"])
        XCTAssertEqual(c.options.strategies.map(\.id), ["tdd"])
        XCTAssertEqual(c.options.maxParallel, [1, 2, 3])
        XCTAssertEqual(c.options.sprint.count, 3)
        XCTAssertEqual(c.draft.scopes, ["billing"])
        XCTAssertFalse(c.draft.bugs)
        XCTAssertEqual(c.draft.sprint, "any")
        XCTAssertEqual(c.draft.maxParallel, 2)
        XCTAssertEqual(c.draft.until, until)
        XCTAssertEqual(c.draft.customAsks.map(\.title), ["Before touching payments", "Legacy ask"])
        XCTAssertEqual(c.draft.strategyRules.map(\.value), ["ble"])
        XCTAssertEqual(c.draft.askTexts["planReady"], "Show me the plan")
    }

    func testNewFactoryHasNoIdAndDefaults() {
        let c = FactoryConfig.parse(jsonOf(("factory", JSON.null), ("name", "Software Factory 2"), ("rules", jsonOf(("scopes", ["billing"])))))
        XCTAssertNil(c.draft.id)
        XCTAssertEqual(c.draft.name, "Software Factory 2")
        XCTAssertTrue(c.draft.assignedToMe)
        XCTAssertTrue(c.draft.pbis && c.draft.bugs)
        XCTAssertEqual(c.draft.maxParallel, 3)
        XCTAssertEqual(c.draft.checkpoints, ["missingKnowledge", "beforePR"])
        XCTAssertEqual(c.draft.localProblems(), [])
        XCTAssertEqual(c.draft.withName(" ").localProblems(), ["Give the factory a name."])
        XCTAssertEqual(c.draft.withScopes([]).localProblems(), ["Choose at least one project."])
        let silent = c.draft.setChoice("questions", "checkpointsOnly").withCheckpoint("missingKnowledge", false).withCheckpoint("beforePR", false)
        XCTAssertEqual(silent.localProblems(), ["Tick at least one moment to ask, or turn asking off."])
        XCTAssertEqual(silent.setChoice("questions", "never").localProblems(), [])
    }

    func testEditsKeepUnknownKeys() {
        let d = FactoryConfig.parse(answer).draft
            .setBool("bugs", true)
            .setChoice("sprint", "current")
            .withMaxParallel(4)
            .withCheckpoint("designChoice", true)
            .withCheckpoint("beforePR", false)
            .withScopes(["billing", "web", "billing"])
            .withName("Day shift")
        let r = d.rules
        XCTAssertEqual(r["futureRule"], .object(parseJSONObject(#"{"x": 1}"#)!))
        XCTAssertEqual(r["bugs"], .bool(true))
        XCTAssertEqual(r["maxParallel"], .number(4))
        XCTAssertEqual(r["checkpoints"], .array([.string("designChoice"), .string("planReady")]))
        XCTAssertEqual(d.scopes, ["billing", "web"])
        XCTAssertEqual(r.keys.first, "scopes", "keys keep their order")
        let save = d.forSave()
        XCTAssertEqual(save["id"], .string("f1"))
        XCTAssertEqual(save["name"], .string("Day shift"))
        XCTAssertEqual(save["rules"], .object(r))
    }

    func testRulesAndAsksEditInPlace() {
        let d = FactoryConfig.parse(answer).draft
        let rules = d.strategyRules + [FactoryDraft.StrategyRule.new("title").with(value: "login", strategy: "")]
        let d2 = d.withStrategyRules(rules.map { $0.id == "R1" ? $0.with(strategy: "review") : $0 })
        XCTAssertEqual(d2.strategyRules.map(\.strategy), ["review", ""])
        XCTAssertEqual(d2.strategyRules.first?.id, "R1")
        XCTAssertFalse(d2.strategyRules.last!.id.isEmpty)

        let asks = d.customAsks.map { $0.title == "Legacy ask" ? $0.with(instruction: "Say why", on: false) : $0 }
        let d3 = d.withCustomAsks(asks)
        XCTAssertEqual(d3.customAsks.map(\.on), [true, false])
        XCTAssertEqual(d3.customAsks.last?.instruction, "Say why")

        let d4 = d.withAskText("planReady", "  ").withAskText("unsure", "Ask me about money")
        XCTAssertEqual(d4.askTexts, ["unsure": "Ask me about money"])
    }

    func testDuplicateDropsTheId() {
        let copy = FactoryConfig.parse(answer).draft.duplicate("Night shift copy")
        XCTAssertNil(copy.id)
        XCTAssertNil(copy.forSave()["id"])
        XCTAssertEqual(copy.forSave()["name"], .string("Night shift copy"))
        XCTAssertEqual(copy.rules, FactoryConfig.parse(answer).draft.rules)
    }

    func testCheckpointsFollowDelivery() {
        let fromMac = FactoryOptions.parse(parseJSONObject(#"""
        {"checkpoints": [{"id": "planReady", "title": "Plan ready", "requires": []},
           {"id": "beforePR", "title": "Before the PR", "requires": ["openPRs"]},
           {"id": "beforeComplete", "title": "Before merging", "requires": ["openPRs", "completePRs"]}]}
        """#)).checkpoints
        let d = FactoryConfig.parse(answer).draft
        XCTAssertEqual(d.askableCheckpoints(fromMac).map(\.id), ["planReady", "beforePR"])
        XCTAssertEqual(d.setBool("openPRs", false).askableCheckpoints(fromMac).map(\.id), ["planReady"])
        XCTAssertEqual(d.setBool("completePRs", true).askableCheckpoints(fromMac).count, 3)
        let known = d.askableCheckpoints([]).map(\.id)
        XCTAssertTrue(known.contains("beforePR") && !known.contains("beforeComplete") && known.contains("missingKnowledge"))
    }

    func testWhenTheCodeIsDoneIsOneChoice() throws {
        let opts = FactoryOptions.parse(parseJSONObject(#"""
        {"delivery": [{"id": "pullRequest", "title": "Open a pull request; you merge it", "summary": "Opens a PR.", "openPRs": true},
                      {"id": "main", "title": "Merge into main myself", "summary": "Merges into main.", "openPRs": false, "mergeToMain": true}],
         "checkpoints": [{"id": "beforePR", "title": "Before the PR", "requires": ["openPRs"]},
                         {"id": "beforeMerge", "title": "Before it merges into main", "requires": ["mergeToMain"], "unless": ["openPRs"]}]}
        """#))
        XCTAssertEqual(opts.delivery.map(\.id), ["pullRequest", "main"])
        XCTAssertEqual(FactoryOptions.parse(parseJSONObject("{}")).delivery.map(\.id), ["pullRequest", "pullRequestCompleted", "branch"])
        let d = FactoryConfig.parse(answer).draft
        XCTAssertEqual(d.delivery(opts.delivery)?.id, "pullRequest")
        let main = try XCTUnwrap(opts.delivery.last)
        let toMain = d.withDelivery(main)
        XCTAssertFalse(toMain.openPRs)
        XCTAssertTrue(toMain.mergeToMain)
        XCTAssertEqual(toMain.delivery(opts.delivery)?.id, "main")
        XCTAssertEqual(toMain.askableCheckpoints(opts.checkpoints).map(\.id), ["beforeMerge"])
        XCTAssertEqual(d.askableCheckpoints(opts.checkpoints).map(\.id), ["beforePR"])
        let completed = d.setBool("completePRs", true)
        XCTAssertEqual(completed.delivery(FactoryChoices.delivery)?.id, "pullRequestCompleted")
        XCTAssertEqual(d.setBool("openPRs", false).setBool("completePRs", true).delivery(FactoryChoices.delivery)?.id, "branch",
                       "completing needs a pull request, so it does the same as pushing only")
    }

    func testLocalProblems() {
        let d = FactoryConfig.parse(answer).draft
            .setBool("pbis", false)
            .withStrategyRules([FactoryDraft.StrategyRule.new("tag")])
            .withCustomAsks([FactoryDraft.CustomAsk.new("")])
        XCTAssertEqual(d.localProblems(), ["Pick PBIs, bugs or both.", "Rule 1 needs a value.", "Your ask 1 needs a title."])
    }

    func testDatesReadAndWriteBothForms() {
        XCTAssertEqual(FactoryDates.write(until, like: nil), .string("2026-11-24T06:00:00Z"))
        let swift = FactoryDates.write(until, like: .number(800_000_000))
        XCTAssertEqual(FactoryDates.read(swift), until)
        XCTAssertEqual(FactoryDates.read(.number(until.timeIntervalSince1970)), until)
        XCTAssertNil(FactoryDates.read(.string("soon")))
    }
}
