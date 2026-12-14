import CryptoKit
import XCTest
@testable import MindWheelCore

final class NetworkTests: XCTestCase {
    let fp = String(repeating: "ab", count: 32)

    func testPermissionsAndRolesReadAsTheMacStoresThem() {
        XCTAssertEqual(FactoryPermission.normalized([.control]), [.see, .view, .control])
        XCTAssertEqual(FactoryPermission.normalized([]), [])
        XCTAssertEqual(FactoryRole.matching([.answer, .control]), .operator)
        XCTAssertTrue(FactoryRole.label([.control]).hasPrefix("Custom"))
        XCTAssertEqual(FactoryRole.label(FactoryRole.partner.permissions), "Partner")
        let f = SharedFactory.parse(jsonOf(("id", "f"), ("name", "API"), ("status", "paused"), ("running", true),
                                           ("can", ["see", "view", "answer", "control"]),
                                           ("questions", [jsonOf(("id", "q"), ("text", "Which?"), ("options", ["A", "B"]), ("workItem", 12))])))!
        XCTAssertEqual(f.role, "Operator")
        XCTAssertTrue(f.may(.control))
        XCTAssertFalse(f.may(.edit))
        XCTAssertEqual(f.questions.first?.workItem, 12)
        XCTAssertEqual(f.statusTitle, "Paused")
    }

    func testSharingRoundTripsAndNetworkInfoParses() {
        let s = FactorySharing(visibility: "network", rules: [AccessRule(id: "r", who: Audience("team", "alpha"), permissions: FactoryRole.viewer.permissions)],
                               editable: ["maxParallel"])
        XCTAssertEqual(FactorySharing.parse(s.json), s)
        XCTAssertNil(FactorySharing.parse(jsonOf(("visibility", "private"))).editable)
        let n = NetworkInfo.parse(jsonOf(
            ("owner", jsonOf(("name", "Robin"), ("words", "a b c d"))),
            ("settings", jsonOf(("joining", "teamOrAsk"), ("advertise", true),
                                ("defaults", [AccessRule(id: "d", who: .everyone, permissions: FactoryRole.viewer.permissions).json]))),
            ("joiningChoices", [jsonOf(("id", "off"), ("title", "Nobody"))]),
            ("people", [jsonOf(("id", "k"), ("name", "Ann"), ("status", "approved"), ("connected", ["Pixel"]))]),
            ("requests", [jsonOf(("id", "r1"), ("name", "Bo"), ("waiting", true))])))
        XCTAssertTrue(n.isOn)
        XCTAssertEqual(n.ownerWords, "a b c d")
        XCTAssertEqual(n.people.first?.connected, ["Pixel"])
        XCTAssertEqual(n.requests.first?.name, "Bo")
        XCTAssertEqual(n.defaults.first?.who, .everyone)
        XCTAssertEqual(n.joiningChoices.first?.title, "Nobody")
        let suggestion = PersonSuggestion.parse(jsonOf(("name", "Kim"), ("email", "kim@example.com"), ("who", jsonOf(("kind", "email"), ("value", "kim@example.com")))))
        XCTAssertEqual(suggestion?.who, Audience("email", "kim@example.com"))
    }

    func testTheJoinProofIsWhatTheMacChecks() throws {
        XCTAssertEqual(String(data: JoinProof.message(nonce: "n1", fingerprint: "AB"), encoding: .utf8), "mindwheel-join-v1\nn1\nab")
        let secrets = MemorySecretStore()
        let key = try XCTUnwrap(PersonKey.load(secrets, enclave: false))
        let again = try XCTUnwrap(PersonKey.load(secrets, enclave: false))
        XCTAssertEqual(key.publicKey, again.publicKey)
        let msg = JoinProof.message(nonce: "nonce", fingerprint: fp)
        let signer = key.signer(name: "Robin", email: "robin@example.com")
        let sig = try XCTUnwrap(Data(base64Encoded: try signer.sign(msg)))
        let pub = try P256.Signing.PublicKey(derRepresentation: XCTUnwrap(Data(base64Encoded: signer.publicKey)))
        XCTAssertTrue(pub.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: sig), for: msg))
        let id = JoinProof.keyId(publicKeyBase64: signer.publicKey)
        XCTAssertEqual(id.count, 64)
        XCTAssertEqual(key.words.split(separator: " ").count, 4)
        XCTAssertEqual(JoinProof.words("00010203"), "acorn anchor apple arrow")
    }

    func testSharedBoardSaysWhyACardNeedsYou() {
        let b = SharedBoard.parse(jsonOf(("summary", "Running: 1 waits for you."), ("lanes", [
            jsonOf(("id", "needsYou"), ("title", "Needs you"), ("caption", "Waits for you"), ("count", 1), ("cards", [
                jsonOf(("workItem", 7), ("title", "Login"), ("waits", jsonOf(("kind", "question"), ("text", "Which provider?")))),
                jsonOf(("workItem", 8), ("title", "Cart"), ("now", "Writing tests"), ("landing", jsonOf(("title", "PR #3 open")))),
            ])),
        ])))
        XCTAssertEqual(b.summary, "Running: 1 waits for you.")
        XCTAssertEqual(b.lanes.first?.cards.first?.line, "Asks: Which provider?")
        XCTAssertTrue(b.lanes.first?.cards.first?.needsYou ?? false)
        XCTAssertEqual(b.lanes.first?.cards.last?.line, "Writing tests")
        XCTAssertEqual(b.lanes.first?.cards.last?.landing, "PR #3 open")
    }
}

@MainActor
final class GuestsTests: XCTestCase {
    let fp = String(repeating: "ab", count: 32)
    let mine = String(repeating: "cd", count: 32)

    final class Browser: NearbyBrowser {
        var sink: (@MainActor ([MindWheelLink]) -> Void)?
        var calls: [Bool] = []
        func start(_ found: @escaping @MainActor ([MindWheelLink]) -> Void) { sink = found; calls.append(false) }
        func stop() { calls.append(true) }
    }

    private func guests(_ secrets: MemorySecretStore, _ browser: Browser?, opener: SocketOpener? = nil, signer: PersonSigner? = nil) -> Guests {
        Guests(store: GuestStore(secrets: secrets, plain: MemoryPlainStore()), browser: browser, signer: { signer }, deviceName: { "iPhone" },
               ownFingerprints: { [self.mine] }, ask: { _ in true }, opener: opener ?? HostOpener())
    }

    func testGuestsKeepInvitesLeaveOutOwnMacsAndForget() {
        let secrets = MemorySecretStore()
        let browser = Browser()
        let g = guests(secrets, browser)
        g.startBrowsing()
        g.startBrowsing()
        browser.sink?([MindWheelLink.nearby(service: "Ann's Mac", txt: ["fp": fp], host: "10.0.0.2", port: 7878)!,
                       MindWheelLink.nearby(service: "My Mac", txt: ["fp": mine], host: "10.0.0.3", port: 7878)!])
        XCTAssertEqual(g.nearby.map(\.name), ["Ann's Mac"])
        XCTAssertEqual(g.found.map(\.name), ["Ann's Mac", "My Mac"])
        let l = g.openInvite("mindwheel://join?hosts=10.0.0.9&port=7878&fp=\(fp)&invite=xyz&name=Ann%27s%20Mac")!
        g.connection(id: l.id)?.disconnect()
        XCTAssertEqual(GuestStore(secrets: secrets, plain: MemoryPlainStore()).loadLinks().map(\.id), [l.id])
        XCTAssertEqual(g.saved.first?.invite, "xyz")
        XCTAssertEqual(g.all().count, 1)
        g.stopBrowsing()
        XCTAssertTrue(g.found.isEmpty)
        XCTAssertEqual(browser.calls, [false, true])
        g.forget(l.id)
        XCTAssertTrue(GuestStore(secrets: secrets, plain: MemoryPlainStore()).loadLinks().isEmpty)
        XCTAssertNil(g.connection(id: l.id))
    }

    func testWhatTheMacFoundMergesWithWhatIsAnnounced() {
        let browser = Browser()
        let g = guests(MemorySecretStore(), browser)
        g.startBrowsing()
        let viaMac = MindWheelLink.fromNearby(jsonOf(("fingerprint", fp), ("name", "Studio"), ("owner", "Bo"), ("hosts", ["100.64.0.2", "studio.ts.net"]),
                                                   ("port", 7878), ("takesOthers", true)))!
        g.foundByMac([viaMac])
        browser.sink?([MindWheelLink.nearby(service: "Studio", txt: ["fp": fp, "joining": "ask"], host: "192.168.1.5", port: 7878)!])
        XCTAssertEqual(g.found.first?.hosts, ["192.168.1.5", "100.64.0.2", "studio.ts.net"])
        XCTAssertEqual(g.found.first?.joining, "ask")
        XCTAssertEqual(g.found.first?.owner, "Bo")
        g.stopBrowsing()
        XCTAssertEqual(g.found.first?.hosts, ["100.64.0.2", "studio.ts.net"])
    }

    func testAGuestJoinsWithItsKeyAndSeesWhatIsShared() async throws {
        let host = HostOpener()
        host.answers["join.challenge"] = jsonOf(("nonce", "n-1"), ("name", "Studio"), ("joining", true))
        host.answers["join"] = jsonOf(("status", "admitted"), ("owner", jsonOf(("name", "Ann"), ("words", "w x y z"))),
                                      ("you", jsonOf(("owner", false), ("via", "invite"))))
        host.answers["factories.shared"] = jsonOf(("factories", [jsonOf(("id", "f1"), ("name", "API"), ("status", "running"), ("can", ["see", "view"]))]))
        let key = PersonKey.load(MemorySecretStore(), enclave: false)!
        let g = guests(MemorySecretStore(), nil, opener: host, signer: key.signer(name: "Robin", email: "robin@example.com"))
        let c = g.openInvite("mindwheel://join?hosts=10.0.0.9&port=7878&fp=\(fp)&invite=xyz&name=Studio")!
        let conn = try XCTUnwrap(g.connection(id: c.id))
        for _ in 0..<200 where conn.factories.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(conn.state, .admitted)
        XCTAssertEqual(conn.welcome?.ownerName, "Ann")
        XCTAssertEqual(conn.factories.map(\.name), ["API"])
        let join = try XCTUnwrap(host.requests.first { $0.method == "join" }?.params)
        XCTAssertEqual(join.string("invite"), "xyz")
        XCTAssertEqual(join.string("platform"), "ios")
        XCTAssertEqual(join.obj("person").string("key"), key.publicKey)
        let sig = try P256.Signing.ECDSASignature(derRepresentation: XCTUnwrap(Data(base64Encoded: join.string("signature") ?? "")))
        let pub = try P256.Signing.PublicKey(derRepresentation: XCTUnwrap(Data(base64Encoded: key.publicKey)))
        XCTAssertTrue(pub.isValidSignature(sig, for: JoinProof.message(nonce: "n-1", fingerprint: fp)))
        XCTAssertNil(g.saved.first?.invite)
        XCTAssertEqual(g.saved.first?.owner, "Ann")
        conn.disconnect()
        XCTAssertEqual(conn.state, .idle)
    }

    func testPendingThenDecidedAndDenied() async throws {
        let host = HostOpener()
        host.answers["join.challenge"] = jsonOf(("nonce", "n"))
        host.answers["join"] = jsonOf(("status", "pending"), ("words", "maple river lantern copper"), ("message", "Waiting"))
        let key = PersonKey.load(MemorySecretStore(), enclave: false)!
        let g = guests(MemorySecretStore(), nil, opener: host, signer: key.signer(name: "Robin", email: ""))
        let c = g.connect(MindWheelLink(name: "Studio", hosts: ["10.0.0.9"], fingerprint: fp))
        for _ in 0..<200 where !c.state.isPending { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(c.state, .pending(words: "maple river lantern copper"))
        host.event("join.decided", jsonOf(("status", "denied"), ("message", "Ann said no.")))
        for _ in 0..<200 where !c.state.isDenied { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(c.state, .denied("Ann said no."))
        XCTAssertEqual(c.state.title, "Ann said no.")
    }

    func testAMindWheelThatTakesNobodySaysSo() async throws {
        let host = HostOpener()
        host.answers["join.challenge"] = jsonOf(("nonce", "n"), ("joining", false), ("owner", jsonOf(("name", "Ann"))))
        let key = PersonKey.load(MemorySecretStore(), enclave: false)!
        let g = guests(MemorySecretStore(), nil, opener: host, signer: key.signer(name: "Robin", email: ""))
        let c = g.connect(MindWheelLink(name: "Studio", hosts: ["10.0.0.9"], fingerprint: fp))
        for _ in 0..<200 where !c.state.isDenied { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(c.state, .denied("Ann doesn't take other people's MindWheels now."))
        XCTAssertFalse(host.requests.contains { $0.method == "join" })
    }
}

/// Someone else's MindWheel that answers from a table and can send events.
@MainActor
final class HostOpener: SocketOpener {
    var answers: [String: JSONObject] = [:]
    var requests: [(method: String, params: JSONObject)] = []
    private var events: SocketEvents?

    func open(host: String, port: Int, pin: String, timeout: TimeInterval, events: SocketEvents) async throws -> SocketLink {
        self.events = events
        return HostSocket(host: self)
    }

    func answer(_ text: String) {
        guard case let .request(id, method, params)? = RemoteMessage.decode(text) else { return }
        requests.append((method, params))
        let reply: RemoteMessage = answers[method].map { .response(id: id, result: .object($0)) } ?? .failure(id: id, code: "forbidden", message: "No.")
        let e = events
        Task { @MainActor in e?.text(reply.encoded) }
    }

    func event(_ name: String, _ data: JSONObject) { events?.text(RemoteMessage.event(name: name, data: data).encoded) }
}

@MainActor
final class HostSocket: SocketLink {
    let host: HostOpener
    var closed = false
    init(host: HostOpener) { self.host = host }
    func send(_ text: String) -> Bool {
        guard !closed else { return false }
        host.answer(text)
        return true
    }
    func send(_ data: Data) -> Bool { !closed }
    func close() { closed = true }
}
