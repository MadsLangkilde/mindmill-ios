import XCTest
@testable import MindWheelCore

final class PhaseDisplayTests: XCTestCase {
    func testReadsThePhasesBothEnginesSay() {
        XCTAssertEqual(PhaseDisplay.kind("Listening"), .listening)
        XCTAssertEqual(PhaseDisplay.kind("listening"), .listening)
        XCTAssertEqual(PhaseDisplay.kind("Thinking"), .thinking)
        XCTAssertEqual(PhaseDisplay.kind("Speaking"), .speaking)
        XCTAssertEqual(PhaseDisplay.kind("Paused"), .paused)
        XCTAssertEqual(PhaseDisplay.kind("Starting…"), .starting)
        XCTAssertEqual(PhaseDisplay.kind("Not talking"), .idle)
        XCTAssertEqual(PhaseDisplay.kind(""), .idle)
        XCTAssertEqual(PhaseDisplay.kind("reconnecting"), .other)
        XCTAssertEqual(PhaseDisplay.title(.other, phase: "reconnecting"), "Reconnecting")
        XCTAssertEqual(PhaseDisplay.title(.thinking, phase: "thinking"), "Thinking…")
    }

    func testOnlyWhatTheUserMustSeeAtOnceSkipsTheWait() {
        XCTAssertTrue(PhaseDisplay.showsAtOnce(shown: .thinking, next: .speaking))
        XCTAssertTrue(PhaseDisplay.showsAtOnce(shown: .listening, next: .speaking))
        XCTAssertTrue(PhaseDisplay.showsAtOnce(shown: .starting, next: .listening))
        XCTAssertTrue(PhaseDisplay.showsAtOnce(shown: .idle, next: .listening))
        XCTAssertFalse(PhaseDisplay.showsAtOnce(shown: .thinking, next: .listening), "the API's listening between thinking and speaking is a bounce")
        XCTAssertFalse(PhaseDisplay.showsAtOnce(shown: .speaking, next: .listening))
        XCTAssertFalse(PhaseDisplay.showsAtOnce(shown: .listening, next: .thinking))
        XCTAssertFalse(PhaseDisplay.showsAtOnce(shown: .speaking, next: .paused))
    }

    func testAStateThatLastsAMomentDoesNotShow() {
        var s = SteadyValue(PhaseDisplay.Kind.starting, atOnce: PhaseDisplay.showsAtOnce)
        XCTAssertTrue(s.update(.listening, now: 0), "listening shows at once when it has just started")
        XCTAssertFalse(s.update(.thinking, now: 100))
        XCTAssertEqual(s.due(now: 100), 250)
        XCTAssertFalse(s.update(.listening, now: 200), "back where it was: nothing changes")
        XCTAssertNil(s.due(now: 200))
        XCTAssertFalse(s.update(.thinking, now: 300))
        XCTAssertFalse(s.tick(now: 500))
        XCTAssertTrue(s.tick(now: 550))
        XCTAssertEqual(s.shown, .thinking)
        XCTAssertTrue(s.update(.speaking, now: 560))
    }
}

final class PlaybackGateTests: XCTestCase {
    private var now: Int64 = 0
    private var gate: PlaybackGate!
    private let quiet = (0..<640).map { Int16(($0 % 7) - 3) }
    private let voice = (0..<640).map { Int16($0 % 2 == 0 ? 6000 : -6000) }
    /// About -41 dBFS: what leaks past the echo canceller while the reply plays.
    private let echo = (0..<640).map { Int16($0 % 2 == 0 ? 300 : -300) }

    override func setUp() {
        now = 0
        gate = PlaybackGate(clock: { [unowned self] in self.now })
    }

    private func ms(_ n: Int) -> Int { n * PlaybackGate.bytesPerMs }

    private func feed(_ frame: [Int16]) -> [[Int16]] {
        defer { now += 40 }
        return gate.process(frame)
    }

    private func isSilence(_ out: [[Int16]], size: Int = 640) -> Bool { out.count == 1 && out[0].count == size && out[0].allSatisfy { $0 == 0 } }

    func testOutsidePlaybackEverythingGoesOut() {
        for _ in 0..<5 { XCTAssertEqual(feed(quiet), [quiet]) }
        XCTAssertEqual(feed(voice), [voice])
    }

    func testWhilePlayingTheMicGoesOutAsSilenceOfTheSameLength() {
        for _ in 0..<20 { _ = feed(quiet) }
        gate.played(bytes: ms(3000))
        for _ in 0..<10 { XCTAssertTrue(isSilence(feed(quiet))) }
        for _ in 0..<30 { XCTAssertTrue(isSilence(feed(echo))) }
        XCTAssertTrue(isSilence(gate.process(Array(quiet.prefix(320))), size: 320))
    }

    func testAShortNoiseDoesNotOpenIt() {
        for _ in 0..<20 { _ = feed(quiet) }
        gate.played(bytes: ms(5000))
        for _ in 0..<4 { XCTAssertTrue(isSilence(feed(voice))) }
        for _ in 0..<10 { XCTAssertTrue(isSilence(feed(quiet))) }
        for _ in 0..<4 { XCTAssertTrue(isSilence(feed(voice))) }
        for _ in 0..<10 { XCTAssertTrue(isSilence(feed(quiet))) }
    }

    func testSustainedSpeechOpensItWithTheLastStretchOfRealAudioFirst() {
        for _ in 0..<20 { _ = feed(quiet) }
        gate.played(bytes: ms(5000))
        for _ in 0..<5 { XCTAssertTrue(isSilence(feed(quiet))) }
        for _ in 0..<7 { XCTAssertTrue(isSilence(feed(voice))) }
        let flushed = feed(voice)
        XCTAssertEqual(flushed.count, 10)
        flushed.prefix(2).forEach { XCTAssertEqual($0, quiet) }
        flushed.dropFirst(2).forEach { XCTAssertEqual($0, voice) }
        XCTAssertEqual(feed(voice), [voice])
        XCTAssertEqual(feed(quiet), [quiet])
    }

    func testTheDipBetweenSyllablesDoesNotResetTheRun() {
        for _ in 0..<20 { _ = feed(quiet) }
        gate.played(bytes: ms(5000))
        let outs = [voice, voice, voice, quiet, voice, voice, quiet, voice, voice, voice].map { feed($0) }
        XCTAssertTrue(outs.contains { $0.count > 1 })
    }

    func testItClosesAgainWhenNoSpeechFollows() {
        for _ in 0..<20 { _ = feed(quiet) }
        gate.played(bytes: ms(10_000))
        for _ in 0..<8 { _ = feed(voice) }
        XCTAssertEqual(feed(quiet), [quiet])
        for _ in 0..<40 { _ = feed(quiet) }
        XCTAssertTrue(isSilence(feed(quiet)))
    }

    func testPlaybackLastsWhatWasQueuedPlusTheEchoTail() {
        now = 1_000
        gate.played(bytes: ms(500))
        now = 1_100
        gate.played(bytes: ms(500))
        now = 2_399
        XCTAssertTrue(isSilence(gate.process(quiet)))
        now = 2_400
        XCTAssertEqual(gate.process(quiet), [quiet])
    }

    func testClearingKeepsOnlyAShortTail() {
        gate.played(bytes: ms(5000))
        now = 1_000
        gate.cleared()
        now = 1_100
        XCTAssertTrue(isSilence(gate.process(quiet)))
        now = 1_150
        XCTAssertEqual(gate.process(quiet), [quiet])
    }

    func testClearingWhenNothingPlaysChangesNothing() {
        now = 5_000
        gate.cleared()
        XCTAssertEqual(gate.process(quiet), [quiet])
    }
}

final class VoiceProvidersTests: XCTestCase {
    private let answer = parseJSONObject(#"""
        {"providers": [
           {"id": "gemini", "name": "Google Gemini Live", "available": true, "hasKey": true, "keyPage": "https://aistudio.google.com/apikey",
            "models": ["gemini-live-2.5-flash", "gemini-2.5-pro"], "model": "gemini-live-2.5-flash", "voices": ["Puck", "Kore"], "voice": "Puck",
            "key": "sk-should-never-be-kept", "apiKey": "sk-nor-this"},
           {"id": "openai", "name": "OpenAI Realtime", "available": true, "hasKey": false, "keyPage": "javascript:alert(1)",
            "models": [], "model": "", "voices": [], "voice": ""},
           {"id": "later", "name": "Some Later Voice", "available": false, "hasKey": false},
           {"name": "no id"}
         ],
         "active": "gemini", "engine": "api"}
        """#)!

    func testParsesProvidersAndWhichOneIsUsed() {
        let ps = VoiceProviders.parse(answer)
        XCTAssertTrue(ps.supported)
        XCTAssertEqual(ps.providers.map(\.id), ["gemini", "openai", "later"])
        XCTAssertEqual(ps.available.map(\.id), ["gemini", "openai"])
        XCTAssertEqual(ps.later.map(\.id), ["later"])
        let gemini = ps.providers[0]
        XCTAssertEqual(ps.inUse?.id, "gemini")
        XCTAssertTrue(ps.isInUse(gemini))
        XCTAssertTrue(gemini.hasKey)
        XCTAssertEqual(gemini.keyPage, "https://aistudio.google.com/apikey")
        XCTAssertEqual(gemini.models, ["gemini-live-2.5-flash", "gemini-2.5-pro"])
        XCTAssertEqual(gemini.voice, "Puck")
        let openai = ps.providers[1]
        XCTAssertFalse(openai.hasKey)
        XCTAssertNil(openai.keyPage)
        XCTAssertNil(openai.model)
        XCTAssertNil(openai.voice)
        XCTAssertFalse(ps.isInUse(openai))
    }

    func testNoKeyTheMacSendsIsKept() {
        let ps = VoiceProviders.parse(answer)
        XCTAssertFalse(String(describing: ps).contains("sk-"))
        let names = Mirror(reflecting: ps.providers[0]).children.compactMap { $0.label?.lowercased() }
        XCTAssertTrue(names.allSatisfy { $0 != "key" && !$0.contains("apikey") && !$0.contains("secret") })
    }

    func testNothingIsInUseWhileTheMacUsesThePhonesOwnVoice() {
        let ps = VoiceProviders.parse(parseJSONObject(#"{"providers": [{"id": "gemini", "available": true, "hasKey": true}], "active": "gemini", "engine": "keyless"}"#)!)
        XCTAssertNil(ps.inUse)
        XCTAssertEqual(ps.providers[0].name, "gemini")
        XCTAssertNil(VoiceProviders.parse(parseJSONObject(#"{"providers": [], "active": null, "engine": "api"}"#)!).inUse)
    }

    final class Calls: @unchecked Sendable {
        var all: [(String, JSONObject)] = []
    }

    func testAnOlderMacHasNoProvidersToShowAndOtherFailuresStillFail() async throws {
        for code in ["unknown_method", "unavailable"] {
            let r = try await VoiceApi { _, _ in throw RemoteError(code, "nope") }.providers()
            XCTAssertFalse(r.supported)
            XCTAssertTrue(r.providers.isEmpty)
        }
        do {
            _ = try await VoiceApi { _, _ in throw RemoteError("failed", "broken") }.providers()
            XCTFail("should fail")
        } catch let e as RemoteError {
            XCTAssertEqual(e.code, "failed")
        }
    }

    func testTheKeyGoesToTheMacOnceTrimmedAndTheMacsAnswerIsShown() async throws {
        let calls = Calls()
        let api = VoiceApi { m, p in
            calls.all.append((m, p))
            return jsonOf(("saved", true), ("ok", false), ("message", "Google Gemini Live refused the key."))
        }
        let r = try await api.saveKey(provider: "gemini", key: "  AIza-secret-123\n")
        XCTAssertEqual(r, KeyCheck(ok: false, message: "Google Gemini Live refused the key."))
        XCTAssertEqual(calls.all.count, 1)
        XCTAssertEqual(calls.all[0].0, "voice.key.set")
        XCTAssertEqual(calls.all[0].1, jsonOf(("provider", "gemini"), ("key", "AIza-secret-123"), ("use", true)))
        let ok = try await VoiceApi { _, _ in jsonOf(("saved", true), ("ok", true)) }.saveKey(provider: "gemini", key: "k")
        XCTAssertEqual(ok, KeyCheck(ok: true, message: "The Mac keeps the key, and it works."))
    }

    func testUseRemoveAndTestNameOnlyWhatTheyChange() async throws {
        let calls = Calls()
        let api = VoiceApi { m, p in
            calls.all.append((m, p))
            switch m {
            case "voice.use": return jsonOf(("engine", "api"), ("provider", "gemini"), ("providerName", "Google Gemini Live"), ("model", "gemini-2.5-pro"))
            case "voice.key.remove": return jsonOf(("removed", true))
            case "voice.test": return jsonOf(("ok", true), ("message", "The key works."), ("providerName", "OpenAI Realtime"))
            default: return JSONObject()
            }
        }
        let model = try await api.use(provider: "gemini", model: "gemini-2.5-pro").model
        XCTAssertEqual(model, "gemini-2.5-pro")
        try await api.use(provider: "gemini", voice: "Kore")
        try await api.use(provider: nil)
        let removed = try await api.removeKey(provider: "openai")
        XCTAssertTrue(removed)
        let tested = try await api.test(provider: "openai")
        XCTAssertEqual(tested, KeyCheck(ok: true, message: "The key works."))
        XCTAssertEqual(calls.all.map(\.0), ["voice.use", "voice.use", "voice.use", "voice.key.remove", "voice.test"])
        XCTAssertEqual(calls.all.map(\.1), [
            jsonOf(("provider", "gemini"), ("model", "gemini-2.5-pro")),
            jsonOf(("provider", "gemini"), ("voice", "Kore")),
            JSONObject(),
            jsonOf(("provider", "openai")),
            jsonOf(("provider", "openai")),
        ])
    }
}
