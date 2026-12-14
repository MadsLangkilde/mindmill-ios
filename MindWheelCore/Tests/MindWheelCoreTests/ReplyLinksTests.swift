import XCTest
@testable import MindWheelCore

final class ReplyLinksTests: XCTestCase {
    func testMarkdownLinksImagesAndBareUrlsAreFoundInOrderOnce() {
        let reply = """
        Here are the button graphics:

        ![Rounded](https://cdn.example.com/buttons/rounded.png)
        The [flat one](https://example.com/flat) is a page, and so is <https://claude.ai/public/artifacts/abc-123>.
        See https://example.com/demo.mp4, or (https://www.figma.com/design/KEY123/Button-Options?node-id=1-2).
        Again: [Rounded again](https://cdn.example.com/buttons/rounded.png)
        """
        XCTAssertEqual(ReplyLinks.of(reply).links, [
            ReplyLink("https://cdn.example.com/buttons/rounded.png", "Rounded", .image),
            ReplyLink("https://example.com/flat", "flat one", .page),
            ReplyLink("https://claude.ai/public/artifacts/abc-123", "claude.ai", .page),
            ReplyLink("https://example.com/demo.mp4", "demo.mp4", .video),
            ReplyLink("https://www.figma.com/design/KEY123/Button-Options?node-id=1-2", "Button Options", .page),
        ])
    }

    func testABareUrlTakesTheLabelBeforeIt() {
        let reply = """
        1. **Rounded**: https://example.com/a.png
        - Flat — https://example.com/b.webp
        - `Outline` https://example.com/c.gif
        Look at https://example.com/d.jpg.
        """
        XCTAssertEqual(ReplyLinks.of(reply).links.map(\.title), ["Rounded", "Flat", "Outline", "d.jpg"])
    }

    func testUrlsLoseThePunctuationAroundThem() {
        XCTAssertEqual(ReplyLinks.cleanUrl("https://example.com/a)."), "https://example.com/a")
        XCTAssertEqual(ReplyLinks.cleanUrl("https://en.wikipedia.org/wiki/Foo_(bar)"), "https://en.wikipedia.org/wiki/Foo_(bar)")
        XCTAssertEqual(ReplyLinks.cleanUrl("https://example.com/x**"), "https://example.com/x")
        XCTAssertEqual(ReplyLinks.of("(see https://example.com/q?a=1)").links.map(\.url), ["https://example.com/q?a=1"])
    }

    func testKindsComeFromTheExtensionMarkdownImagesAndPictureHosts() {
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/a/B.JPEG?size=2"), .image)
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/logo.svg#frag"), .image)
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/clip.webm"), .video)
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/page"), .page)
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/render?id=4", image: true), .image)
        XCTAssertEqual(ReplyLinks.kind("https://x.dev/clip.mp4", image: true), .video)
        XCTAssertEqual(ReplyLinks.kind("https://i.imgur.com/AbCd"), .image)
        XCTAssertEqual(ReplyLinks.kind("https://github.com/user-attachments/assets/0b1c-22"), .image)
        XCTAssertEqual(ReplyLinks.kind("https://github.com/acme/app/pull/3"), .page)
        XCTAssertEqual(ReplyLinks.of("![](https://x.dev/render?id=4)").links.first?.kind, .image)
    }

    func testTitlesFallBackToTheFileOrTheSite() {
        XCTAssertEqual(ReplyLinks.fallbackTitle("https://x.dev/img/rounded%20button.png"), "rounded button.png")
        XCTAssertEqual(ReplyLinks.fallbackTitle("https://www.x.dev/some/page"), "x.dev")
        XCTAssertEqual(ReplyLinks.fallbackTitle("https://x.dev"), "x.dev")
        XCTAssertEqual(ReplyLinks.fallbackTitle("https://www.figma.com/file/K/Button-Options"), "Button Options")
    }

    func testMacFilesAreListedButOnlyThoseWorthPreviewing() {
        let reply = """
        I saved them:
        - Rounded: /Users/me/project/out/rounded.png
        - `~/Desktop/flat button.html`
        - file:///tmp/glow.svg.
        The code is in /Users/me/project/src/Button.kt and [the mock](/Users/me/mock.html).
        ```
        /Users/me/project/out/outline.webp
        ```
        ```kotlin
        val path = "/Users/me/ignored.png"
        ```
        """
        let set = ReplyLinks.of(reply)
        XCTAssertEqual(set.files, [
            MacFile("/Users/me/project/out/rounded.png", "rounded.png", "Rounded"),
            MacFile("~/Desktop/flat button.html", "flat button.html"),
            MacFile("/tmp/glow.svg", "glow.svg"),
            MacFile("/Users/me/mock.html", "mock.html", "the mock"),
            MacFile("/Users/me/project/out/outline.webp", "outline.webp"),
        ])
        XCTAssertTrue(set.links.isEmpty)
    }

    func testAPreviewsBlockGivesLinksAndFilesWithTheirTitles() {
        let set = ReplyLinks.of("```previews\nGlow | https://x.dev/glow.png\nPlain | /Users/me/plain.txt\n- /Users/me/b.html\n```")
        XCTAssertEqual(set.links, [ReplyLink("https://x.dev/glow.png", "Glow", .image)])
        XCTAssertEqual(set.files, [MacFile("/Users/me/plain.txt", "plain.txt", "Plain"), MacFile("/Users/me/b.html", "b.html")])
    }

    func testChoicesBlocksAndCodeAreNotLinks() {
        XCTAssertTrue(ReplyLinks.of("```choices\nhttps://x.dev/a.png\nOther\n```\n```swift\nlet u = URL(string: \"https://x.dev/b.png\")\n```").isEmpty)
    }

    func testSlidesFindTheOptionTheyShow() {
        let options = [ChoiceOption(label: "Rounded corners", recommended: true), ChoiceOption(label: "Flat"), ChoiceOption(label: "Red")]
        XCTAssertEqual(ReplyLinks.optionFor("Rounded", "https://x.dev/1.png", options)?.label, "Rounded corners")
        XCTAssertEqual(ReplyLinks.optionFor("x.dev", "https://x.dev/buttons/FLAT.png", options)?.label, "Flat")
        XCTAssertEqual(ReplyLinks.optionFor("The flat button", nil, options)?.label, "Flat")
        XCTAssertNil(ReplyLinks.optionFor("Redesign", "https://x.dev/redesign", options), "whole words only")
        XCTAssertNil(ReplyLinks.optionFor("Glossy", "https://x.dev/glossy.png", options))
        let close = [ChoiceOption(label: "Blue"), ChoiceOption(label: "Blue outline")]
        XCTAssertEqual(ReplyLinks.optionFor("blue-outline", nil, close)?.label, "Blue outline", "the option it is beats one it contains")
        XCTAssertEqual(ReplyLinks.optionFor(MacFile("/Users/me/flat.png", "flat.png"), options)?.label, "Flat")
    }

    func testTheOptionsAreTheTrailingChoicesOrElseTheLastOnes() {
        XCTAssertEqual(ReplyLinks.choicesOf("Pick:\n```choices\nA\nB\n```")?.options.map(\.label), ["A", "B"])
        XCTAssertEqual(ReplyLinks.choicesOf("```choices\nA\nB\n```\n\n# Then more\n- a list")?.options.map(\.label), ["A", "B"])
        XCTAssertNil(ReplyLinks.trailingChoices("```choices\nA\nB\n```\n\n# Then more\n- a list"))
        XCTAssertNil(ReplyLinks.choicesOf("No options here."))
    }

    func testChoosingSendsTheOptionOrTheStrategyAsTheMacWordsIt() {
        let plain = ReplyLinks.choicesOf("```choices\nFlat (Recommended)\nRounded\n```")!
        XCTAssertEqual(plain.options.first, ChoiceOption(label: "Flat", recommended: true))
        XCTAssertEqual(plain.answer([plain.options[1]]), "Rounded")
        let strategy = ReplyLinks.choicesOf("```strategy\ntdd\nNo strategy\n```")!
        XCTAssertEqual(strategy.answer([strategy.options[0]]), "Use the “tdd” strategy (tdd).")
        XCTAssertEqual(strategy.answer([strategy.options[1]]), "No strategy.")
    }

    func testOnlyTheLastWaitingReplyCanBeAnswered() {
        let ask = "Which?\n```choices\nA\nB\n```"
        let roles = ["user", "assistant", "tool"]
        let texts = ["Hi", ask, "Read\tx"]
        XCTAssertTrue(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: false, leftBehind: false))
        XCTAssertFalse(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: true, leftBehind: false))
        XCTAssertFalse(ReplyLinks.answerable(roles: roles, texts: texts, at: 1, busy: false, leftBehind: true))
        XCTAssertFalse(ReplyLinks.answerable(roles: roles + ["user"], texts: texts + ["B"], at: 1, busy: false, leftBehind: false))
    }

    func testTheMacsPreviewsWinOverwhatTheReplyLinks() {
        let reply = "Two looks:\n- **Flat**: https://example.com/flat.png\n- Glossy — /Users/me/glossy.png\n```choices\nFlat\nGlossy\n```"
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: reply), .links(
            links: [ReplyLink("https://example.com/flat.png", "Flat", .image)],
            files: [MacFile("/Users/me/glossy.png", "glossy.png", "Glossy")], macTooOld: false))
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: reply, previewsId: "pv1", titles: ["Flat"]), .slideshow(id: "pv1", titles: ["Flat"]))
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: "Plain text", previewsId: "pv1", titles: ["A", " "]), .slideshow(id: "pv1", titles: ["A"]))
    }

    func testAPreviewsBlockWithoutTheMacsPreviewsSaysTheMacNeedsUpdating() {
        let old = "Which look?\n\n```previews\nOption A | /abs/a.png\n- /abs/b.html\n```\n```choices\nOption A\nOption B\n```"
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: old),
                       .links(links: [], files: [MacFile("/abs/a.png", "a.png", "Option A"), MacFile("/abs/b.html", "b.html")], macTooOld: true))
        XCTAssertEqual(ReplyLinks.previewBlocks(old), ["Option A", "b.html"])
        XCTAssertEqual(ReplyPreviews.of(role: "assistant", text: "```preview\nIcon | /x/icon.svg\n```"),
                       .links(links: [], files: [MacFile("/x/icon.svg", "icon.svg", "Icon")], macTooOld: true))
    }

    func testNothingShowsForRepliesWithoutPreviewsOrForOtherRoles() {
        XCTAssertNil(ReplyPreviews.of(role: "assistant", text: "Pick:\n```choices\nA\nB\n```"))
        XCTAssertNil(ReplyPreviews.of(role: "assistant", text: "```previews\n\n```"))
        XCTAssertNil(ReplyPreviews.of(role: "assistant", text: "```kotlin\nval previews = 1\n```"))
        XCTAssertNil(ReplyPreviews.of(role: "user", text: "```previews\nA | /a.png\n```"))
        XCTAssertNil(ReplyPreviews.of(role: "error", text: "x", previewsId: "pv", titles: ["A"]))
    }
}

final class LinkOpeningTests: XCTestCase {
    func testWhereLinksOpenIsRememberedAndAskIsTheDefault() {
        XCTAssertEqual(OpenLinks.of(nil), .ask)
        XCTAssertEqual(OpenLinks.of("nonsense"), .ask)
        XCTAssertEqual(OpenLinks.of("browser"), .browser)
        XCTAssertEqual(AppSettings().linkOpening, "ask")
        var saved = AppSettings()
        saved.linkOpening = OpenLinks.app.rawValue
        XCTAssertEqual(AppSettings.from(saved.json), saved)
        XCTAssertEqual(AppSettings.from(nil).linkOpening, "ask")
    }

    func testPicturesAreToldByTheirBytesNotTheTypeTheSiteClaims() {
        func bytes(_ b: [UInt8]) -> Data { Data(b + [UInt8](repeating: 0, count: 32 - b.count)) }
        XCTAssertEqual(Sniffed.of(bytes([0x89, 0x50, 0x4E, 0x47]), contentType: "text/plain"), .png)
        XCTAssertEqual(Sniffed.of(bytes([0xFF, 0xD8, 0xFF, 0xE0]), contentType: "application/octet-stream"), .jpeg)
        XCTAssertEqual(Sniffed.of(Data("GIF89a....".utf8)), .gif)
        XCTAssertEqual(Sniffed.of(Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBPVP8 ".utf8)), .webp)
        XCTAssertEqual(Sniffed.of(Data("<?xml version=\"1.0\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8), contentType: "text/plain"), .svg)
        XCTAssertEqual(Sniffed.of(Data("\u{FEFF}  <svg viewBox=\"0 0 1 1\"></svg>".utf8)), .svg)
        XCTAssertEqual(Sniffed.of(Data("<!DOCTYPE html><html><head><title>x</title></head></html>".utf8), contentType: "image/png"), .html)
        XCTAssertEqual(Sniffed.of(Data("\n<html lang=en><body><svg></svg></body></html>".utf8)), .html)
        XCTAssertEqual(Sniffed.of(Data("just text".utf8)), .unknown)
        XCTAssertTrue(Sniffed.webp.isRaster)
        XCTAssertFalse(Sniffed.svg.isRaster)
    }

    func testPictureLinksToPagesAboutAFileGoToTheFile() {
        XCTAssertEqual(ReplyLinks.directUrl("https://github.com/acme/app/blob/main/art/button%20a.png"),
                       "https://raw.githubusercontent.com/acme/app/main/art/button%20a.png")
        XCTAssertEqual(ReplyLinks.directUrl("https://www.dropbox.com/s/k/b.png?dl=0"), "https://www.dropbox.com/s/k/b.png?raw=1")
        XCTAssertEqual(ReplyLinks.directUrl("https://drive.google.com/file/d/ID9/view?usp=sharing"), "https://drive.google.com/uc?export=view&id=ID9")
        XCTAssertEqual(ReplyLinks.directUrl("https://github.com/acme/app/pull/3"), "https://github.com/acme/app/pull/3")
        XCTAssertEqual(ReplyLinks.directUrl("https://x.dev/a.png"), "https://x.dev/a.png")
    }

    func testViewportsThatForbidZoomAreSpotted() {
        XCTAssertTrue(WebZoom.blocksZoom("width=device-width, initial-scale=1, user-scalable=no"))
        XCTAssertTrue(WebZoom.blocksZoom("width=device-width,maximum-scale=1"))
        XCTAssertTrue(WebZoom.blocksZoom("width=device-width, maximum-scale=1.0, initial-scale=1"))
        XCTAssertTrue(WebZoom.blocksZoom("maximum-scale=0.5"))
        XCTAssertTrue(WebZoom.blocksZoom("user-scalable=0"))
        XCTAssertFalse(WebZoom.blocksZoom("width=device-width, initial-scale=1"))
        XCTAssertFalse(WebZoom.blocksZoom("width=device-width, maximum-scale=10, user-scalable=yes"))
        XCTAssertFalse(WebZoom.blocksZoom(WebZoom.viewport))
        XCTAssertTrue(WebZoom.script.contains("user-scalable\\\\s*=\\\\s*(no|0)"), "the page script carries the same rule")
    }

    func testVideosAndPicturesGetAPageThatFitsTheSlide() {
        XCTAssertTrue(WebZoom.videoPage("https://x.dev/a.mp4?x=1&y=\"2\"").contains("src=\"https://x.dev/a.mp4?x=1&amp;y=&quot;2&quot;\""))
        XCTAssertTrue(WebZoom.picturePage("https://x.dev/a.svg").contains("<img src=\"https://x.dev/a.svg\""))
    }
}
