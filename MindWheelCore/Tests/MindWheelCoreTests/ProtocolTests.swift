import XCTest
@testable import MindWheelCore

final class ProtocolTests: XCTestCase {
    func testJSONKeepsKeyOrderAndRoundTrips() {
        let text = #"{"z":1,"a":[true,null,"x\n\"y\""],"m":{"b":2.5,"a":"é😀"}}"#
        let v = JSON.parse(text)
        XCTAssertEqual(v?.object?.keys, ["z", "a", "m"])
        XCTAssertEqual(v?.object?.obj("m")?.keys, ["b", "a"])
        XCTAssertEqual(v?.encoded, text)
        XCTAssertEqual(JSON.parse(#""é😀""#), .string("é😀"))
        XCTAssertNil(JSON.parse("{\"a\":1"))
        XCTAssertNil(JSON.parse("[1,]"))
    }

    func testAccessorsAreForgiving() {
        let o = parseJSONObject(#"{"n":"7","d":3,"b":"true","s":["a",2],"one":"x"}"#)!
        XCTAssertEqual(o.int("n"), 7)
        XCTAssertEqual(o.text("d"), "3")
        XCTAssertEqual(o.bool("b"), true)
        XCTAssertEqual(o.strings("s"), ["a", "2"])
        XCTAssertEqual(o.strings("one"), ["x"])
        XCTAssertNil(o.int("missing"))
    }

    func testJsonOfLeavesOutNil() {
        let o = jsonOf(("a", "x"), ("b", nil as String?), ("c", 2))
        XCTAssertEqual(o.encoded, #"{"a":"x","c":2}"#)
    }

    func testMessagesDecode() {
        XCTAssertEqual(RemoteMessage.decode(#"{"id":"3","result":{"ok":true}}"#), .response(id: "3", result: .object(jsonOf(("ok", true)))))
        XCTAssertEqual(RemoteMessage.decode(#"{"id":4,"error":{"code":"bad_code","message":"Wrong"}}"#), .failure(id: "4", code: "bad_code", message: "Wrong"))
        XCTAssertEqual(RemoteMessage.decode(#"{"event":"index.changed"}"#), .event(name: "index.changed", data: JSONObject()))
        XCTAssertNil(RemoteMessage.decode("not json"))
        let req = RemoteMessage.request(id: "1", method: "hello", params: jsonOf(("token", "t")))
        XCTAssertEqual(RemoteMessage.decode(req.encoded), req)
    }

    func testBinaryFrameRoundTrip() {
        let f = BinaryFrame.voice(conversation: "c1", seq: 4, pcm16k: Data([1, 2, 3]))
        let back = BinaryFrame.decode(f.encode())
        XCTAssertEqual(back, f)
        XCTAssertEqual(back?.kind, "voice")
        XCTAssertEqual(back?.seq, 4)
        XCTAssertNil(BinaryFrame.decode(Data([0, 0, 0, 9, 1])))
        XCTAssertNil(BinaryFrame.decode(Data([0, 0])))
    }

    func testInviteParses() {
        let fp = String(repeating: "ab", count: 32)
        let i = PairingInvite.parse("kb://pair?v=1&hosts=192.168.1.5,100.101.2.3,mac.tail1234.ts.net&port=7878&fp=\(fp.uppercased())&code=123%20456&name=Studio%20Mac")
        XCTAssertEqual(i?.hosts, ["192.168.1.5", "100.101.2.3", "mac.tail1234.ts.net"])
        XCTAssertEqual(i?.port, 7878)
        XCTAssertEqual(i?.fingerprint, fp)
        XCTAssertEqual(i?.code, "123456")
        XCTAssertEqual(i?.name, "Studio Mac")
        XCTAssertNil(PairingInvite.parse("kb://pair?hosts=a&port=99999&fp=\(fp)"))
        XCTAssertNil(PairingInvite.parse("kb://pair?hosts=a&port=1&fp=short"))
        XCTAssertNil(PairingInvite.parse("https://example.com"))
        XCTAssertEqual(PairingInvite.parse("kb://pair?hosts=a&port=1&fp=\(fp)")?.name, "MindWheel")
    }

    func testPinAcceptsOnlyTheRightCertificate() {
        let der = Data("certificate".utf8)
        let pin = CertificatePin.sha256Hex(der)
        XCTAssertTrue(CertificatePin.accepts(leafDER: der, pin: pin.uppercased()))
        XCTAssertFalse(CertificatePin.accepts(leafDER: Data("other".utf8), pin: pin))
        XCTAssertFalse(CertificatePin.accepts(leafDER: der, pin: "nope"))
    }

    func testIPv6HostsGetBrackets() {
        XCTAssertEqual(SocketURL.make(host: "fd7a::1", port: 7878)?.absoluteString, "wss://[fd7a::1]:7878/")
        XCTAssertEqual(SocketURL.make(host: "mac.local", port: 7878)?.absoluteString, "wss://mac.local:7878/")
    }

    func testErrorsReadAsSentences() {
        XCTAssertEqual(RemoteError(ErrorCode.unknownMethod, "").userMessage, "The Mac's MindWheel doesn't know this yet. Update MindWheel on the Mac.")
        XCTAssertEqual(RemoteError(ErrorCode.failed, "No such factory.").userMessage, "No such factory.")
        XCTAssertEqual(RemoteError(ErrorCode.offline, "").userMessage, offlineMessage)
        XCTAssertEqual(RemoteError(ErrorCode.unavailable, "").userMessage, "The computer MindWheel runs on can't do this.")
        XCTAssertEqual(RemoteError(ErrorCode.unavailable, "Windows can't deliver to TestFlight.").userMessage, "Windows can't deliver to TestFlight.")
    }
}

@MainActor
final class RpcChannelTests: XCTestCase {
    func testAnswersMatchRequestsAndEventsReachListeners() async throws {
        let rpc = RpcChannel()
        var sent: [String] = []
        rpc.sender = { sent.append($0); return true }
        var events: [String] = []
        rpc.onEvent { name, _ in events.append(name) }
        async let answer = rpc.call("state")
        for _ in 0..<200 where sent.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(sent.count, 1)
        guard let first = sent.first, case let .request(id, method, _)? = RemoteMessage.decode(first) else { return XCTFail() }
        XCTAssertEqual(method, "state")
        rpc.onText(#"{"event":"index.changed","data":{}}"#)
        rpc.onText(#"{"id":"\#(id)","result":{"name":"Studio"}}"#)
        let r = try await answer
        XCTAssertEqual(r.string("name"), "Studio")
        XCTAssertEqual(events, ["index.changed"])
        XCTAssertEqual(rpc.pendingCount, 0)
    }

    func testFailuresAndClosingFailWaitingCalls() async {
        let rpc = RpcChannel()
        var sent: [String] = []
        rpc.sender = { sent.append($0); return true }
        async let a = rpc.call("x")
        await Task.yield()
        guard case let .request(id, _, _)? = RemoteMessage.decode(sent[0]) else { return XCTFail() }
        rpc.onText(#"{"id":"\#(id)","error":{"code":"not_found","message":"Gone."}}"#)
        do { _ = try await a; XCTFail() } catch { XCTAssertEqual((error as? RemoteError)?.code, "not_found") }

        async let b = rpc.call("y")
        await Task.yield()
        rpc.failAll()
        do { _ = try await b; XCTFail() } catch { XCTAssertEqual((error as? RemoteError)?.code, ErrorCode.interrupted) }
        XCTAssertFalse(rpc.isOpen)
        do { _ = try await rpc.call("z"); XCTFail() } catch { XCTAssertEqual((error as? RemoteError)?.code, ErrorCode.offline) }
    }

    func testCallsTimeOut() async {
        let rpc = RpcChannel()
        rpc.sender = { _ in true }
        do { _ = try await rpc.call("slow", timeout: 0.05); XCTFail() } catch { XCTAssertEqual((error as? RemoteError)?.code, ErrorCode.timeout) }
    }
}
