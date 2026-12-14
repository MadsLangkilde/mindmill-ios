import XCTest
@testable import MindWheelCore

/// A launcher on the Mac's side: greets with `greeting` (none when nil), hears the phone's line, answers.
final class FakeLauncherMac: LineConnector, @unchecked Sendable {
    var greeting: String?
    var answer: (String?) -> String?
    var reachable: Set<String>
    private(set) var heard: [String] = []
    private(set) var tried: [String] = []
    private let lock = NSLock()

    init(greeting: String? = "MINDWHEEL 1 00112233445566778899aabbccddeeff", reachable: Set<String> = ["127.0.0.1"],
         answer: @escaping (String?) -> String?) {
        self.greeting = greeting
        self.reachable = reachable
        self.answer = answer
    }

    func connect(host: String, port: Int, timeout: TimeInterval) async -> LineLink? {
        lock.withLock { tried.append(host) }
        guard reachable.contains(host) else { return nil }
        return Link(mac: self)
    }

    func hear(_ line: String) { lock.lock(); heard.append(line); lock.unlock() }

    final class Link: LineLink, @unchecked Sendable {
        let mac: FakeLauncherMac
        var lines: [String?]
        init(mac: FakeLauncherMac) {
            self.mac = mac
            lines = [mac.greeting]
        }

        func readLine(timeout: TimeInterval) async -> String? { lines.isEmpty ? nil : lines.removeFirst() }

        func write(_ text: String) async -> Bool {
            let line = text.trimmingCharacters(in: .newlines)
            mac.hear(line)
            lines.append(mac.answer(line))
            return true
        }

        func close() {}
    }
}

final class LauncherTests: XCTestCase {
    let nonce = "00112233445566778899aabbccddeeff"
    let token = "test-token-123"
    let proof = "9b89935c64db57ff6439992d10224d8b92300607ba4067092741cc82d3a84e28"

    func testMatchesTheContractsTestVector() {
        XCTAssertEqual(LauncherProof.tokenHash(token), "19b6b086eebb807f54e6327309dec0ff347a6c3c30bf3bb396f167513eba3475")
        XCTAssertEqual(LauncherProof.proof(token: token, nonce: nonce), proof)
    }

    func testReadsTheGreetingAndTheAnswer() {
        XCTAssertEqual(LauncherGreeting.parse("MINDWHEEL 1 \(nonce)"), LauncherGreeting(version: 1, nonce: nonce))
        XCTAssertEqual(LauncherGreeting.parse("MINDWHEEL 2 \(nonce)\r")?.version, 2)
        XCTAssertNil(LauncherGreeting.parse("MINDWHEEL 0 \(nonce)"))
        XCTAssertNil(LauncherGreeting.parse("MINDWHEEL two \(nonce)"))
        XCTAssertNil(LauncherGreeting.parse("MINDWHEEL 1 0011"))
        XCTAssertNil(LauncherGreeting.parse("HTTP/1.1 400 Bad Request"))
        XCTAssertNil(LauncherGreeting.parse(nil))
        XCTAssertEqual(MacLauncher.parseAnswer("OK started"), .started)
        XCTAssertEqual(MacLauncher.parseAnswer("OK running\r"), .running)
        XCTAssertEqual(MacLauncher.parseAnswer("NO"), .refused)
        XCTAssertNil(MacLauncher.parseAnswer("maybe"))
        XCTAssertNil(MacLauncher.parseAnswer(nil))
    }

    func testStartsMindWheelWithTheProofAndNeverTheToken() async {
        let mac = FakeLauncherMac { [proof] line in line == "START \(proof)" ? "OK started" : "NO" }
        let r = await MacLauncher(connector: mac).start(hosts: ["10.0.0.1", "127.0.0.1"], port: 7879, token: token)
        XCTAssertEqual(r, .started)
        XCTAssertEqual(mac.tried, ["10.0.0.1", "127.0.0.1"])
        XCTAssertEqual(mac.heard, ["START \(proof)"])
        XCTAssertFalse(mac.heard.joined().contains(token))
    }

    func testSaysWhenItRanAlreadyRefusedOrNothingAnswered() async {
        let running = await MacLauncher(connector: FakeLauncherMac { _ in "OK running" }).start(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(running, .running)
        let refused = await MacLauncher(connector: FakeLauncherMac { _ in "NO" }).start(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(refused, .refused)
        let none = await MacLauncher(connector: FakeLauncherMac(reachable: []) { _ in "OK" }).start(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(none, .noAnswer)
        let notLauncher = await MacLauncher(connector: FakeLauncherMac(greeting: "SSH-2.0-OpenSSH_9.0") { _ in "OK" })
            .start(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(notLauncher, .noAnswer)
    }

    func testRestartNeedsAVersionTwoLauncher() async {
        let old = FakeLauncherMac { _ in "OK" }
        let r1 = await MacLauncher(connector: old).restart(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(r1, .oldLauncher)
        XCTAssertTrue(old.heard.isEmpty, "a version 1 launcher is asked nothing")
        let v2 = FakeLauncherMac(greeting: "MINDWHEEL 2 \(nonce)") { [proof] line in line == "RESTART \(proof)" ? "OK restarted" : "NO" }
        let r2 = await MacLauncher(connector: v2).restart(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(r2, .restarted)
        let started = await MacLauncher(connector: FakeLauncherMac(greeting: "MINDWHEEL 2 \(nonce)") { _ in "OK started" })
            .restart(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(started, .started)
        let no = await MacLauncher(connector: FakeLauncherMac(greeting: "MINDWHEEL 2 \(nonce)") { _ in "NO" })
            .restart(hosts: ["127.0.0.1"], port: 1, token: token)
        XCTAssertEqual(no, .refused)
    }

    func testAGreetingMeansTheMacIsAwake() async {
        let mac = FakeLauncherMac { _ in "OK started" }
        let awake = await MacLauncher(connector: mac).awake(hosts: ["127.0.0.1"], port: 1)
        XCTAssertTrue(awake)
        XCTAssertTrue(mac.heard.isEmpty)
        let ssh = await MacLauncher(connector: FakeLauncherMac(greeting: "SSH-2.0-OpenSSH_9.0") { _ in nil }).awake(hosts: ["127.0.0.1"], port: 1)
        XCTAssertFalse(ssh)
    }

    func testSaysWhyInWordsForTheLayout() {
        XCTAssertTrue(LaunchResult.noAnswer.message("Studio").contains("asleep"))
        XCTAssertTrue(LaunchResult.refused.message("Studio").hasPrefix("Studio said no"))
        XCTAssertTrue(RestartResult.oldLauncher.message("Studio").contains("update MindWheel there"))
        XCTAssertTrue(RestartResult.noAnswer.message("Studio").hasSuffix("Restart MindWheel on Studio."))
        XCTAssertTrue(RestartResult.restarted.ok && RestartResult.started.ok)
        XCTAssertFalse(RestartResult.oldLauncher.ok || RestartResult.refused.ok || RestartResult.noAnswer.ok)
    }

    func testStartAndRestartAreOfferedOnlyWhenTheyCanHelp() {
        let mac = StoredPairing(macName: "Studio", hosts: ["192.168.1.5"], port: 7878, fingerprint: String(repeating: "aa", count: 32), token: "tok",
                                launcherPort: 7879)
        var none = mac
        none.launcherPort = nil
        let t0 = Date(timeIntervalSince1970: 0)
        let refused = ConnectionState.unreachable(macName: "Studio", problem: ConnectionProblem(.refused), attempt: 4, retryAt: t0)
        XCTAssertTrue(canStartMindWheel(mac, refused))
        XCTAssertTrue(canStartMindWheel(mac, .reconnecting(macName: "Studio", problem: ConnectionProblem(.timeout), attempt: 1, retryAt: t0, wasConnected: true)))
        XCTAssertTrue(canStartMindWheel(mac, .macClosed(macName: "Studio", canStart: true, declined: true, notAnswering: false)))
        XCTAssertFalse(canStartMindWheel(none, refused))
        XCTAssertFalse(canStartMindWheel(mac, .unreachable(macName: "Studio", problem: ConnectionProblem(.noNetwork), attempt: 1, retryAt: t0)))
        XCTAssertFalse(canStartMindWheel(mac, .unreachable(macName: "Studio", problem: ConnectionProblem(.certificate), attempt: 1, retryAt: t0)))
        XCTAssertFalse(canStartMindWheel(mac, .connecting(macName: "Studio", host: nil, attempt: 0, wasConnected: false)))
        XCTAssertFalse(canStartMindWheel(nil, refused))

        XCTAssertTrue(canRestartMindWheel(mac, .macClosed(macName: "Studio", canStart: true, declined: false, notAnswering: true)))
        XCTAssertFalse(canRestartMindWheel(mac, .macClosed(macName: "Studio", canStart: true, declined: false, notAnswering: false)))
        XCTAssertTrue(canRestartMindWheel(mac, .unreachable(macName: "Studio", problem: ConnectionProblem(.notAnswering), attempt: 4, retryAt: t0)))
        XCTAssertFalse(canRestartMindWheel(none, .unreachable(macName: "Studio", problem: ConnectionProblem(.notAnswering), attempt: 4, retryAt: t0)))
    }

    func testMindWheelIsClosedWhenTheMacRefusesOrItsLauncherGreets() {
        XCTAssertTrue(mindwheelClosed(ConnectionProblem(.refused), launcherGreets: false))
        XCTAssertTrue(mindwheelClosed(ConnectionProblem(.timeout), launcherGreets: true))
        XCTAssertFalse(mindwheelClosed(ConnectionProblem(.timeout), launcherGreets: false))
        XCTAssertFalse(mindwheelClosed(ConnectionProblem(.noNetwork), launcherGreets: true))
        XCTAssertFalse(mindwheelClosed(ConnectionProblem(.certificate), launcherGreets: true))
        XCTAssertFalse(mindwheelClosed(ConnectionProblem(.notAnswering), launcherGreets: true))
    }

    func testRestartGoesThroughMindWheelThenTheLauncherThenTheUser() {
        XCTAssertEqual(RestartFlow.afterApp(.restarting, hasLauncher: false, mac: "Studio"), .reconnect)
        XCTAssertEqual(RestartFlow.afterApp(.unsaved("An entry is being edited."), hasLauncher: true, mac: "Studio"), .askForce("An entry is being edited."))
        XCTAssertEqual(RestartFlow.afterApp(.noAnswer, hasLauncher: true, mac: "Studio"), .useLauncher)
        XCTAssertEqual(RestartFlow.afterApp(.tooOld, hasLauncher: true, mac: "Studio"), .useLauncher)
        guard case .explain(let m) = RestartFlow.afterApp(.noAnswer, hasLauncher: false, mac: "Studio") else { return XCTFail() }
        XCTAssertTrue(m.contains("In the Background"))
        guard case .explain(let old) = RestartFlow.afterApp(.tooOld, hasLauncher: false, mac: "Studio") else { return XCTFail() }
        XCTAssertTrue(old.contains("needs updating"))
        XCTAssertEqual(RestartFlow.afterLauncher(.restarted, mac: "Studio"), .reconnect)
        XCTAssertEqual(RestartFlow.afterLauncher(.oldLauncher, mac: "Studio"), .explain(RestartResult.oldLauncher.message("Studio")))
        XCTAssertTrue(RestartFlow.gaveUp(mac: "Studio", neverLeft: true).contains("didn't restart"))
        XCTAssertTrue(RestartFlow.gaveUp(mac: "Studio", neverLeft: false).contains("within a minute"))
    }

    func testAppRestartAnswers() {
        XCTAssertEqual(AppRestartAnswer.parse(jsonOf(("restarting", true))), .restarting)
        XCTAssertEqual(AppRestartAnswer.parse(jsonOf(("restarting", false), ("reason", "An entry is being edited."))), .unsaved("An entry is being edited."))
        XCTAssertEqual(AppRestartAnswer.parse(jsonOf(("restarting", false))), .unsaved("MindWheel on the Mac has changes that aren't saved."))
        XCTAssertEqual(AppRestartAnswer.from(RemoteError(ErrorCode.offline, ""), wasOpen: true), .restarting)
        XCTAssertEqual(AppRestartAnswer.from(RemoteError(ErrorCode.timeout, ""), wasOpen: true), .noAnswer)
        XCTAssertEqual(AppRestartAnswer.from(RemoteError(ErrorCode.unknownMethod, ""), wasOpen: true), .tooOld)
        XCTAssertEqual(AppRestartAnswer.from(RemoteError(ErrorCode.failed, "No."), wasOpen: true), .failed("No."))
    }

    func testAHelloKeepsTheLauncherAndForgetsAScopeTheMacNoLongerHas() {
        let p = StoredPairing(macName: "Studio", hosts: ["a"], port: 7878, fingerprint: "ff", token: "t", scope: "gone", launcherPort: 7879)
        let info = HelloInfo(name: "Studio", scopes: [Scope(id: "home", title: "Home")], launcherPort: nil)
        let next = p.afterHello(host: "b", name: "Studio 2", info: info)
        XCTAssertEqual(next.lastHost, "b")
        XCTAssertEqual(next.macName, "Studio 2")
        XCTAssertNil(next.launcherPort, "forgotten when the launcher is off")
        XCTAssertNil(next.scope)
        let kept = p.afterHello(host: "a", name: nil, info: HelloInfo(name: "x", scopes: [Scope(id: "gone", title: "G")], launcherPort: 7880))
        XCTAssertEqual(kept.scope, "gone")
        XCTAssertEqual(kept.launcherPort, 7880)
        XCTAssertEqual(StoredPairing.from(kept.json)?.launcherPort, 7880)
    }

    func testInstances() {
        let list = InstanceList.parse(jsonOf(("current", "work"), ("instances", JSON.array([
            .object(jsonOf(("id", "work"), ("name", "Work"), ("path", "~/MindWheel/Work"), ("projects", 3))),
            .object(jsonOf(("id", "home"), ("name", ""), ("path", "~/Home"), ("exists", false))),
            .object(jsonOf(("name", "no id"))),
        ]))))
        XCTAssertEqual(list.instances.map(\.id), ["work", "home"])
        XCTAssertEqual(list.open?.name, "Work")
        XCTAssertEqual(list.find("home")?.name, "home")
        XCTAssertTrue(list.hasChoice)
        XCTAssertEqual(list.instances[0].detail, "~/MindWheel/Work · 3 projects")
        XCTAssertTrue(list.instances[1].detail.contains("gone"))
        XCTAssertEqual(InstanceList.createProblem(name: " ", path: "~/x"), "Give the instance a name.")
        XCTAssertEqual(InstanceList.createProblem(name: "Client", path: nil), "Choose a folder on the Mac for it.")
        XCTAssertNil(InstanceList.createProblem(name: "Client", path: "~/x"))
        XCTAssertEqual(InstanceList.createParams(name: " Client ", path: "~/x", open: false).encoded, #"{"name":"Client","path":"~/x"}"#)
        XCTAssertEqual(InstanceSwitchAnswer.parse(jsonOf(("id", "home"), ("switching", true))), InstanceSwitchAnswer(id: "home", switching: true))
    }

    func testNotAnsweringIsTheMostTellingAfterACertificate() {
        let p = ConnectionProblem.mostTelling([ConnectionProblem(.refused), ConnectionProblem(.notAnswering), ConnectionProblem(.timeout)])
        XCTAssertEqual(p?.kind, .notAnswering)
        XCTAssertEqual(ConnectionProblem.from(RemoteError(ErrorCode.timeout, "")).kind, .notAnswering)
        XCTAssertTrue(ConnectionProblem(.notAnswering).tips("Studio").first!.contains("restart it"))
    }
}

@MainActor
final class MacClosedTests: XCTestCase {
    let fp = String(repeating: "ab", count: 32)

    func waitFor(_ what: String = "", timeout: TimeInterval = 3, _ condition: @escaping () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition(), "timed out waiting \(what)")
    }

    func testAClosedMindWheelIsCalmAndStartsFromThePhone() async {
        let store = PairingStore(secrets: MemorySecretStore(), plain: MemoryPlainStore())
        store.savePairings(Pairings().paired(StoredPairing(macName: "Studio", hosts: ["192.168.1.5"], port: 7878, fingerprint: fp, token: "tok",
                                                           launcherPort: 7879)))
        let mac = FakeMac()
        mac.refusing = ["192.168.1.5"]
        let launcher = FakeLauncherMac(reachable: ["192.168.1.5"]) { _ in "OK started" }
        let c = RemoteConnection(store: store, opener: mac, launcher: MacLauncher(connector: launcher))
        c.start()
        await waitFor("closed") { c.state == .macClosed(macName: "Studio", canStart: true, declined: false, notAnswering: false) }
        c.declineStart()
        XCTAssertEqual(c.state, .macClosed(macName: "Studio", canStart: true, declined: true, notAnswering: false))
        mac.refusing = []
        mac.reachable = ["192.168.1.5"]
        c.startMac()
        await waitFor("connected") { c.state.isConnected }
        XCTAssertEqual(c.launch, .idle)
        c.stop()
    }

    func testSwitchingInstancesSaysSoUntilTheNextHello() async {
        let store = PairingStore(secrets: MemorySecretStore(), plain: MemoryPlainStore())
        store.savePairings(Pairings().paired(StoredPairing(macName: "Studio", hosts: ["192.168.1.5"], port: 7878, fingerprint: fp, token: "tok")))
        let mac = FakeMac()
        mac.reachable = ["192.168.1.5"]
        let c = RemoteConnection(store: store, opener: mac)
        c.start()
        await waitFor { c.state.isConnected }
        c.instanceSwitching(id: "home", name: "Home")
        XCTAssertEqual(c.switching?.name, "Home")
        mac.drop()
        c.retryNow()
        await waitFor("cleared by the next hello") { c.switching == nil && c.state.isConnected }
        c.stop()
    }
}
