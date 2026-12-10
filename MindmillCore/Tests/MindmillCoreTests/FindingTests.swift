import XCTest
@testable import MindmillCore

final class FindingTests: XCTestCase {
    let fp = String(repeating: "ab", count: 32)
    let other = String(repeating: "cd", count: 32)
    let t0 = Date(timeIntervalSince1970: 0)

    func testTargetsAreNamesOrAddressesWithAnOptionalPort() {
        XCTAssertEqual(MindmillTarget.parse(" studio-mac ")?.host, "studio-mac")
        XCTAssertEqual(MindmillTarget.parse("studio-mac")?.port, 7878)
        XCTAssertEqual(MindmillTarget.parse("100.101.102.103:7900")?.port, 7900)
        XCTAssertEqual(MindmillTarget.parse("wss://studio-mac.tail.ts.net/")?.host, "studio-mac.tail.ts.net")
        XCTAssertEqual(MindmillTarget.parse("[fd7a:115c:a1e0::1]:7878")?.host, "fd7a:115c:a1e0::1")
        XCTAssertEqual(MindmillTarget.parse("fd7a:115c:a1e0::1")?.host, "fd7a:115c:a1e0::1")
        XCTAssertNil(MindmillTarget.parse(""))
        XCTAssertNil(MindmillTarget.parse("studio mac"))
        XCTAssertNil(MindmillTarget.parse("studio:99999"))
    }

    func testAProbedMindmillIsNamedByItsChallengeOrItsHost() {
        let named = MindmillTarget.link(fingerprint: fp, challenge: jsonOf(("name", "Studio"), ("owner", jsonOf(("name", "Sam"))),
                                                                          ("joining", false), ("pairing", "open")),
                                        host: "studio-mac.tail.ts.net", port: 7878)
        XCTAssertEqual(named.name, "Studio")
        XCTAssertEqual(named.owner, "Sam")
        XCTAssertFalse(named.takesOthers)
        XCTAssertTrue(named.pairsWithoutCode)
        XCTAssertEqual(MindmillTarget.link(fingerprint: fp, challenge: nil, host: "studio-mac.tail.ts.net", port: 7878).name, "studio-mac")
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
        let line = #"{"v":1,"kind":"mindmill.pair","name":"Studio","owner":"Sam","hosts":["100.64.0.2"],"port":7878,"fp":"\#(fp.uppercased())","expiresIn":120}"#
        let offer = PairOffer.parse(line, now: t0)
        XCTAssertEqual(offer?.link.name, "Studio")
        XCTAssertEqual(offer?.link.fingerprint, fp)
        XCTAssertEqual(offer?.link.pairsWithoutCode, false)
        XCTAssertEqual(offer?.expiresAt, t0.addingTimeInterval(120))
        XCTAssertEqual(offer?.live(t0.addingTimeInterval(119)), true)
        XCTAssertEqual(offer?.live(t0.addingTimeInterval(120)), false)
        XCTAssertNil(PairOffer.parse(#"{"kind":"mindmill.join","hosts":["100.64.0.2"],"port":7878,"fp":"\#(fp)"}"#))
        XCTAssertNil(PairOffer.parse(#"{"kind":"mindmill.pair","hosts":[],"port":7878,"fp":"\#(fp)"}"#))
        XCTAssertNil(PairOffer.parse("not json"))
        XCTAssertEqual(PairOffer.parse(#"{"kind":"mindmill.pair","hosts":["h"],"port":1,"fp":"\#(fp)","expiresIn":99999}"#, now: t0)?.expiresAt,
                       t0.addingTimeInterval(3600))
        let answer = parseJSONObject(PairOffer.answer(device: "Test Phone").trimmingCharacters(in: .newlines))
        XCTAssertEqual(answer?.bool("ok"), true)
        XCTAssertEqual(answer?.string("device"), "Test Phone")
    }

    func testBonjourAndTheMacsListMergeIntoOneEntryPerMindmill() {
        let bonjour = MindmillLink.nearby(service: "Studio", txt: ["v": "1", "fp": fp, "owner": "Sam", "pair": "open"], host: "192.168.1.5", port: 7878)
        let viaMac = MindmillLink.fromNearby(jsonOf(("name", "Studio (Sam)"), ("hosts", ["100.64.0.2"]), ("fingerprint", fp), ("takesOthers", false)))
        let more = MindmillLink.fromNearby(jsonOf(("name", "Attic"), ("hosts", ["100.64.0.3"]), ("fingerprint", other)))
        XCTAssertNil(MindmillLink.nearby(service: "x", txt: [:], host: nil, port: nil))
        XCTAssertNil(MindmillLink.fromNearby(jsonOf(("name", "No hosts"), ("fingerprint", other))))
        let all = MindmillLink.merge([[bonjour!], [viaMac!, more!]])
        XCTAssertEqual(all.map(\.name), ["Studio", "Attic"])
        XCTAssertEqual(all[0].hosts, ["192.168.1.5", "100.64.0.2"])
        XCTAssertEqual(all[0].joining, "off")
        XCTAssertTrue(all[0].pairsWithoutCode)
    }

    func testFoundMindmillsListTheActiveMacThenOwnThenJoinedThenNewOfferingFirst() {
        let a = MindmillLink(name: "Zed", fingerprint: fp)
        let b = MindmillLink(name: "Attic", fingerprint: other)
        let c = MindmillLink(name: "Bench", fingerprint: String(repeating: "ef", count: 32))
        let d = MindmillLink(name: "Cellar", fingerprint: String(repeating: "12", count: 32))
        let list = NearbyMindmill.of([d, c, b, a], paired: [fp, other], active: fp.uppercased(), offering: [d.id])
        XCTAssertEqual(list.map(\.link.name), ["Zed", "Attic", "Cellar", "Bench"])
        XCTAssertEqual(list.map(\.kind), [.activeMac, .ownMac, .new, .new])
        XCTAssertTrue(list[2].offering)
    }

    func testInvitesAndTailnetComputers() {
        let link = MindmillLink.parseInvite("mindmill://join?v=1&hosts=100.64.0.2,192.168.1.5&port=7900&fp=\(fp)&invite=abc&name=Studio&owner=Sam")
        XCTAssertEqual(link?.hosts, ["100.64.0.2", "192.168.1.5"])
        XCTAssertEqual(link?.port, 7900)
        XCTAssertEqual(link?.invite, "abc")
        XCTAssertNil(MindmillLink.parseInvite("kb://pair?x=1"))
        XCTAssertEqual(MindmillLink.from(link!.json), link.map { var l = $0; l.joining = nil; l.pairing = nil; return l })

        let new = [TailnetComputer(name: "studio", hosts: ["100.64.0.2"])]
        let before = [TailnetComputer(name: "old-studio", hosts: ["100.64.0.2"]), TailnetComputer(name: "attic", hosts: ["100.64.0.3"])]
        XCTAssertEqual(TailnetComputer.remembered(new, before: before).map(\.name), ["studio", "attic"])
        XCTAssertNil(TailnetComputer.from(jsonOf(("name", "x"))))

        let store = PairingStore(secrets: MemorySecretStore(), plain: MemoryPlainStore())
        store.saveTailnet(new)
        XCTAssertEqual(store.loadTailnet(), new)
    }
}
