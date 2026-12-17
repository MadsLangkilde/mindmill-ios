import XCTest
@testable import MindWheelCore

@MainActor
final class FakeVoiceMac: VoiceRemote {
    var config = VoiceConfig()
    var picked: VoiceEngine?
    var forced: Bool?
    var session: String?
    var newSession: NewSessionSpec?
    var queued: Bool?
    var calls: [String] = []
    var frames: [BinaryFrame] = []
    private var turns = 0

    func config() async throws -> VoiceConfig { calls.append("config"); return config }
    func start(scope: String?, forceKeyless: Bool, session: String?, newSession: NewSessionSpec?) async throws -> (conversation: String, engine: VoiceEngine?) {
        calls.append("start")
        forced = forceKeyless
        self.session = session
        self.newSession = newSession
        return ("conv1", picked)
    }
    func say(_ conversation: String, _ text: String) async throws -> SayResult {
        calls.append("say:\(conversation):\(text)")
        turns += 1
        return SayResult(turn: "t\(turns)", queued: queued)
    }
    func interrupt(_ conversation: String) async throws { calls.append("interrupt:\(conversation)") }
    func end(_ conversation: String) async throws { calls.append("end:\(conversation)") }
    func sendFrame(_ frame: BinaryFrame) -> Bool { frames.append(frame); return true }
}

@MainActor
final class FakeDevice: KeylessDevice {
    weak var events: DeviceEvents?
    var log: [String] = []
    var spoken: [(id: String, text: String)] = []
    var rate: Double = 0

    func configure(rate: Double, locale: Locale, voiceHint: String?) { self.rate = rate; log.append("configure:\(locale.identifier)") }
    func startListening() { log.append("listen") }
    func startDictating() { log.append("dictate") }
    func stopListening() { log.append("stopListen") }
    func speak(_ text: String, id: String) { log.append("speak:\(text)"); spoken.append((id, text)) }
    func stopSpeaking() { log.append("stopSpeak") }
    func startBargeInWatch(strict: Bool) { log.append(strict ? "watch:strict" : "watch") }
    func stopBargeInWatch() { log.append("unwatch") }
    func begin() throws { log.append("begin") }
    func finish() { log.append("finish") }

    func say(_ text: String) {
        events?.partial(text)
        events?.heard(text)
    }

    func finishSpeaking() { for s in spoken { events?.utteranceDone(s.id) } }
}

@MainActor
final class FakeApiAudio: ApiAudio {
    var log: [String] = []
    var mic: ((Data) -> Void)?

    func startStreaming(_ onFrame: @escaping (Data) -> Void) throws { log.append("stream"); mic = onFrame }
    func stopStreaming() { log.append("stopStream"); mic = nil }
    func play(_ pcm24k: Data) { log.append("play:\(pcm24k.count)") }
    func clear() { log.append("clear") }
}

@MainActor
final class RecordingKeylessEffects: KeylessEffects {
    var log: [String] = []
    var spoken: [(id: String, text: String)] = []
    var said: [(text: String, request: Int)] = []
    var confirm: Int?
    var notes: [String] = []

    func startListening() { log.append("listen") }
    func stopListening() { log.append("stopListen") }
    func speak(_ text: String, id: String) { log.append("speak:\(text)"); spoken.append((id, text)) }
    func stopSpeech() { log.append("stopSpeak") }
    func startBargeInWatch(strict: Bool) { log.append(strict ? "watch:strict" : "watch") }
    func stopBargeInWatch() { log.append("unwatch") }
    func say(_ text: String, request: Int) { log.append("say:\(text)"); said.append((text, request)) }
    func interrupt() { log.append("interrupt") }
    func startConfirmTimer(ms: Int) { confirm = ms }
    func cancelConfirmTimer() { confirm = nil }
    func note(_ text: String) { notes.append(text) }
}

@MainActor
final class KeylessVoiceMachineTests: XCTestCase {
    var fx: RecordingKeylessEffects!
    var states: [KeylessState] = []
    var m: KeylessVoiceMachine!

    override func setUp() async throws {
        fx = RecordingKeylessEffects()
        states = []
        m = KeylessVoiceMachine(fx: fx) { [unowned self] in self.states.append($0) }
    }

    private func texts() -> [String] { fx.spoken.map(\.text) }
    private func finishSpeaking() { for s in fx.spoken { m.utteranceDone(s.id) } }

    func testListensSendsSpeaksAndListensAgain() {
        m.start()
        XCTAssertEqual(m.state, .listening)
        XCTAssertTrue(m.heard("what needs me today"))
        XCTAssertEqual(m.state, .sending)
        XCTAssertTrue(fx.log.contains("say:what needs me today"))
        XCTAssertEqual(fx.log.last, "listen", "it listens on while the answer comes")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        m.sentence("t1", index: 0, text: "You have two proposed facts.")
        XCTAssertEqual(m.state, .speaking)
        XCTAssertTrue(fx.log.contains("watch"))
        m.sentence("t1", index: 1, text: "And one follow-up.")
        m.done("t1", "You have two proposed facts. And one follow-up.")
        XCTAssertEqual(m.state, .speaking)
        finishSpeaking()
        XCTAssertEqual(m.state, .listening)
        XCTAssertEqual(states, [.listening, .sending, .speaking, .listening])
        XCTAssertEqual(fx.log[fx.log.lastIndex(of: "listen")! - 1], "unwatch")
    }

    func testStartsSpeakingOnTheFirstSentenceBeforeTheTurnIsDone() {
        m.start(); m.heard("hi")
        m.sentence("t1", index: 0, text: "Hello.")
        XCTAssertEqual(texts(), ["Hello."])
        m.utteranceDone(fx.spoken[0].id)
        XCTAssertEqual(m.state, .sending, "thinking, and listening, until the rest comes")
    }

    func testSpeaksSentencesInOrderEvenWhenTheyArriveOutOfOrder() {
        m.start(); m.heard("tell me")
        m.sentence("t1", index: 0, text: "One.")
        m.sentence("t1", index: 2, text: "Three.")
        m.sentence("t1", index: 1, text: "Two.")
        m.sentence("t1", index: 3, text: "Four.")
        XCTAssertEqual(texts(), ["One.", "Two.", "Three.", "Four."])
    }

    func testATurnWithNoSentencesSpeaksTheWholeReply() {
        m.start(); m.heard("x")
        m.done("t1", "Done.")
        XCTAssertEqual(texts(), ["Done."])
        m.utteranceDone(fx.spoken[0].id)
        XCTAssertEqual(m.state, .sending, "the voice.say answer is still to come")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        XCTAssertEqual(m.state, .listening)
    }

    func testWhatIsSaidWhileAnAnswerIsOnItsWayWaitsItsTurnAndNothingIsCutOff() {
        m.start()
        m.heard("first")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        XCTAssertTrue(m.heard("second"), "it listens while the answer comes")
        XCTAssertEqual(fx.said.map(\.text), ["first", "second"])
        XCTAssertEqual(fx.said.map(\.request), [0, 1])
        m.turnStarted(request: 1, turn: "t2", queued: true)
        let next = LivePhrases.next(.en)
        XCTAssertEqual(fx.notes, [next])
        m.sentence("t2", index: 0, text: "Two-A.")
        m.sentence("t1", index: 0, text: "One-A.")
        m.sentence("t2", index: 1, text: "Two-B.")
        XCTAssertEqual(texts(), [next, "One-A."], "the second waits for the first")
        m.done("t2", "Two-A. Two-B.")
        m.done("t1", "One-A.")
        XCTAssertEqual(texts(), [next, "One-A.", "Two-A.", "Two-B."])
        XCTAssertFalse(fx.log.contains("stopSpeak"), "nothing was cut off")
        XCTAssertFalse(fx.log.contains("interrupt"))
        finishSpeaking()
        XCTAssertEqual(m.state, .listening)
    }

    func testAnOlderMacThatStopsTheAnswerForANewRequestIsFollowed() {
        m.start()
        m.heard("first")
        m.turnStarted(request: 0, turn: "t1", queued: nil)
        m.heard("second")
        m.turnStarted(request: 1, turn: "t2", queued: nil)
        m.sentence("t1", index: 0, text: "Stale.")
        m.sentence("t2", index: 0, text: "New.")
        XCTAssertEqual(texts(), ["New."])
        XCTAssertTrue(fx.notes.isEmpty)
    }

    func testNothingIsSaidOverTheUserWhileTheyTalk() {
        m.start()
        m.heard("hi")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        m.partial("and")
        m.sentence("t1", index: 0, text: "Hello.")
        XCTAssertTrue(fx.spoken.isEmpty)
        m.heard("and another thing")
        XCTAssertEqual(texts(), ["Hello."])
        XCTAssertEqual(fx.said.map(\.text), ["hi", "and another thing"])

        m.done("t1", "Hello.")
        finishSpeaking()
        m.turnStarted(request: 1, turn: "t2", queued: true)
        m.partial("um")
        m.sentence("t2", index: 0, text: "Second.")
        XCTAssertEqual(fx.spoken.count, 1)
        m.heardNothing()
        XCTAssertEqual(texts().last, "Second.", "words that came to nothing let it speak")
    }

    func testWordsOverTheReplyAreABargeIn() {
        m.start(); m.heard("read the backlog")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        m.sentence("t1", index: 0, text: "First item.")
        m.sentence("t1", index: 1, text: "Second item.")
        XCTAssertEqual(m.queuedUtterances, 2)
        fx.log.removeAll()
        m.soundWhileSpeaking()
        XCTAssertEqual(fx.log, ["unwatch", "listen"], "a sound alone doesn't stop the speech")
        XCTAssertEqual(m.state, .checking)
        XCTAssertEqual(fx.confirm, KeylessVoiceMachine.confirmMs)
        XCTAssertFalse(fx.log.contains("interrupt"), "nothing goes to the Mac until it is sure")
        m.partial("wait")
        XCTAssertNil(fx.confirm)
        XCTAssertEqual(fx.log, ["unwatch", "listen", "stopSpeak", "interrupt"])
        XCTAssertEqual(m.state, .listening)
        XCTAssertEqual(m.queuedUtterances, 0)
        m.sentence("t1", index: 2, text: "Third item.")
        m.done("t1", "whole")
        XCTAssertEqual(fx.spoken.count, 2)
        XCTAssertTrue(m.heard("wait, only the bugs"))
        m.turnStarted(request: 1, turn: "t2", queued: false)
        m.sentence("t2", index: 0, text: "Two bugs.")
        XCTAssertEqual(texts().last, "Two bugs.", "later answers are spoken")
    }

    func testASoundThatIsNotTheUserNeverStopsTheSpeech() {
        m.start(); m.heard("read it")
        m.turnStarted(request: 0, turn: "t1", queued: false)
        m.sentence("t1", index: 0, text: "First.")
        m.sentence("t1", index: 1, text: "Second.")
        m.utteranceDone(fx.spoken[0].id)
        m.soundWhileSpeaking()
        m.sentence("t1", index: 2, text: "Third.")
        XCTAssertEqual(fx.spoken.count, 2, "nothing new starts while it checks")
        fx.log.removeAll()
        m.confirmOver()
        XCTAssertEqual(texts(), ["First.", "Second.", "Third."], "nothing was cut, so nothing is said twice")
        XCTAssertEqual(m.state, .speaking)
        XCTAssertTrue(fx.log.contains("stopListen"))
        XCTAssertFalse(fx.log.contains("stopSpeak"))
        XCTAssertTrue(fx.log.contains("watch:strict"), "watching harder after a false alarm")
        XCTAssertFalse(fx.log.contains("interrupt"))

        fx.log.removeAll()
        m.soundWhileSpeaking()
        m.heard("")
        XCTAssertEqual(texts(), ["First.", "Second.", "Third."])
        XCTAssertFalse(fx.log.contains { $0.hasPrefix("watch") }, "after two false alarms it stops watching for this stretch")
        m.done("t1", "First. Second. Third.")
        finishSpeaking()
        XCTAssertEqual(m.state, .listening)
    }

    func testTheStopButtonStopsTheAnswerAndWhatWasAskedMeanwhile() {
        m.start(); m.heard("first question")
        m.stopSpeaking()
        XCTAssertTrue(fx.log.contains("interrupt"))
        XCTAssertEqual(m.state, .listening)
        m.heard("second question")
        m.sentence("old", index: 0, text: "Stale answer.")
        m.turnStarted(request: 1, turn: "new", queued: false)
        m.sentence("new", index: 0, text: "Fresh answer.")
        m.turnStarted(request: 0, turn: "old", queued: false)
        m.sentence("old", index: 1, text: "More stale.")
        XCTAssertEqual(texts(), ["Fresh answer."])
    }

    func testErrorsAreSpokenThenItListensAgain() {
        m.start(); m.heard("x")
        m.announce("The Mac couldn't do that.")
        XCTAssertEqual(m.state, .speaking)
        m.utteranceDone(fx.spoken[0].id)
        XCTAssertEqual(m.state, .listening)
    }

    func testAFailedRequestIsSaidAndItListensAgain() {
        m.start(); m.heard("x")
        m.sayFailed(request: 0, message: "The Mac isn't reachable.")
        XCTAssertEqual(texts(), ["The Mac isn't reachable."])
        finishSpeaking()
        XCTAssertEqual(m.state, .listening)
    }

    func testBlankRecognitionJustListensAgain() {
        m.start(); fx.log.removeAll()
        XCTAssertFalse(m.heard("  "))
        XCTAssertEqual(fx.log, ["listen"])
        XCTAssertEqual(m.state, .listening)
    }

    func testLosingTheAudioPausesAndResumesFromTheCutSentence() {
        m.start(); m.heard("x"); m.sentence("t", index: 0, text: "a")
        m.pause()
        XCTAssertEqual(m.state, .paused)
        m.sentence("t", index: 1, text: "b")
        XCTAssertEqual(fx.spoken.count, 1)
        m.resume()
        XCTAssertEqual(texts(), ["a", "a", "b"])
        XCTAssertEqual(m.state, .speaking)
        m.done("t", "a b")
        m.turnStarted(request: 0, turn: "t", queued: false)
        finishSpeaking()
        XCTAssertEqual(m.state, .listening)
    }
}

final class VadTests: XCTestCase {
    private let quiet = (0..<320).map { Int16(($0 % 7) - 3) }
    private let loud = (0..<320).map { Int16($0 % 2 == 0 ? 6000 : -6000) }
    private let soft = (0..<320).map { Int16($0 % 2 == 0 ? 400 : -400) }

    private func feed(_ vad: inout EnergyVad, _ frame: [Int16]) -> Bool { vad.feed(db: EnergyVad.levelDb(frame)) }

    func testQuietRoomIsNotSpeechButSustainedVoiceIs() {
        var vad = EnergyVad()
        for _ in 0..<50 { XCTAssertFalse(feed(&vad, quiet)) }
        var spoke = false
        for _ in 0..<12 { spoke = feed(&vad, loud) || spoke }
        XCTAssertTrue(spoke)
    }

    func testAShortClickIsIgnored() {
        var vad = EnergyVad()
        let silent = [Int16](repeating: 0, count: 320)
        let click = [Int16](repeating: 8000, count: 320)
        for _ in 0..<30 { _ = feed(&vad, silent) }
        XCTAssertFalse(feed(&vad, click))
        XCTAssertFalse(feed(&vad, click))
        for _ in 0..<5 { XCTAssertFalse(feed(&vad, silent)) }
    }

    func testOverThePhonesVoiceItTakesLongerAndLouderSpeech() {
        func trips(_ start: EnergyVad, _ voice: [Int16], _ frames: Int, dipEvery: Int = 0) -> Bool {
            var vad = start
            for _ in 0..<25 { _ = feed(&vad, quiet) }
            var spoke = false
            for i in 0..<frames {
                spoke = feed(&vad, dipEvery > 0 && i % dipEvery == dipEvery - 1 ? quiet : voice) || spoke
            }
            return spoke
        }
        XCTAssertTrue(trips(EnergyVad(), loud, 13), "a short word trips the plain detector")
        XCTAssertFalse(trips(.overSpeech(), loud, 13), "but not over the phone's voice")
        XCTAssertTrue(trips(.overSpeech(), loud, 25, dipEvery: 4), "talking, dips between syllables and all, does")
        XCTAssertFalse(trips(.overSpeech(strict: true), loud, 25, dipEvery: 4), "after a false alarm it takes longer")
        XCTAssertTrue(trips(.overSpeech(strict: true), loud, 40, dipEvery: 4))
        XCTAssertTrue(trips(.overSpeech(), soft, 25))
        XCTAssertFalse(trips(.overSpeech(strict: true), soft, 40), "and louder")
    }
}

@MainActor
final class VoiceConversationTests: XCTestCase {
    var mac: FakeVoiceMac!
    var device: FakeDevice!
    var audio: FakeApiAudio!
    var voice: VoiceConversation!

    override func setUp() async throws {
        mac = FakeVoiceMac()
        device = FakeDevice()
        audio = FakeApiAudio()
        voice = VoiceConversation(remote: mac, device: device, apiAudio: audio)
    }

    private func make(_ config: VoiceConfig, picked: VoiceEngine?) {
        mac.config = config
        mac.picked = picked
    }

    private func api(_ name: String? = nil, rate: Double = 1) -> VoiceConfig {
        var c = VoiceConfig()
        c.engine = .api
        c.providerName = name
        c.rate = rate
        return c
    }

    func settle() async { for _ in 0..<8 { await Task.yield() } }

    private func said() -> [String] {
        voice.timeline.map {
            switch $0 {
            case .said(let b): return "\(b.role):\(b.text)"
            case .done(let c): return "card:\(c.name)"
            }
        }
    }

    func testVoiceChangedReachesTheNextConversationButNotTheOneGoingOn() async {
        make(api("OpenAI Realtime"), picked: .api)
        await voice.begin(scope: nil, keylessOnly: false)
        XCTAssertEqual(voice.engineLabel, "OpenAI Realtime via the Mac")
        voice.configChanged(api("Google Gemini Live"))
        XCTAssertEqual(voice.config.providerName, "OpenAI Realtime")
        voice.end()
        voice.configChanged(api("Google Gemini Live"))
        XCTAssertEqual(voice.config.providerName, "Google Gemini Live")
        mac.config = api("Google Gemini Live")
        await voice.begin(scope: nil, keylessOnly: false)
        XCTAssertEqual(voice.engineLabel, "Google Gemini Live via the Mac")
    }

    func testApiEngineStreamsMicAudioAndPlaysTheMacsAudio() async {
        make(api("OpenAI"), picked: .api)
        await voice.begin(scope: nil, keylessOnly: false)
        XCTAssertEqual(voice.engine, .api)
        XCTAssertEqual(mac.forced, false)
        XCTAssertTrue(audio.log.contains("stream"))
        XCTAssertFalse(device.log.contains("listen"))
        audio.mic?(Data(count: 1280))
        audio.mic?(Data(count: 1280))
        XCTAssertEqual(mac.frames.map(\.seq), [0, 1])
        XCTAssertEqual(mac.frames.first?.format, "pcm16k")
        XCTAssertEqual(mac.frames.first?.header.string("conversation"), "conv1")
        voice.onFrame(BinaryFrame(header: jsonOf(("kind", "voice"), ("conversation", "conv1"), ("format", "pcm24k"), ("seq", 0)), payload: Data(count: 960)))
        XCTAssertTrue(audio.log.contains("play:960"))
        voice.onEvent("voice.clear", jsonOf(("conversation", "conv1")))
        XCTAssertTrue(audio.log.contains("clear"))
        XCTAssertEqual(voice.engineLabel, "OpenAI via the Mac")
    }

    func testTheMacsPickWinsWhenItSaysKeyless() async {
        make(api(), picked: .keyless)
        await voice.begin(scope: nil, keylessOnly: false)
        XCTAssertEqual(voice.engine, .keyless)
        XCTAssertTrue(device.log.contains("listen"))
        XCTAssertFalse(audio.log.contains("stream"))
        XCTAssertEqual(voice.engineLabel, VoiceConfig.onPhone)
    }

    func testKeylessOnlyForcesKeylessOnTheMacToo() async {
        make(api(), picked: .api)
        await voice.begin(scope: nil, keylessOnly: true)
        XCTAssertEqual(mac.forced, true)
        XCTAssertEqual(voice.engine, .keyless)
    }

    func testFallbackSwitchesToKeylessAndKeepsTheConversation() async {
        make(api(rate: 1.3), picked: .api)
        await voice.begin(scope: "proj", keylessOnly: false)
        voice.onEvent("voice.fallback", jsonOf(("conversation", "conv1"), ("reason", "quota"),
                                               ("speech", "The voice service failed, so I'll carry on with the phone's voice.")))
        XCTAssertEqual(voice.engine, .keyless)
        XCTAssertEqual(voice.conversation, "conv1")
        XCTAssertTrue(audio.log.contains("stopStream"))
        XCTAssertEqual(device.spoken.map(\.text), ["The voice service failed, so I'll carry on with the phone's voice."])
        device.events?.utteranceDone(device.spoken[0].id)
        XCTAssertEqual(voice.machine.state, .listening)
        device.events?.heard("carry on")
        await settle()
        XCTAssertTrue(mac.calls.contains("say:conv1:carry on"))
        XCTAssertEqual(device.rate, 1.3)
    }

    func testFallbackShowsTheMacsMessageElseASentenceForTheReason() async {
        make(api(), picked: .api)
        await voice.begin(scope: nil, keylessOnly: false)
        voice.onEvent("voice.fallback", jsonOf(("conversation", "conv1"), ("reason", "keyLocked"), ("speech", "x"),
                                               ("message", "The Mac couldn't read the Gemini key. Enter your login password on the Mac.")))
        XCTAssertEqual(voice.notice, "The Mac couldn't read the Gemini key. Enter your login password on the Mac.")

        let other = VoiceConversation(remote: mac, device: FakeDevice(), apiAudio: FakeApiAudio())
        await other.begin(scope: nil, keylessOnly: false)
        other.onEvent("voice.fallback", jsonOf(("conversation", "conv1"), ("reason", "quota"), ("speech", "x")))
        XCTAssertEqual(other.notice, VoiceConversation.fallbackNotice(reason: "quota", message: nil))
        XCTAssertFalse(other.notice!.contains("Switched to on-phone voice"))
    }

    func testTheFallbackSaysWhyInWordsNotACode() {
        XCTAssertEqual(VoiceConversation.fallbackNotice(reason: "badKey", message: " Check the key on the Mac. "), "Check the key on the Mac.")
        let reasons = ["badKey", "quota", "network", "keyLocked", "other"]
        let texts = Dictionary(uniqueKeysWithValues: reasons.map { ($0, VoiceConversation.fallbackNotice(reason: $0, message: nil)) })
        for (reason, text) in texts {
            let tail = text.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces)
            XCTAssertFalse(text.contains(":") && tail == reason, "\(reason) shows a code")
            XCTAssertTrue(text.hasSuffix("."))
        }
        XCTAssertFalse(texts.values.contains { $0.contains("badKey") || $0.contains("keyLocked") })
        XCTAssertEqual(Set(texts.values).count, 5)
        XCTAssertTrue(texts["keyLocked"]!.contains("login password"))
        XCTAssertEqual(VoiceConversation.fallbackNotice(reason: "somethingNew", message: ""), texts["other"])
        XCTAssertEqual(VoiceConversation.fallbackNotice(reason: nil, message: nil), texts["other"])
    }

    func testKeylessTurnEndToEndWithBargeIn() async {
        var c = VoiceConfig()
        c.language = "da-DK"
        make(c, picked: .keyless)
        await voice.begin(scope: nil, keylessOnly: false)
        XCTAssertTrue(device.log.contains("configure:da-DK"))
        device.events?.heard("hvad mangler")
        await settle()
        voice.onEvent("voice.sentence", jsonOf(("conversation", "conv1"), ("turn", "t1"), ("index", 0), ("text", "To ting.")))
        voice.onEvent("voice.sentence", jsonOf(("conversation", "other"), ("turn", "t1"), ("index", 1), ("text", "Not mine.")))
        XCTAssertEqual(device.spoken.map(\.text), ["To ting."])
        device.events?.userStartedTalking()
        XCTAssertFalse(device.log.contains("stopSpeak"), "a sound alone never stops the speech")
        XCTAssertEqual(voice.machine.state, .checking)
        XCTAssertEqual(voice.phase, "Listening")
        voice.machine.confirmOver()
        await settle()
        XCTAssertFalse(mac.calls.contains("interrupt:conv1"), "no words: it wasn't the user")
        XCTAssertEqual(device.spoken.map(\.text), ["To ting."])
        device.events?.userStartedTalking()
        device.events?.partial("vent")
        await settle()
        XCTAssertTrue(mac.calls.contains("interrupt:conv1"))
        XCTAssertEqual(voice.machine.state, .listening)
        voice.end()
        await settle()
        XCTAssertTrue(mac.calls.contains("end:conv1"))
        XCTAssertTrue(device.log.contains("finish"))
        XCTAssertFalse(voice.active)
    }

    func testKeylessConversationShowsEverythingSaidInOrder() async {
        var english = VoiceConfig()
        english.language = "en-US"
        make(english, picked: .keyless)
        await voice.begin(scope: nil, keylessOnly: false)
        device.events?.partial("what")
        XCTAssertEqual(voice.partialText, "what")
        device.events?.heard("what needs me")
        XCTAssertEqual(voice.partialText, "")
        await settle()
        voice.onEvent("voice.sentence", jsonOf(("conversation", "conv1"), ("turn", "t1"), ("index", 0), ("text", "Two things.")))
        voice.onEvent("voice.action", jsonOf(("conversation", "conv1"), ("name", "backlog.list"), ("status", "done"), ("speech", "Listed.")))
        device.events?.utteranceDone(device.spoken[0].id)
        mac.queued = true
        device.events?.heard("and the tests")
        await settle()
        voice.onEvent("voice.done", jsonOf(("conversation", "conv1"), ("turn", "t1"), ("text", "Two things.")))
        XCTAssertEqual(said(), ["user:what needs me", "assistant:t1:Two things.", "card:backlog.list", "user:and the tests",
                                "status:\(LivePhrases.next(.en))"])
        XCTAssertEqual(mac.calls.filter { $0.hasPrefix("say:") }, ["say:conv1:what needs me", "say:conv1:and the tests"])
    }

    func testVoiceApiTranscriptKeepsTheUsersWordsBeforeTheReplyToThem() async {
        make(api(), picked: .api)
        await voice.begin(scope: nil, keylessOnly: false)
        func transcript(_ role: String, _ text: String, _ final: Bool) {
            voice.onEvent("voice.transcript", jsonOf(("conversation", "conv1"), ("role", role), ("text", text), ("final", final)))
        }
        transcript("user", "find the bug", false)
        transcript("assistant", "Looking", false)
        XCTAssertEqual(voice.speaking, "Looking")
        transcript("user", "find the bug", true)
        voice.onEvent("voice.action", jsonOf(("conversation", "conv1"), ("name", "session.new"), ("status", "done"), ("speech", "Started.")))
        transcript("assistant", "Looking now. Found it.", true)
        XCTAssertNil(voice.speaking)
        transcript("assistant", "Anything else", false)
        voice.onEvent("voice.clear", jsonOf(("conversation", "conv1")))
        XCTAssertNil(voice.speaking, "cut off, it stays as far as it got")
        XCTAssertEqual(said(), ["user:find the bug", "assistant:Looking now. Found it.", "card:session.new", "assistant:Anything else"])
    }

    func testSessionVoiceShowsWhatItHearsAndHandsOverToOnPhoneVoiceWhenTheApiFails() async {
        make(api("Google Gemini Live"), picked: .api)
        var handedOver: String?
        var why: String?
        voice.onSessionFallback = { id, reason in handedOver = id; why = reason }
        await voice.begin(scope: "proj", keylessOnly: false, session: "s1")
        XCTAssertEqual(mac.session, "s1")
        XCTAssertEqual(voice.session, "s1")
        XCTAssertTrue(audio.log.contains("stream"))
        voice.onEvent("voice.transcript", jsonOf(("conversation", "conv1"), ("role", "user"), ("text", "find the"), ("final", false)))
        voice.onEvent("voice.transcript", jsonOf(("conversation", "conv1"), ("role", "user"), ("text", "find the login bug"), ("final", false)))
        XCTAssertEqual(voice.partialText, "find the login bug")
        XCTAssertTrue(voice.bubbles.isEmpty)
        voice.onEvent("voice.transcript", jsonOf(("conversation", "conv1"), ("role", "user"), ("text", "find the login bug"), ("final", true)))
        XCTAssertEqual(voice.partialText, "")
        voice.onEvent("voice.fallback", jsonOf(("conversation", "conv1"), ("reason", "other"), ("speech", "x"),
                                               ("message", "Google Gemini Live stopped working. It said: “Invalid argument”")))
        await settle()
        XCTAssertEqual(handedOver, "s1")
        XCTAssertEqual(why, "Google Gemini Live stopped working. It said: “Invalid argument”")
        XCTAssertFalse(voice.active)
        XCTAssertTrue(mac.calls.contains("end:conv1"))
        XCTAssertTrue(device.spoken.isEmpty)
    }

    func testLiveVoiceInANewChatFollowsTheSessionItStartsOrHandsOverBeforeThat() async {
        make(api("Google Gemini Live"), picked: .api)
        let spec = NewSessionSpec(space: "plan", assistant: true)
        var startedId: String?
        voice.onSessionStarted = { startedId = $0 }
        await voice.begin(scope: "proj", keylessOnly: false, newSession: spec)
        XCTAssertEqual(mac.newSession, spec)
        XCTAssertEqual(voice.newSession, spec)
        XCTAssertNil(voice.session)
        voice.onEvent("voice.session", jsonOf(("conversation", "other"), ("session", "s9")))
        XCTAssertNil(voice.session)
        voice.onEvent("voice.session", jsonOf(("conversation", "conv1"), ("session", "s9")))
        XCTAssertEqual(voice.session, "s9")
        XCTAssertEqual(startedId, "s9")
        XCTAssertTrue(voice.active)
        voice.end()

        let early = VoiceConversation(remote: mac, device: FakeDevice(), apiAudio: FakeApiAudio())
        var handedOver: (NewSessionSpec, String)?
        early.onNewSessionFallback = { s, why in handedOver = (s, why) }
        await early.begin(scope: "proj", keylessOnly: false, newSession: spec)
        early.onEvent("voice.fallback", jsonOf(("conversation", "conv1"), ("reason", "network"), ("speech", "x"), ("message", "Lost it.")))
        XCTAssertEqual(handedOver?.0, spec)
        XCTAssertEqual(handedOver?.1, "Lost it.")
        XCTAssertFalse(early.active)
    }

    func testVoiceActionCardsAreShownAndAnswered() async {
        make(VoiceConfig(), picked: .keyless)
        await voice.begin(scope: nil, keylessOnly: false)
        voice.onEvent("voice.action", parseJSONObject(#"{"conversation":"conv1","name":"factory.stop","status":"needs_confirmation","speech":"Stop it?","data":{"token":"k"}}"#)!)
        let card = voice.cards[0]
        XCTAssertEqual(card.token, "k")
        XCTAssertEqual(card.speech, "Stop it?")
        XCTAssertTrue(card.needsConfirmation)
        voice.answered(card, speech: "Stopped.")
        XCTAssertTrue(voice.cards.isEmpty)
        XCTAssertEqual(device.spoken.last?.text, "Stopped.")
    }

    func testFocusLossPausesAndResumes() async {
        make(VoiceConfig(), picked: .keyless)
        await voice.begin(scope: nil, keylessOnly: false)
        voice.focusLost()
        XCTAssertTrue(voice.paused)
        XCTAssertEqual(voice.phase, "Paused")
        voice.focusGained()
        XCTAssertEqual(voice.phase, "Listening")
    }
}

final class VoiceConfigTests: XCTestCase {
    func testParsesKnownFieldsAndDropsEverythingElse() {
        let raw = parseJSONObject(#"""
            {"engine":"api","provider":"openai","providerName":"OpenAI","model":"gpt-realtime","rate":1.25,
             "voice":"alloy","confirmsRisky":false,"language":"en-US",
             "apiKey":"sk-live-123","api_key":"sk-2","secret":"s","token":"t"}
            """#)!
        let c = VoiceConfig.parse(raw)
        XCTAssertEqual(c.engine, .api)
        XCTAssertEqual(c.rate, 1.25)
        XCTAssertEqual(c.locale().identifier, "en-US")
        XCTAssertFalse(c.confirmsRisky)
        XCTAssertEqual(Set(c.json.keys), VoiceConfig.fields)
        XCTAssertFalse(c.json.encoded.contains("sk-"))
        let names = Mirror(reflecting: c).children.compactMap { $0.label?.lowercased() }
        XCTAssertTrue(names.allSatisfy { !$0.contains("key") && !$0.contains("secret") && !$0.contains("token") })
    }

    func testAutoLanguageMeansTheDeviceLocaleAndRateIsClamped() {
        let c = VoiceConfig.parse(jsonOf(("language", "auto"), ("rate", 7)))
        XCTAssertEqual(c.locale(device: Locale(identifier: "de-DE")).identifier, "de-DE")
        XCTAssertTrue(c.followsPhone)
        XCTAssertEqual(c.rate, 2)
        XCTAssertEqual(VoiceConfig.parse(nil).engine, .keyless)
    }

    func testSaysWhichVoiceIsUsed() {
        let api = VoiceConfig.parse(parseJSONObject(#"{"engine":"api","provider":"gemini","providerName":"Google Gemini Live"}"#))
        XCTAssertEqual(api.engineLabel(), "Google Gemini Live via the Mac")
        XCTAssertEqual(api.engineLabel(keylessOnly: true), "On this phone")
        XCTAssertEqual(VoiceConfig.parse(parseJSONObject(#"{"engine":"api","provider":"gemini"}"#)).engineLabel(), "gemini via the Mac")
        XCTAssertEqual(VoiceConfig.parse(parseJSONObject(#"{"engine":"keyless","providerName":"Google Gemini Live"}"#)).engineLabel(), "On this phone")
    }

    func testEngineSelection() {
        var c = VoiceConfig()
        c.engine = .api
        XCTAssertEqual(VoiceConfig.engine(config: c, picked: nil, keylessOnly: false), .api)
        XCTAssertEqual(VoiceConfig.engine(config: c, picked: .keyless, keylessOnly: false), .keyless, "the Mac's pick for this conversation wins")
        XCTAssertEqual(VoiceConfig.engine(config: c, picked: .api, keylessOnly: true), .keyless, "keyless only on the phone always wins")
    }

    func testNewSessionForVoiceStartAndSessionNew() {
        let spec = NewSessionSpec.parse(jsonOf(("space", "build"), ("ask", true), ("scope", "acme"), ("message", "x")))
        XCTAssertEqual(spec.space, "build")
        XCTAssertTrue(spec.ask)
        XCTAssertFalse(spec.assistant)
        XCTAssertEqual(spec.json, jsonOf(("space", "build"), ("assistant", false), ("ask", true)))
        let p = spec.sessionNew(message: "Fix the login", scope: "acme")
        XCTAssertEqual(p.string("message"), "Fix the login")
        XCTAssertEqual(p.bool("spoken"), true)
        XCTAssertEqual(p.string("scope"), "acme")
    }
}
