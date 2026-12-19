import Foundation
import Testing
@testable import MindWheelCore

struct PastedTextTests {
    let long = (1...12).map { "line \($0)" }.joined(separator: "\n")

    @Test func longPastesBecomeTokens() {
        #expect(PastedText.isLong(long))
        #expect(!PastedText.isLong("a short\nanswer"))
        #expect(PastedText.isLong(String(repeating: "x", count: 900)))
        #expect(PastedText(long).label == "Pasted text · 12 lines")
        #expect(PastedText("one\n").label == "Pasted text · 1 line")
        #expect(PastedText(long, number: 2).token == "[Pasted text #2 · 12 lines]")
        let first = PastedText.next(long, after: [])
        #expect(first.number == 1 && PastedText.next(long, after: [first, PastedText(long, number: 4)]).number == 5)
    }

    @Test func theBlockFormatIsExact() {
        let p = PastedText("a\nb\n", number: 1)
        #expect(p.block == "<pasted-text lines=\"2\">\na\nb\n</pasted-text>")
        let sent = PastedText.message(withTokens: "Look at \(p.token) please", pastes: [p])
        #expect(sent == "Look at\n<pasted-text lines=\"2\">\na\nb\n</pasted-text>\nplease")
        #expect(PastedText.message(withTokens: "Before\n\(p.token)\nAfter", pastes: [p])
            == "Before\n<pasted-text lines=\"2\">\na\nb\n</pasted-text>\nAfter")
    }

    @Test func aMessageRoundTripsToItsSegments() {
        let p = PastedText(long, number: 1)
        let sent = PastedText.message(withTokens: "Look at this:\n\(p.token)\nWhat is wrong?", pastes: [p])
        #expect(PastedText.segments(of: sent) == [.text("Look at this:"), .paste(text: long, lines: 12), .text("What is wrong?")])
        #expect(PastedText.segments(of: PastedText.message(withTokens: p.token, pastes: [p])) == [.paste(text: long, lines: 12)])
        #expect(PastedText.segments(of: "Just words") == [.text("Just words")])
        #expect(!PastedText.hasBlocks("Just words") && PastedText.hasBlocks(sent))
        #expect(PastedText.plain(sent) == "Look at this:\n[Pasted text · 12 lines]\nWhat is wrong?")
    }

    @Test func severalPastesKeepTheirPlaces() {
        let a = PastedText(long, number: 1)
        let b = PastedText.next("x\ny\nz\n1\n2\n3\n4\n5", after: [a])
        let sent = PastedText.message(withTokens: "\(a.token) then \(b.token) end", pastes: [a, b])
        #expect(PastedText.segments(of: sent) == [.paste(text: long, lines: 12), .text("then"),
                                                  .paste(text: "x\ny\nz\n1\n2\n3\n4\n5", lines: 8), .text("end")])
    }

    @Test func aClosingTagInsideIsEscaped() {
        let tricky = "<pasted-text lines=\"1\">\nfake\n</pasted-text>\nmore"
        let p = PastedText(tricky, number: 1)
        #expect(p.block.contains("<\\/pasted-text>\nmore\n</pasted-text>"))
        #expect(PastedText.segments(of: PastedText.message(withTokens: p.token, pastes: [p])) == [.paste(text: tricky, lines: 4)])
    }

    @Test func aDeletedTokenDropsItsPaste() {
        let a = PastedText(long, number: 1), b = PastedText(long, number: 2)
        let typed = "Only \(b.token)"
        #expect(PastedText.kept([a, b], in: typed) == [b])
        let sent = PastedText.message(withTokens: typed, pastes: [a, b])
        #expect(PastedText.segments(of: sent) == [.text("Only"), .paste(text: long, lines: 12)])
        #expect(!sent.contains("[Pasted text"))
    }

    @Test func aSentMessageComesBackAsTokens() {
        let p = PastedText(long, number: 1)
        let sent = PastedText.message(withTokens: "See \(p.token) now", pastes: [p])
        let back = PastedText.editable(sent, after: [PastedText(long, number: 3)])
        #expect(back.text == "See\n[Pasted text #4 · 12 lines]\nnow")
        #expect(back.pastes.map(\.text) == [long] && back.pastes.map(\.number) == [4])
        #expect(PastedText.message(withTokens: back.text, pastes: back.pastes) == PastedText.message(withTokens: "See\n" + back.pastes[0].token + "\nnow", pastes: back.pastes))
    }

    @Test func anUnclosedBlockIsJustText() {
        let broken = "<pasted-text lines=\"3\">\na\nb"
        #expect(PastedText.segments(of: broken) == [.text(broken)])
    }

    @Test func aLongInsertIsTakenOutOfTheBox() throws {
        let r = try #require(PastedText.takeLongInsert(old: "Hi ", new: "Hi " + long))
        #expect(r.kept == "Hi " && r.pasted == long)
        let mid = try #require(PastedText.takeLongInsert(old: "ab", new: "a" + long + "b"))
        #expect(mid.kept == "ab" && mid.pasted == long)
        #expect(PastedText.takeLongInsert(old: "Hi", new: "Hi there") == nil)
        #expect(PastedText.takeLongInsert(old: "abc", new: "x" + long) == nil)
    }

    @Test func aPasteBecomesATokenWhereItLanded() {
        let earlier = PastedText(long, number: 1)
        let made = PastedText.tokenize(old: "before  after", new: "before " + long + " after", after: [earlier])
        #expect(made?.paste.number == 2)
        #expect(made?.text == "before [Pasted text #2 · 12 lines] after")
        #expect(made?.paste.text == long)
        #expect(PastedText.tokenize(old: "a", new: "ab", after: []) == nil)
        let sent = PastedText.message(withTokens: made!.text, pastes: [made!.paste])
        #expect(sent == "before\n" + made!.paste.block + "\nafter")
    }

    @Test func backspaceIntoATokenTakesTheWholeToken() {
        let p = PastedText(long, number: 1)
        let box = "see " + p.token + " please"
        let backspaced = "see " + String(p.token.dropLast()) + " please"
        #expect(PastedText.wholeTokens(old: box, new: backspaced, pastes: [p]) == "see  please")
        #expect(PastedText.kept([p], in: "see  please").isEmpty)
        #expect(PastedText.wholeTokens(old: box, new: "see " + p.token + " pleas", pastes: [p]) == nil, "an edit beside it leaves it")
        #expect(PastedText.wholeTokens(old: box, new: "see  please", pastes: [p]) == nil, "the whole token already went")
    }

    @Test func spacesBesideATokenGoAndTextIsTrimmedAtTheBlock() {
        let p = PastedText("a\nb", number: 1)
        let sent = PastedText.message(withTokens: "Why does \t" + p.token + "  fail?", pastes: [p])
        #expect(sent == "Why does\n" + p.block + "\nfail?")
        let padded = "Why does  \n\n" + p.block + "\n\n  fail?  "
        #expect(PastedText.segments(of: padded) == [.text("Why does"), .paste(text: "a\nb", lines: 2), .text("fail?")])
    }
}
