import XCTest
@testable import MindWheelCore

final class TestSourcesTests: XCTestCase {
    private let sources = TestSources.parse(parseJSONObject(#"""
    {"local": {"branch": "main"},
     "sessions": [
       {"id": "s1", "title": "Fix the login flow", "branch": "feature/team/1234-login-flow"},
       {"id": "s2", "title": "A very long session title that goes on and on about what it does", "branch": ""},
       {"id": "s3", "title": "Short", "branch": "short"},
       {"title": "no id: skipped"}
     ]}
    """#)!)

    func testParsesTheMacsVersionAndTheSessionsVersions() {
        XCTAssertEqual(sources.localBranch, "main")
        XCTAssertEqual(sources.sessions.map(\.id), ["s1", "s2", "s3"])
        XCTAssertEqual(sources.find("s1"), BuildSource(id: "s1", title: "Fix the login flow", branch: "feature/team/1234-login-flow"))
        XCTAssertNil(sources.find("s2")?.branch)
        XCTAssertTrue(sources.supported)
        let bare = TestSources.parse(parseJSONObject("{}")!)
        XCTAssertNil(bare.localBranch)
        XCTAssertEqual(bare.localLabel, "The project's own copy")
        XCTAssertTrue(bare.sessions.isEmpty)
    }

    func testLabelsShowTheTitleAndTheLastPartOfTheBranchShortened() throws {
        let login = try XCTUnwrap(sources.find("s1"))
        XCTAssertEqual(login.label, "“Fix the login flow” (1234-login-flow)")
        XCTAssertEqual(login.fullLabel, "“Fix the login flow”, on feature/team/1234-login-flow")
        XCTAssertTrue(login.isShortened)
        let long = try XCTUnwrap(sources.find("s2"))
        XCTAssertEqual(long.label, "“A very long session title that goes on…”")
        XCTAssertTrue(long.isShortened)
        let short = try XCTUnwrap(sources.find("s3"))
        XCTAssertEqual(short.label, "“Short” (short)")
        XCTAssertFalse(short.isShortened)

        XCTAssertEqual(sources.localLabel, "The project's own copy (main)")
        XCTAssertFalse(sources.isLocalShortened)
        let longBranch = TestSources(localBranch: "release/2026-11/the-big-winter-update", sessions: [])
        XCTAssertEqual(longBranch.localLabel, "The project's own copy (release/2026-11/the-big-winte…)")
        XCTAssertEqual(longBranch.localFullLabel, "The project's own copy, on release/2026-11/the-big-winter-update")
        XCTAssertTrue(longBranch.isLocalShortened)
        XCTAssertEqual(BuildSource.lastPart("a/b/x"), "x")
        XCTAssertEqual(BuildSource.lastPart("plain"), "plain")
    }

    func testBuildBuildsThePickedSessionOnlyWhileItIsListed() {
        let login = sources.find("s1")
        XCTAssertEqual(TestSources.sessionToBuild(login, sources), "s1")
        XCTAssertNil(TestSources.sessionToBuild(nil, sources))
        XCTAssertNil(TestSources.sessionToBuild(BuildSource(id: "gone", title: "Gone"), sources))
        XCTAssertEqual(TestSources.sessionToBuild(login, nil), "s1")
        XCTAssertNil(TestSources.sessionToBuild(login, .missing))
    }

    func testThePickIsKeptPerScopeAndGoesBackToTheMacsVersionWhenItsSessionIsGone() throws {
        var picks = BuildFromPicks()
        let login = try XCTUnwrap(sources.find("s1"))
        picks.pick("acme", login)
        picks.pick("other", sources.find("s3"))
        XCTAssertEqual(picks.of("acme"), login)
        XCTAssertNil(picks.of("billing"))

        var renamed = login
        renamed.title = "Fix the login flow, again"
        picks.reconcile("acme", TestSources(localBranch: nil, sessions: [renamed]))
        XCTAssertEqual(picks.of("acme")?.title, "Fix the login flow, again")
        picks.reconcile("acme", TestSources(localBranch: "main", sessions: [BuildSource(id: "s9", title: "Another")]))
        XCTAssertNil(picks.of("acme"))
        XCTAssertEqual(picks.of("other")?.id, "s3")
        picks.reconcile("other", .missing)
        XCTAssertNil(picks.of("other"))

        picks.pick(nil, login)
        XCTAssertEqual(picks.of(nil), login)
        picks.clear()
        XCTAssertTrue(picks.picks.isEmpty)
    }

    func testTheLogAndItsFirstError() {
        let log = BuildLog.parse(parseJSONObject(#"{"log": "** BUILD FAILED **\nerror: x", "firstError": "Cannot find 'foo' in scope", "live": true}"#)!)
        XCTAssertEqual(log.log, "** BUILD FAILED **\nerror: x")
        XCTAssertEqual(log.firstError, "Cannot find 'foo' in scope")
        XCTAssertTrue(log.live)
        XCTAssertNil(BuildLog.parse(parseJSONObject(#"{"log": "ok", "firstError": null}"#)!).firstError)
        XCTAssertNil(BuildLog.parse(parseJSONObject(#"{"log": "ok", "firstError": " "}"#)!).firstError)
        XCTAssertEqual(BuildLog.parse(parseJSONObject("{}")!).log, "")
    }

    func testADeliverySaysWhetherItHasALogAndWhoseVersionItIs() throws {
        let d = try XCTUnwrap(Delivery.parse(parseJSONObject(#"{"id": "d1", "kind": "url", "title": "App", "state": "failed", "hasLog": true, "session": "s1", "step": "Archiving", "fixes": "d0", "fix": {"session": "s2", "title": "Fix it", "state": "needsYou"}}"#)!))
        XCTAssertTrue(d.hasLog)
        XCTAssertEqual(d.session, "s1")
        XCTAssertEqual(d.step, "Archiving")
        XCTAssertEqual(d.fixes, "d0")
        XCTAssertEqual(d.fix, DeliveryFix(session: "s2", title: "Fix it", state: .needsYou))
        XCTAssertTrue(d.fix?.pending == true)
        XCTAssertTrue(d.wentWrong)
        let old = try XCTUnwrap(Delivery.parse(parseJSONObject(#"{"id": "d2", "kind": "url", "title": "App", "session": null, "fix": {"state": "working"}}"#)!))
        XCTAssertFalse(old.hasLog)
        XCTAssertNil(old.session)
        XCTAssertNil(old.fix, "a fix without its session isn't one")
    }

    func testAFixAskedForNamesItsSession() {
        XCTAssertEqual(FixAsked.parse(parseJSONObject(#"{"session": "s9", "title": "Fix the App build", "continued": false, "speech": "Started it."}"#)!),
                       FixAsked(session: "s9", title: "Fix the App build", continued: false, speech: "Started it."))
        XCTAssertTrue(FixAsked.parse(parseJSONObject(#"{"session": "s1", "continued": true}"#)!)?.speech.contains("the session") == true)
        XCTAssertNil(FixAsked.parse(parseJSONObject(#"{"speech": "x"}"#)!))
    }

    func testTheMacNamesWhatItBuildsWithoutASession() {
        let latest = TestSources.parse(parseJSONObject(#"{"local": {"branch": "main", "latest": true, "title": "Latest main"}, "sessions": []}"#)!)
        XCTAssertEqual(latest.localLabel, "Latest main")
        XCTAssertEqual(latest.localFullLabel, "Latest main")
        XCTAssertFalse(latest.isLocalShortened)
        XCTAssertTrue(latest.localLatest)
        let long = TestSources(localBranch: nil, sessions: [], localTitle: "Latest release/2026-11/the-big-winter-update-for-everyone")
        XCTAssertTrue(long.isLocalShortened)
        XCTAssertEqual(long.localFullLabel, long.localTitle)
    }

    func testTargetsSayWhatTheyAreAndWhatTheMacDoesForThem() {
        let status = parseJSONObject(#"""
        {"targets": [
          {"id": "ios", "title": "iPhone app", "type": "ios", "kind": "url", "ready": true, "working": {"step": "Archiving", "since": 100}},
          {"id": "web", "title": "Website", "type": "web", "kind": "url", "ready": false,
           "checklist": [{"title": "Node", "status": "missing"}, {"title": "Tailscale", "status": "missing", "required": false}, {"title": "Git", "status": "ok"}]},
          {"id": "android", "title": "Android app", "type": "android", "kind": "apk", "ready": true}
         ],
         "deliveries": [{"id": "d1", "target": "web", "state": "building"}]}
        """#)
        let t = TestTarget.list(status)
        XCTAssertEqual(t.map(\.id), ["ios", "web", "android"])
        XCTAssertEqual(t.filter { TestTarget.forIPhone($0.type) }.map(\.id), ["ios", "web"])
        XCTAssertTrue(t[0].isApp)
        XCTAssertEqual(t[0].buildLabel, "Build and send to this phone")
        XCTAssertEqual(t[0].working?.step, "Archiving")
        XCTAssertEqual(t[1].missing, ["Node"])
        XCTAssertEqual(t[1].whyNot, "Needs: Node")
        XCTAssertEqual(t[1].buildLabel, "Start it and open it here")
        XCTAssertEqual(TestTarget.building(status), ["ios", "web"])
        XCTAssertTrue(TestTarget.saysStates(status))
        XCTAssertFalse(TestTarget.saysStates(parseJSONObject(#"{"deliveries": [{"id": "d"}]}"#)))
    }
}
