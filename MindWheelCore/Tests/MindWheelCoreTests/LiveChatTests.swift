import XCTest
@testable import MindWheelCore

/// The same picks every run.
func seededPicks(_ seed: UInt64) -> (Int) -> Int {
    var state = seed &* 6364136223846793005 &+ 1442695040888963407
    return { n in
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(max(1, n)))
    }
}

@MainActor
final class LiveFx: LiveEffects {
    var log: [String] = []
    var spoken: [(id: String, text: String)] = []
    var sent: [String] = []
    var notes: [String] = []
    var timer: Int?
    var timerStarts = 0
    var confirm: Int?
    var stops = 0

    func startListening() { log.append("listen") }
    func stopListening() { log.append("stopListening") }
    func restartListening() { log.append("restart") }
    func speak(_ text: String, id: String) { spoken.append((id, text)) }
    func stopSpeaking() { log.append("stopSpeaking") }
    func startBargeInWatch(strict: Bool) { log.append(strict ? "watch:strict" : "watch") }
    func stopBargeInWatch() { log.append("unwatch") }
    func send(_ text: String) { sent.append(text) }
    func stopSession() { stops += 1 }
    func startSendTimer(ms: Int) { timer = ms; timerStarts += 1 }
    func cancelSendTimer() { timer = nil }
    func startConfirmTimer(ms: Int) { confirm = ms }
    func cancelConfirmTimer() { confirm = nil }
    func note(_ text: String) { notes.append(text) }
}

@MainActor
final class LiveChatMachineTests: XCTestCase {
    private let ackEN = Acknowledgements.phrases[.en]!
    private let waitingEN = Acknowledgements.waitingPhrases[.en]!

    private func machine(_ fx: LiveFx, seed: UInt64 = 1) -> LiveChatMachine {
        LiveChatMachine(fx: fx, acknowledgements: Acknowledgements(random: seededPicks(seed)))
    }

    /// Says `text` and pauses long enough for it to go.
    private func say(_ m: LiveChatMachine, _ fx: LiveFx, _ text: String...) {
        for t in text { m.partial(t); m.heard(t) }
        XCTAssertNotNil(fx.timer, "the pause timer runs")
        fx.timer = nil
        m.pauseOver()
    }

    private func finishSpeaking(_ m: LiveChatMachine, _ fx: LiveFx) { for s in fx.spoken { m.utteranceDone(s.id) } }
    private func texts(_ fx: LiveFx, from: Int = 0) -> [String] { fx.spoken.dropFirst(from).map(\.text) }

    func testCollectsWhatIsSaidUntilAPauseThenSendsItAndAcknowledges() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        XCTAssertEqual(m.phase, .listening)
        m.partial("what needs")
        m.heard("  what needs me ")
        XCTAssertTrue(fx.sent.isEmpty, "nothing goes after one short pause")
        XCTAssertEqual(fx.timer, LiveChatMachine.pauseMs)
        let starts = fx.timerStarts
        m.partial("today")
        XCTAssertEqual(fx.timerStarts, starts + 1, "new words start the pause over")
        m.heard("today")
        XCTAssertEqual(m.draft, "what needs me today")
        m.pauseOver()
        XCTAssertEqual(fx.sent, ["what needs me today"])
        XCTAssertEqual(m.draft, "")
        XCTAssertTrue(m.working)
        XCTAssertEqual(m.phase, .speaking)
        XCTAssertEqual(fx.spoken.count, 1)
        let ack = fx.spoken[0]
        XCTAssertTrue(ackEN.contains(ack.text))
        XCTAssertEqual(fx.notes, [ack.text], "the acknowledgement shows in the chat too")
        XCTAssertTrue(fx.log.contains("stopListening"), "the recogniser is off while the phone talks")

        fx.log.removeAll()
        m.utteranceDone(ack.id)
        XCTAssertEqual(m.phase, .waiting, "it listens while Claude works")
        XCTAssertEqual(fx.log, ["unwatch", "listen"])

        m.reply("Two things need you.")
        XCTAssertEqual(m.phase, .speaking)
        XCTAssertEqual(fx.notes.count, 1, "replies are in the chat already")
        m.sessionWorking(false)
        XCTAssertEqual(m.phase, .speaking, "still speaking")
        m.utteranceDone(fx.spoken[1].id)
        XCTAssertEqual(m.phase, .listening)
        XCTAssertFalse(m.working)
    }

    func testWhatIsSaidWhileTheSessionWorksIsSentAndSaidToWaitAndRepliesWaitForTheUser() {
        let fx = LiveFx()
        let m = machine(fx, seed: 2)
        m.start()
        say(m, fx, "Fix the login bug")
        finishSpeaking(m, fx)
        XCTAssertEqual(m.phase, .waiting)

        m.partial("and also")
        m.reply("I found the bug.")
        XCTAssertEqual(fx.spoken.count, 1, "a reply doesn't cut the user off")
        m.heard("and also check the logout")
        m.pauseOver()
        XCTAssertEqual(fx.sent, ["Fix the login bug", "and also check the logout"])
        XCTAssertTrue(waitingEN.contains(fx.spoken[1].text), "it says the new one waits")
        XCTAssertEqual(fx.spoken[2].text, "I found the bug.", "the held reply follows")
        XCTAssertTrue(m.working)
    }

    func testATurnSomeoneElseStartedMakesItWaitAndItsReplyIsRead() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        m.sessionWorking(true)
        XCTAssertEqual(m.phase, .waiting)
        m.reply("The API session finished.")
        XCTAssertEqual(texts(fx), ["The API session finished."])
        m.sessionWorking(false)
        finishSpeaking(m, fx)
        XCTAssertEqual(m.phase, .listening)
        m.reply("Another session is done too.")
        XCTAssertEqual(fx.spoken.last?.text, "Another session is done too.", "replies are read while nothing was asked as well")
    }

    func testRepliesQueueAfterWhatIsBeingSaidAndNeverCutItOff() {
        let fx = LiveFx()
        let m = machine(fx, seed: 3)
        m.start()
        say(m, fx, "two things")
        m.reply("Answer one. It has two sentences.")
        m.reply("Answer two.")
        XCTAssertEqual(texts(fx, from: 1), ["Answer one.", "It has two sentences.", "Answer two."])
        XCTAssertFalse(fx.log.contains("stopSpeaking"))
        XCTAssertEqual(m.queued, 4)
    }

    func testSayingStopWhileTheSessionWorksStopsIt() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        say(m, fx, "Refactor everything")
        finishSpeaking(m, fx)
        m.heard("Stop!")
        XCTAssertEqual(fx.stops, 1)
        XCTAssertEqual(fx.sent, ["Refactor everything"], "stop isn't sent as a message")
        XCTAssertEqual(fx.spoken.last?.text, LivePhrases.stopped(.en))
        XCTAssertEqual(fx.notes.last, LivePhrases.stopped(.en))
        m.reply("the rest of the stopped work")
        XCTAssertEqual(fx.spoken.last?.text, LivePhrases.stopped(.en), "nothing more of the stopped turn is said")
        finishSpeaking(m, fx)
        XCTAssertEqual(m.phase, .listening)
        m.heard("stop")
        XCTAssertEqual(fx.stops, 1, "stop with nothing running does nothing")
        XCTAssertNil(fx.timer)
        m.sessionWorking(false)
        m.reply("Something new.")
        XCTAssertEqual(fx.spoken.last?.text, "Something new.", "once the session is idle, replies are read again")
    }

    func testStopCommandsAreWholeUtterances() {
        for t in ["Stop", "stop it.", "Hold op", "annuller", "MindWheel, stop", "mind wheel stop", "cancel that"] { XCTAssertTrue(StopCommand.matches(t), t) }
        for t in ["stop the build after the tests", "don't stop", "cancel the meeting"] { XCTAssertFalse(StopCommand.matches(t), t) }
    }

    func testASoundOverAReplyIsABargeInOnlyWhenWordsFollow() {
        let fx = LiveFx()
        let m = machine(fx, seed: 4)
        m.start()
        m.heard(" ")
        XCTAssertNil(fx.timer)
        say(m, fx, "hi")
        finishSpeaking(m, fx)
        m.reply("A long answer. With two sentences.")
        fx.log.removeAll()
        m.soundWhileSpeaking()
        XCTAssertEqual(fx.log, ["unwatch", "listen"], "a sound alone never stops the phone's speech")
        XCTAssertEqual(fx.confirm, LiveChatMachine.confirmMs)
        XCTAssertTrue(m.checkingBargeIn)
        XCTAssertEqual(m.phase, .speaking, "it listens while it goes on speaking")
        let before = fx.spoken.count
        m.reply("Another reply.")
        XCTAssertEqual(fx.spoken.count, before, "nothing is said while it checks")

        m.partial("wait")
        XCTAssertNil(fx.confirm, "words: the user is talking")
        XCTAssertFalse(m.checkingBargeIn)
        XCTAssertTrue(fx.log.contains("stopSpeaking"), "recognised words stop the speech")
        XCTAssertEqual(m.phase, .waiting)
        m.heard("wait, use the other branch")
        m.pauseOver()
        XCTAssertEqual(fx.sent, ["hi", "wait, use the other branch"])
        let after = texts(fx, from: before)
        XCTAssertTrue(waitingEN.contains(after[0]))
        XCTAssertEqual(after[1], "Another reply.", "a reply that came meanwhile is still read")
        XCTAssertEqual(fx.spoken.filter { $0.text == "With two sentences." }.count, 1, "the rest of the cut reply is left to the chat")
        m.reply("New answer.")
        XCTAssertEqual(fx.spoken.last?.text, "New answer.", "later replies are read as usual")
    }

    func testASoundThatIsNotTheUserNeverInterruptsTheSpeech() {
        let fx = LiveFx()
        let m = machine(fx, seed: 5)
        m.start()
        say(m, fx, "hi")
        finishSpeaking(m, fx)
        m.reply("One. Two. Three.")
        let one = fx.spoken.first { $0.text == "One." }!
        m.utteranceDone(one.id)
        fx.log.removeAll()
        m.soundWhileSpeaking()
        let before = fx.spoken.count
        m.confirmOver()
        XCTAssertEqual(texts(fx, from: before), [], "nothing was cut, so nothing is said again")
        XCTAssertFalse(fx.log.contains("stopSpeaking"))
        XCTAssertEqual(m.phase, .speaking)
        XCTAssertTrue(fx.log.contains("stopListening"), "the recogniser stops again")
        XCTAssertTrue(fx.log.contains("watch:strict"), "watching harder after a false alarm")

        fx.log.removeAll()
        m.soundWhileSpeaking()
        m.heardNothing()
        XCTAssertFalse(fx.log.contains { $0.hasPrefix("watch") }, "after two false alarms it stops watching for this stretch")

        finishSpeaking(m, fx)
        XCTAssertEqual(m.phase, .waiting)
        fx.log.removeAll()
        m.reply("Fresh.")
        XCTAssertTrue(fx.log.contains("watch"), "the next stretch is watched as usual")
    }

    func testAPauseToThinkMidSentenceDoesntSendHalfOfIt() {
        let fx = LiveFx()
        let m = machine(fx)
        m.pauseMs = 3_000
        m.start()
        m.partial("I want a list of")
        XCTAssertEqual(fx.timer, 3_000)
        m.heardNothing()
        XCTAssertTrue(fx.sent.isEmpty, "a noise or the recogniser giving up ends nothing")
        m.reply("Something else came in.")
        XCTAssertTrue(fx.spoken.isEmpty, "nothing is said while the user is mid-sentence")
        m.partial("tasks for the factory")
        m.pauseOver()
        XCTAssertEqual(fx.sent, ["I want a list of tasks for the factory"], "the words still in the recogniser go too")
        XCTAssertTrue(fx.log.contains("restart"), "and it listens afresh, so they aren't heard twice")
        XCTAssertTrue(texts(fx).contains("Something else came in."), "the held reply follows once the turn has gone")
    }

    func testThePauseStaysInItsRange() {
        let m = machine(LiveFx())
        m.pauseMs = 200
        XCTAssertEqual(m.pauseMs, 1_000)
        m.pauseMs = 60_000
        XCTAssertEqual(m.pauseMs, 5_000)
    }

    func testTheStopButtonStopsReadingAndLaterRepliesAreStillRead() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        say(m, fx, "what's new")
        XCTAssertEqual(fx.spoken.count, 1)
        XCTAssertTrue(fx.spoken[0].id.hasPrefix("ack:"))
        m.stopSpeaking()
        XCTAssertEqual(m.phase, .waiting)
        m.reply("Three things changed today.")
        XCTAssertEqual(fx.spoken.last?.text, "Three things changed today.")
    }

    func testLosingTheAudioPausesAndResumesWithoutDroppingAnything() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        say(m, fx, "hi")
        finishSpeaking(m, fx)
        m.reply("First. Second.")
        m.pause()
        XCTAssertEqual(m.phase, .paused)
        XCTAssertTrue(fx.log.contains("stopSpeaking"))
        m.reply("Third.")
        let before = fx.spoken.count
        m.resume()
        XCTAssertEqual(texts(fx, from: before), ["First.", "Second.", "Third."])
        XCTAssertEqual(m.phase, .speaking)

        finishSpeaking(m, fx)
        m.partial("and")
        m.heard("and the tests")
        m.pause()
        XCTAssertEqual(m.draft, "and the tests", "what was heard is kept")
        m.resume()
        XCTAssertEqual(fx.timer, LiveChatMachine.pauseMs, "and it goes after the pause")
    }

    func testTheSendButtonSendsAtOnceWithTheWordsStillComingIn() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        m.heard("open the")
        m.partial("backlog")
        m.sendNow(extra: "backlog")
        XCTAssertEqual(fx.sent, ["open the backlog"])
        XCTAssertNil(fx.timer)
    }

    func testAFailedSendSaysSoAndListensAgain() {
        let fx = LiveFx()
        let m = machine(fx)
        m.start()
        say(m, fx, "hi")
        m.failed("That wasn't sent.")
        XCTAssertEqual(fx.notes.last, "That wasn't sent.")
        m.sessionWorking(false)
        finishSpeaking(m, fx)
        XCTAssertEqual(m.phase, .listening)
        XCTAssertFalse(m.working)
        m.giveBack("hi")
        XCTAssertEqual(m.draft, "hi", "a message that never reached a session comes back to send again")
        m.end()
        XCTAssertEqual(m.phase, .idle)
    }

    func testAcknowledgementsNeverRepeatInARowAndFollowTheLanguage() {
        let acks = Acknowledgements(random: seededPicks(7))
        var last = ""
        for _ in 0..<200 {
            let next = acks.next(.da)
            XCTAssertNotEqual(next, last)
            XCTAssertTrue(Acknowledgements.phrases[.da]!.contains(next))
            last = next
        }
        XCTAssertTrue(Acknowledgements.waitingPhrases[.da]!.contains(acks.waiting(.da)))
        XCTAssertEqual(LiveLanguage.of("da-DK"), .da)
        XCTAssertEqual(LiveLanguage.of("en-US", device: Locale(identifier: "da_DK")), .en)
        XCTAssertEqual(LiveLanguage.of("auto", device: Locale(identifier: "da_DK")), .da)
        XCTAssertEqual(LiveLanguage.of(nil, device: Locale(identifier: "en_US")), .en)
    }
}

final class SpokenTextTests: XCTestCase {
    func testRepliesAreReadWithoutMarkdownAndOptionsBriefly() {
        let reply = """
            ## Today
            You have **two** things: a [review](https://x.y/z) and `kb` facts.

            | a | b |
            |---|---|
            | 1 | 2 |

            ```kotlin
            val x = 1
            ```
            - First item
            - Second item

            ```choices
            Do the review (Recommended)
            Later
            Skip it
            ```
            """
        XCTAssertEqual(SpokenText.of(reply, language: .en),
                       "Today. You have two things: a review and kb facts. First item. Second item. Options: Do the review, Later or Skip it.")
        XCTAssertEqual(SpokenText.options(["Ja", "Nej"], language: .da), "Muligheder: Ja eller Nej.")
        let long = (1...40).map { "Sentence number \($0) is here." }.joined(separator: " ")
        let said = SpokenText.of(long, language: .en, limit: 200)
        XCTAssertLessThan(said.count, 260)
        XCTAssertTrue(said.hasSuffix("The rest is in the chat."))
    }

    func testRepliesAreSpokenSentenceBySentence() {
        XCTAssertEqual(SpokenText.sentences("One. Two?  Three! Four… Five"), ["One.", "Two?", "Three!", "Four…", "Five"])
        XCTAssertEqual(SpokenText.sentences("Version 1.2 is out."), ["Version 1.2 is out."])
        XCTAssertEqual(LivePhrases.about(["Overview"], .en), "About the message from Overview:")
        XCTAssertEqual(LivePhrases.about(["MindWheel", "Session “API”"], .en), "About the messages from MindWheel and Session “API”:")
        XCTAssertEqual(LivePhrases.about(["Overview"], .da), "Om beskeden fra Overview:")
    }

    func testFollowsEveryReplyInOrderAndSaysWhoElseAMessageWasFrom() {
        func u(_ t: String, _ from: Sender? = nil) -> ChatItem { ChatItem(id: 0, role: "user", text: t, from: from) }
        func a(_ t: String) -> ChatItem { ChatItem(id: 0, role: "assistant", text: t) }
        let f = ReplyFollower()
        let before = [u("old"), a("old answer")]
        f.start(before.count)
        XCTAssertTrue(f.follow(before).isEmpty, "history isn't read")
        let first = before + [u("Fix login"), u("and logout"), ChatItem(id: 0, role: "tool", text: "Read\tx"), a("Fixed login.")]
        XCTAssertEqual(f.follow(first), [ReplyFollower.Reply(item: a("Fixed login."))])
        let api = Sender(name: "Session “API”", kind: "session")
        let more = first + [a("Logout too."), u("Endpoint done.", api), ChatItem(id: 0, role: "error", text: "Failed: no network"), u("me too"), a("Both noted.")]
        let replies = f.follow(more)
        XCTAssertEqual(replies.map(\.item.text), ["Logout too.", "Failed: no network", "Both noted."])
        XCTAssertEqual(replies[1].about, [api], "an answer to another session's message says so")
        XCTAssertTrue(replies[2].about.isEmpty, "one the user asked too doesn't")
        let voice = ChatItem(id: 0, role: "assistant", text: "I passed it on.", from: Sender(name: "Voice", kind: "voice"), spoken: true)
        XCTAssertTrue(f.follow(more + [voice]).isEmpty, "what live voice said isn't Claude's reply")
        XCTAssertTrue(f.following)
        f.reset()
        XCTAssertFalse(f.following)
    }
}

/// A Mac with one session, for live chat.
@MainActor
final class FakeLiveMac {
    var items: [JSONObject] = []
    var busy = false
    var queued = 0
    var failSends = false
    var sent: [String] = []
    var spoken: [Bool] = []
    var calls: [String] = []
    var newParams: JSONObject?
    var id = "s1"

    func user(_ text: String) { items.append(jsonOf(("role", "user"), ("text", text))) }
    func claude(_ text: String) { items.append(jsonOf(("role", "assistant"), ("text", text))) }

    func call(_ method: String, _ p: JSONObject) async throws -> JSONObject {
        calls.append(method)
        switch method {
        case "session.get":
            let since = p.int("since") ?? 0
            return jsonOf(("session", jsonOf(("id", id), ("busy", busy), ("queued", queued), ("state", busy ? "working" : "waiting"))),
                          ("items", Array(items.dropFirst(since)).map(JSON.object)), ("count", items.count))
        case "session.send":
            if failSends { throw RemoteError("failed", "The Mac went away.") }
            let text = p.string("text") ?? ""
            sent.append(text)
            spoken.append(p.bool("spoken") == true)
            if busy { queued += 1 }
            items.append(jsonOf(("role", "user"), ("text", text), ("spoken", p.bool("spoken"))))
            busy = true
            return jsonOf(("sent", true))
        case "session.new":
            newParams = p
            id = "s2"
            items = [jsonOf(("role", "user"), ("text", p.string("message") ?? ""), ("spoken", true))]
            busy = true
            return jsonOf(("id", "s2"))
        case "voice.config":
            return jsonOf(("engine", "keyless"), ("language", "en-US"))
        default:
            return JSONObject()
        }
    }
}

@MainActor
final class ManualTimers {
    private var pending: [(id: Int, fire: @MainActor () -> Void)] = []
    private var n = 0

    var timer: LiveTimer {
        { [unowned self] _, fire in
            self.n += 1
            let id = self.n
            self.pending.append((id, fire))
            return { [weak self] in self?.pending.removeAll { $0.id == id } }
        }
    }

    func fireAll() {
        let due = pending
        pending = []
        due.forEach { $0.fire() }
    }
}

@MainActor
final class LiveChatInSessionTests: XCTestCase {
    func settle() async { for _ in 0..<40 { await Task.yield() } }

    func testWhatIsSaidShowsAtOnceAndEveryReplyIsReadInOrder() async {
        let mac = FakeLiveMac()
        mac.user("hi")
        mac.claude("Hello.")
        let phone = FakeDevice()
        let timers = ManualTimers()
        let live = LiveChat(call: mac.call, device: phone, timer: timers.timer, acknowledgements: Acknowledgements(random: seededPicks(1)))
        live.startInSession("s1")
        await settle()
        XCTAssertEqual(live.phase, .listening)
        XCTAssertTrue(phone.log.contains("dictate"), "it keeps listening, utterance after utterance")
        XCTAssertEqual(live.log.items.map(\.text), ["hi", "Hello."])
        XCTAssertTrue(phone.spoken.isEmpty, "history isn't read out")

        phone.events?.partial("Fix the")
        XCTAssertEqual(live.partialText, "Fix the", "what is said shows from the first word")
        phone.say("Fix the login bug")
        XCTAssertEqual(live.draft, "Fix the login bug")
        timers.fireAll()
        let shown = live.log.items
        XCTAssertEqual(shown[2].text, "Fix the login bug")
        XCTAssertTrue(shown[2].pending && shown[2].spoken, "it shows at once, on its way")
        XCTAssertTrue(shown[3].local && Acknowledgements.phrases[.en]!.contains(shown[3].text), "the acknowledgement shows after it, on the phone only")
        XCTAssertEqual(live.unconfirmed.map(\.text), [shown[2].text, shown[3].text])
        await settle()
        XCTAssertEqual(live.log.confirmedItems.map(\.text), ["hi", "Hello.", "Fix the login bug"])
        XCTAssertFalse(live.log.items[2].pending)
        XCTAssertEqual(mac.sent, ["Fix the login bug"])
        XCTAssertEqual(mac.spoken, [true])
        phone.finishSpeaking()
        XCTAssertEqual(live.phase, .waiting)
        XCTAssertTrue(live.working)

        phone.say("and check the logout")
        timers.fireAll()
        await settle()
        XCTAssertEqual(mac.sent.count, 2, "sent at once; the Mac keeps it for after the turn")
        XCTAssertEqual(live.log.queued, 1)
        XCTAssertTrue(Acknowledgements.waitingPhrases[.en]!.contains(phone.spoken.last!.text))
        phone.finishSpeaking()

        let from = phone.spoken.count
        mac.claude("Fixed the login.")
        mac.items.append(jsonOf(("role", "tool"), ("text", "Read\tLogout.kt")))
        mac.claude("The logout works too.")
        mac.user("✉ API (lead)\nThe endpoint is done.")
        mac.claude("Good, the API is ready.")
        mac.busy = false
        mac.queued = 0
        live.onSessionChanged("s1")
        await settle()
        let crew = live.log.items.first { $0.from != nil }!
        XCTAssertEqual(crew.body, "The endpoint is done.")
        XCTAssertEqual(phone.spoken.dropFirst(from).map(\.text),
                       ["Fixed the login.", "The logout works too.", LivePhrases.about([crew.from!.name], .en) + " Good, the API is ready."])
        XCTAssertFalse(phone.log.contains("stopSpeak"), "nothing was cut off")
        phone.finishSpeaking()
        XCTAssertEqual(live.phase, .listening)
        live.end()
        XCTAssertEqual(live.phase, .idle)
        XCTAssertTrue(phone.log.contains("finish"))
    }

    func testAnUtteranceThatFailsStaysToSendAgain() async {
        let mac = FakeLiveMac()
        mac.claude("Hi.")
        let phone = FakeDevice()
        let timers = ManualTimers()
        let live = LiveChat(call: mac.call, device: phone, timer: timers.timer)
        live.startInSession("s1")
        await settle()
        mac.failSends = true
        phone.say("Ship it")
        timers.fireAll()
        await settle()
        let failed = live.log.items.first { $0.role == "user" }!
        XCTAssertEqual(failed.text, "Ship it")
        XCTAssertTrue(failed.failed)
        XCTAssertTrue(live.notice?.hasPrefix("Not sent") == true)
        XCTAssertTrue(live.log.items.contains { $0.local && $0.text == LivePhrases.notSent(.en) })
        XCTAssertTrue(phone.spoken.contains { $0.text == LivePhrases.notSent(.en) })
        XCTAssertFalse(phone.spoken.contains { $0.text == LivePhrases.noAnswer(.en) })
        XCTAssertFalse(live.working)

        mac.failSends = false
        live.resend(failed.key!)
        await settle()
        XCTAssertEqual(mac.sent, ["Ship it"])
        XCTAssertFalse(live.log.items.contains { $0.failed || $0.pending })
        XCTAssertEqual(live.log.items.filter { !$0.local }.map(\.text), ["Hi.", "Ship it"], "the notes stay after it")
        live.end()
    }

    func testTheFirstThingSaidStartsANewSession() async {
        let mac = FakeLiveMac()
        let phone = FakeDevice()
        let timers = ManualTimers()
        let live = LiveChat(call: mac.call, device: phone, timer: timers.timer)
        var made: String?
        var created: String?
        live.onCreated = { created = $0 }
        live.startNew(NewSessionSpec(space: "plan", assistant: true), scope: "acme") { made = $0 }
        await settle()
        XCTAssertTrue(live.fromNew)
        XCTAssertNil(live.session)
        XCTAssertFalse(mac.calls.contains("session.get"))
        phone.say("Plan the launch")
        timers.fireAll()
        XCTAssertEqual(live.unconfirmed.count, 1, "the acknowledgement shows before the session exists")
        await settle()
        XCTAssertEqual(mac.newParams?.string("message"), "Plan the launch")
        XCTAssertEqual(mac.newParams?.bool("spoken"), true)
        XCTAssertEqual(mac.newParams?.bool("assistant"), true)
        XCTAssertEqual(mac.newParams?.string("scope"), "acme")
        XCTAssertEqual(made, "s2")
        XCTAssertEqual(created, "s2")
        XCTAssertEqual(live.session, "s2")
        XCTAssertTrue(live.log.items.contains { $0.local }, "notes said before the session go into its chat")
        phone.finishSpeaking()
        XCTAssertTrue(live.working)

        mac.claude("Launch plan ready.")
        mac.busy = false
        live.onSessionChanged("s2")
        await settle()
        XCTAssertEqual(phone.spoken.last?.text, "Launch plan ready.")
        XCTAssertEqual(phone.spoken.filter { $0.text == "Plan the launch" }.count, 0, "the user's own words aren't read back")
        live.handedOver()
        XCTAssertFalse(live.fromNew)
        live.end()
    }

    func testSayingStopStopsTheSession() async {
        let mac = FakeLiveMac()
        let phone = FakeDevice()
        let timers = ManualTimers()
        let live = LiveChat(call: mac.call, device: phone, timer: timers.timer)
        live.startInSession("s1")
        await settle()
        phone.say("Refactor everything")
        timers.fireAll()
        await settle()
        phone.finishSpeaking()
        XCTAssertTrue(live.working)
        phone.say("stop")
        await settle()
        XCTAssertTrue(mac.calls.contains("session.stop"))
        XCTAssertEqual(mac.sent, ["Refactor everything"])
        XCTAssertEqual(phone.spoken.last?.text, LivePhrases.stopped(.en))
        live.end()
    }
}
