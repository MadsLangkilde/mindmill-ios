import XCTest
@testable import MindWheelCore

final class PendingMessageTests: XCTestCase {
    private func answer(_ items: String, count: Int) -> JSONObject { parseJSONObject(#"{"items":[\#(items)],"count":\#(count)}"#)! }

    func testARefreshWithoutTheMessageKeepsIt() {
        var log = ChatLog()
        _ = log.apply(answer(#"{"role":"assistant","text":"hi"}"#, count: 1), askedSince: 0)
        let k = log.addPending("kan du høre mig?", spoken: true)
        _ = log.apply(answer("", count: 1), askedSince: 1)
        XCTAssertEqual(log.items.last?.text, "kan du høre mig?")
        XCTAssertEqual(log.items.last?.pending, true)
        log.markSent(key: k)
        _ = log.apply(answer(#"{"role":"assistant","text":"more"}"#, count: 2), askedSince: 1)
        XCTAssertEqual(log.items.last?.text, "kan du høre mig?")
        XCTAssertEqual(log.items.last?.waiting, true)
    }

    func testTheTranscriptsCopyReplacesItEvenWrittenDifferently() {
        var log = ChatLog()
        log.addPending("Kan du høre mig", spoken: true)
        _ = log.apply(answer(#"{"role":"user","text":"kan du høre mig?","spoken":true}"#, count: 1), askedSince: 0)
        XCTAssertEqual(log.items.map(\.text), ["kan du høre mig?"])
        XCTAssertFalse(log.items[0].pending)
    }

    func testSpokenWordsInsideWhatTheMacStoredMatch() {
        var log = ChatLog()
        log.addPending("make a list of tasks", spoken: true)
        _ = log.apply(answer(#"{"role":"user","text":"(Said out loud) make a list of tasks"}"#, count: 1), askedSince: 0)
        XCTAssertTrue(log.items.allSatisfy { !$0.pending })
        XCTAssertEqual(log.items.count, 1)
    }

    func testAnOlderMessageWithTheSameWordsDoesntTakeIt() {
        var log = ChatLog()
        _ = log.apply(answer(#"{"role":"user","text":"yes"},{"role":"assistant","text":"ok"}"#, count: 2), askedSince: 0)
        log.addPending("yes")
        log.restart()
        _ = log.apply(answer(#"{"role":"user","text":"yes"},{"role":"assistant","text":"ok"}"#, count: 2), askedSince: 0)
        XCTAssertEqual(log.items.last?.pending, true)
        XCTAssertEqual(log.items.count, 3)
        _ = log.apply(answer(#"{"role":"user","text":"Yes."}"#, count: 3), askedSince: 2)
        XCTAssertEqual(log.items.map(\.pending), [false, false, false])
    }

    func testRestartKeepsWhatIsOnItsWay() {
        var log = ChatLog()
        _ = log.apply(answer(#"{"role":"assistant","text":"a"},{"role":"assistant","text":"b"}"#, count: 2), askedSince: 0)
        log.addPending("go on")
        XCTAssertTrue(log.apply(answer("", count: 1), askedSince: 2))
        log.restart()
        _ = log.apply(answer(#"{"role":"assistant","text":"a"}"#, count: 1), askedSince: 0)
        XCTAssertEqual(log.items.map(\.text), ["a", "go on"])
    }

    func testAFailedMessageStaysUntilSentAgain() {
        var log = ChatLog()
        let k = log.addPending("hello")
        log.failPending(key: k)
        _ = log.apply(answer(#"{"role":"assistant","text":"x"}"#, count: 1), askedSince: 0)
        XCTAssertEqual(log.items.last?.failed, true)
        XCTAssertEqual(log.items.last?.waiting, false)
        XCTAssertEqual(log.pendingKey("Hello"), k)
    }

    func testOthersMessagesDontMatch() {
        let item = ChatItem.parse(parseJSONObject(#"{"role":"user","text":"x","from":{"name":"Terminal","kind":"outside"},"body":"hello"}"#)!)
        XCTAssertFalse(PendingMatch.matches("hello", item: item))
        XCTAssertTrue(item.fromOutside)
    }
}

final class MessageTimesTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Copenhagen")!
        return c
    }

    private let da = Locale(identifier: "en_DK")
    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testLabels() {
        let now = date("2026-12-17T15:00:00Z")
        XCTAssertEqual(MessageTimes.label(date("2026-12-17T13:32:00Z"), now: now, calendar: cal, locale: da), "14.32")
        XCTAssertEqual(MessageTimes.label(date("2026-12-16T13:32:00Z"), now: now, calendar: cal, locale: da), "Yesterday 14.32")
        XCTAssertEqual(MessageTimes.label(date("2026-12-14T13:32:00Z"), now: now, calendar: cal, locale: da), "Mon 14.32")
        XCTAssertEqual(MessageTimes.label(date("2026-12-02T13:32:00Z"), now: now, calendar: cal, locale: da), "2 Dec 14.32")
    }

    func testTwelveHourLocales() {
        let now = date("2026-12-17T15:00:00Z")
        let us = Locale(identifier: "en_US")
        XCTAssertTrue(MessageTimes.label(date("2026-12-17T13:32:00Z"), now: now, calendar: cal, locale: us).contains("PM"))
    }

    func testSeparatorsWhenTheDayChanges() {
        let now = date("2026-12-17T15:00:00Z")
        let dates: [Date?] = [date("2025-12-01T10:00:00Z"), date("2026-12-16T09:00:00Z"), nil, date("2026-12-16T10:00:00Z"),
                              date("2026-12-17T08:00:00Z")]
        let s = MessageTimes.separators(dates, now: now, calendar: cal, locale: da)
        XCTAssertEqual(s[0], "1 Dec 2025")
        XCTAssertEqual(s[1], "Yesterday")
        XCTAssertNil(s[3])
        XCTAssertEqual(s[4], "Today")
    }
}

final class VoiceLocaleTests: XCTestCase {
    private let supported = ["da-DK", "de-DE", "en-US", "en-GB", "en-DK", "sv-SE", "nb-NO"]

    func testADanishPhoneListensInDanishNeverGuessing() {
        XCTAssertEqual(VoiceLocale.pick(phone: "auto", mac: "auto", preferred: ["da-DK", "en-DK"], supported: supported), "da-DK")
        XCTAssertEqual(VoiceLocale.pick(phone: nil, mac: "auto", preferred: ["da"], supported: supported), "da-DK")
    }

    func testThePhonesChoiceBeatsTheMacs() {
        XCTAssertEqual(VoiceLocale.pick(phone: "da-DK", mac: "en-US", preferred: ["en-US"], supported: supported), "da-DK")
        XCTAssertEqual(VoiceLocale.pick(phone: "auto", mac: "en_GB", preferred: ["da-DK"], supported: supported), "en-GB")
    }

    func testTheSameLanguageInAnotherRegion() {
        XCTAssertEqual(VoiceLocale.pick(phone: "auto", mac: "auto", preferred: ["en-DK"], supported: ["da-DK", "en-US", "en-GB"]), "en-US")
        XCTAssertEqual(VoiceLocale.pick(phone: "auto", mac: "auto", preferred: ["fi-FI", "en-GB"], supported: supported), "en-GB")
        XCTAssertEqual(VoiceLocale.pick(phone: "auto", mac: "auto", preferred: ["fi-FI"], supported: supported), "en-US")
    }

    func testSettingsKeepTheLanguageAndPause() {
        var s = AppSettings()
        s.voiceLanguage = "da-DK"
        s.turnPauseMs = 9_000
        let back = AppSettings.from(s.json)
        XCTAssertEqual(back.voiceLanguage, "da-DK")
        XCTAssertEqual(back.turnPauseMs, 5_000)
        XCTAssertEqual(AppSettings.from(nil).turnPauseMs, 2_500)
    }
}
