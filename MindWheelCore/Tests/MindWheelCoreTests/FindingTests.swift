import XCTest
@testable import MindWheelCore

final class FindingTests: XCTestCase {
    let fp = String(repeating: "ab", count: 32)
    let other = String(repeating: "cd", count: 32)
    let t0 = Date(timeIntervalSince1970: 0)

    func testTargetsAreNamesOrAddressesWithAnOptionalPort() {
        XCTAssertEqual(MindWheelTarget.parse(" studio-mac ")?.host, "studio-mac")
        XCTAssertEqual(MindWheelTarget.parse("studio-mac")?.port, 7878)
        XCTAssertEqual(MindWheelTarget.parse("100.101.102.103:7900")?.port, 7900)
        XCTAssertEqual(MindWheelTarget.parse("wss://studio-mac.tail.ts.net/")?.host, "studio-mac.tail.ts.net")
        XCTAssertEqual(MindWheelTarget.parse("[fd7a:115c:a1e0::1]:7878")?.host, "fd7a:115c:a1e0::1")
        XCTAssertEqual(MindWheelTarget.parse("fd7a:115c:a1e0::1")?.host, "fd7a:115c:a1e0::1")
        XCTAssertNil(MindWheelTarget.parse(""))
        XCTAssertNil(MindWheelTarget.parse("studio mac"))
        XCTAssertNil(MindWheelTarget.parse("studio:99999"))
    }

    func testAProbedMindWheelIsNamedByItsChallengeOrItsHost() {
        let named = MindWheelTarget.link(fingerprint: fp, challenge: jsonOf(("name", "Studio"), ("owner", jsonOf(("name", "Sam"))),
                                                                          ("joining", false), ("pairing", "open")),
                                        host: "studio-mac.tail.ts.net", port: 7878)
        XCTAssertEqual(named.name, "Studio")
        XCTAssertEqual(named.owner, "Sam")
        XCTAssertFalse(named.takesOthers)
        XCTAssertTrue(named.pairsWithoutCode)
        XCTAssertEqual(MindWheelTarget.link(fingerprint: fp, challenge: nil, host: "studio-mac.tail.ts.net", port: 7878).name, "studio-mac")
    }

    func testOffersComeOnlyFromTailscaleAddresses() {
        XCTAssertTrue(PairOffer.fromTailnet("100.64.0.1"))
        XCTAssertTrue(PairOffer.fromTailnet("100.127.255.254"))
        XCTAssertTrue(PairOffer.fromTailnet("::ffff:100.100.1.2"))
        XCTAssertTrue(PairOffer.fromTailnet("fd7a:115c:a1e0:ab12::1"))
        XCTAssertTrue(PairOffer.fromTailnet("fd7a:115c:a1e0::5%utun4"))
        XCTAssertFalse(PairOffer.fromTailnet("100.128.0.1"))
        XCTAssertFalse(PairOffer.fromTailnet("192.168.1.5"))
        XCTAssertFalse(PairOffer.fromTailnet("fd7a:115c:a1e1::1"))
        XCTAssertFalse(PairOffer.fromTailnet("studio-mac"))
    }

    func testReadsAPairingOfferAndAnswersWithTheDevice() {
        let line = #"{"v":1,"kind":"mindwheel.pair","name":"Studio","owner":"Sam","hosts":["100.64.0.2"],"port":7878,"fp":"\#(fp.uppercased())","expiresIn":120}"#
        let offer = PairOffer.parse(line, now: t0)
        XCTAssertEqual(offer?.link.name, "Studio")
        XCTAssertEqual(offer?.link.fingerprint, fp)
        XCTAssertEqual(offer?.link.pairsWithoutCode, false)
        XCTAssertEqual(offer?.expiresAt, t0.addingTimeInterval(120))
        XCTAssertEqual(offer?.live(t0.addingTimeInterval(119)), true)
        XCTAssertEqual(offer?.live(t0.addingTimeInterval(120)), false)
        XCTAssertNil(PairOffer.parse(#"{"kind":"mindwheel.join","hosts":["100.64.0.2"],"port":7878,"fp":"\#(fp)"}"#))
        XCTAssertNil(PairOffer.parse(#"{"kind":"mindwheel.pair","hosts":[],"port":7878,"fp":"\#(fp)"}"#))
        XCTAssertNil(PairOffer.parse("not json"))
        XCTAssertEqual(PairOffer.parse(#"{"kind":"mindwheel.pair","hosts":["h"],"port":1,"fp":"\#(fp)","expiresIn":99999}"#, now: t0)?.expiresAt,
                       t0.addingTimeInterval(3600))
        let answer = parseJSONObject(PairOffer.answer(device: "Test Phone").trimmingCharacters(in: .newlines))
        XCTAssertEqual(answer?.bool("ok"), true)
        XCTAssertEqual(answer?.string("device"), "Test Phone")
    }

    func testBonjourAndTheMacsListMergeIntoOneEntryPerMindWheel() {
        let bonjour = MindWheelLink.nearby(service: "Studio", txt: ["v": "1", "fp": fp, "owner": "Sam", "pair": "open"], host: "192.168.1.5", port: 7878)
        let viaMac = MindWheelLink.fromNearby(jsonOf(("name", "Studio (Sam)"), ("hosts", ["100.64.0.2"]), ("fingerprint", fp), ("takesOthers", false)))
        let more = MindWheelLink.fromNearby(jsonOf(("name", "Attic"), ("hosts", ["100.64.0.3"]), ("fingerprint", other)))
        XCTAssertNil(MindWheelLink.nearby(service: "x", txt: [:], host: nil, port: nil))
        XCTAssertNil(MindWheelLink.fromNearby(jsonOf(("name", "No hosts"), ("fingerprint", other))))
        let all = MindWheelLink.merge([[bonjour!], [viaMac!, more!]])
        XCTAssertEqual(all.map(\.name), ["Studio", "Attic"])
        XCTAssertEqual(all[0].hosts, ["192.168.1.5", "100.64.0.2"])
        XCTAssertEqual(all[0].joining, "off")
        XCTAssertTrue(all[0].pairsWithoutCode)
    }

    func testFoundMindWheelsListTheActiveMacThenOwnThenJoinedThenNewOfferingFirst() {
        let a = MindWheelLink(name: "Zed", fingerprint: fp)
        let b = MindWheelLink(name: "Attic", fingerprint: other)
        let c = MindWheelLink(name: "Bench", fingerprint: String(repeating: "ef", count: 32))
        let d = MindWheelLink(name: "Cellar", fingerprint: String(repeating: "12", count: 32))
        let list = NearbyMindWheel.of([d, c, b, a], paired: [fp, other], active: fp.uppercased(), offering: [d.id])
        XCTAssertEqual(list.map(\.link.name), ["Zed", "Attic", "Cellar", "Bench"])
        XCTAssertEqual(list.map(\.kind), [.activeMac, .ownMac, .new, .new])
        XCTAssertTrue(list[2].offering)
    }

    func testInvitesAndTailnetComputers() {
        let link = MindWheelLink.parseInvite("mindwheel://join?v=1&hosts=100.64.0.2,192.168.1.5&port=7900&fp=\(fp)&invite=abc&name=Studio&owner=Sam")
        XCTAssertEqual(link?.hosts, ["100.64.0.2", "192.168.1.5"])
        XCTAssertEqual(link?.port, 7900)
        XCTAssertEqual(link?.invite, "abc")
        XCTAssertNil(MindWheelLink.parseInvite("kb://pair?x=1"))
        XCTAssertEqual(MindWheelLink.from(link!.json), link.map { var l = $0; l.joining = nil; l.pairing = nil; return l })

        let new = [TailnetComputer(name: "studio", hosts: ["100.64.0.2"])]
        let before = [TailnetComputer(name: "old-studio", hosts: ["100.64.0.2"]), TailnetComputer(name: "attic", hosts: ["100.64.0.3"])]
        XCTAssertEqual(TailnetComputer.remembered(new, before: before).map(\.name), ["studio", "attic"])
        XCTAssertNil(TailnetComputer.from(jsonOf(("name", "x"))))

        let store = PairingStore(secrets: MemorySecretStore(), plain: MemoryPlainStore())
        store.saveTailnet(new)
        XCTAssertEqual(store.loadTailnet(), new)
    }
}
