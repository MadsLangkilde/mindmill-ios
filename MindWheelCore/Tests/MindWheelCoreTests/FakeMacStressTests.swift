import XCTest
@testable import MindWheelCore

/// Many answers and sends at once against the fake Mac (Scripts/fake-mac), over a real TLS WebSocket, with slow
/// answers: the connection stays up, every write goes once, reads take turns. Runs only with `MINDWHEEL_FAKE_MAC`
/// set to the fake Mac's invite (start it with LATENCY_MS=400 for slow answers).
@MainActor
final class FakeMacStressTests: XCTestCase {
    func testManyAnswersAndSendsKeepTheConnectionUp() async throws {
        guard let raw = ProcessInfo.processInfo.environment["MINDWHEEL_FAKE_MAC"], let invite = PairingInvite.parse(raw) else {
            throw XCTSkip("Set MINDWHEEL_FAKE_MAC to the fake Mac's invite to run this.")
        }
        let store = PairingStore(secrets: MemorySecretStore(), plain: MemoryPlainStore())
        let c = RemoteConnection(store: store)
        try await c.pair(invite, code: invite.code, deviceName: "Stress test")
        let up = await c.awaitConnected(timeout: 10)
        XCTAssertTrue(up)
        var states: [ConnectionState] = []
        let watcher = Task { @MainActor in
            while !Task.isCancelled {
                if states.last != c.state { states.append(c.state) }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
        let reads = CallLimiter(limit: 4)
        let started = Date()
        let before = try await c.rpc.call("session.get", jsonOf(("id", "s1"), ("since", 0))).int("count") ?? 0
        let sends = 60
        var sent = 0, read = 0, timedOut = 0
        await withTaskGroup(of: Void.self) { g in
            g.addTask { @MainActor in
                do { _ = try await c.rpc.call("stress.slow", jsonOf(("seconds", 40)), timeout: 2) } catch {
                    timedOut += 1
                    c.checkResponsive()
                }
            }
            for i in 0..<sends {
                g.addTask { @MainActor in
                    guard await c.awaitConnectedForWrite() else { return }
                    if (try? await c.rpc.call("session.send", jsonOf(("id", "s1"), ("text", "Answer \(i)")), timeout: 60))?.bool("sent") == true {
                        sent += 1
                    }
                }
                for method in ["sessions.list", "app.structure", "usage.get"] {
                    g.addTask { @MainActor in
                        if (try? await reads.run { try await c.rpc.call(method, timeout: 60) }) != nil { read += 1 }
                    }
                }
            }
        }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        watcher.cancel()
        let after = try await c.rpc.call("session.get", jsonOf(("id", "s1"), ("since", 0)))
        let texts = after.objects("items").compactMap { $0.string("text") }.filter { $0.hasPrefix("Answer ") }
        print("stress: \(sends) sends, \(read) reads in \(String(format: "%.1f", Date().timeIntervalSince(started))) s; read peak \(reads.peak); states \(states.count)")
        XCTAssertEqual(timedOut, 1, "the slow call timed out")
        XCTAssertEqual(sent, sends)
        XCTAssertEqual(read, sends * 3)
        XCTAssertLessThanOrEqual(reads.peak, 4)
        XCTAssertEqual(Set(texts).count, sends, "every answer arrived")
        XCTAssertEqual(texts.count, sends, "and none twice")
        XCTAssertGreaterThan((after.int("count") ?? 0), before)
        XCTAssertTrue(c.state.isConnected)
        XCTAssertEqual(states.filter { !$0.isConnected }.count, 0, "never dropped: \(states)")
        c.stop()
    }
}
