import Foundation
import Testing
@testable import MindWheelCore

struct MetersAndCommandsTests {
    @Test func metersBecomeBars() {
        let parts = ReplyParts.parse("Your usage:\n\n```meters\nSession | 27% | resets 8pm\nWeek | 98%\nTokens | 32.5k / 1m\nNo amount | soon\n```\nDone.")
        #expect(parts.count == 3)
        guard case .meters(let m) = parts[1] else { Issue.record("no meters: \(parts)"); return }
        #expect(m.map(\.label) == ["Session", "Week", "Tokens"])
        #expect(m[0].fraction == 0.27)
        #expect(m[0].detail == "resets 8pm")
        #expect(m[1].detail == nil)
        #expect(m[2].fraction == 0.0325)
        #expect(Meter.fraction(of: "140%") == 1)
    }

    @Test func aLeadingCommandIsFoundButNotAPath() {
        #expect(SlashCommand.leading("/usage")?.command == "/usage")
        #expect(SlashCommand.leading("/mindwheel:calendar now")?.rest == " now")
        #expect(SlashCommand.leading("/Users/me/file.txt is broken") == nil)
        #expect(SlashCommand.leading("hello /usage") == nil)
    }

    @Test func slashMatchesFindWordsLettersInOrderAndDescriptions() {
        let skills = [SkillInfo(name: "code-review", command: "/code-review", description: "Review the diff", source: "command"),
                      SkillInfo(name: "compact", command: "/compact", description: "Free up context", source: "command"),
                      SkillInfo(name: "context", command: "/context", description: "Show context usage", source: "command")]
        #expect(SlashSkills.matches(skills, "rev").map(\.command) == ["/code-review"])
        #expect(SlashSkills.matches(skills, "cmpt").map(\.command) == ["/compact"])
        #expect(SlashSkills.matches(skills, "usage").map(\.command) == ["/context"])
    }

    @Test func skillsCarryTheirArguments() {
        let list = SkillInfo.list(parseJSONObject(#"{"skills":[{"name":"fast","command":"/fast","source":"command","argumentHint":"[on|off]"}]}"#))
        #expect(list.first?.argumentHint == "[on|off]")
    }
}
