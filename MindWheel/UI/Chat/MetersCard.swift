import MindWheelCore
import SwiftUI

/// A ```meters block: each amount as a bar, with its label, the amount as written, and what it says beside it.
struct MetersCard: View {
    let meters: [Meter]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(meters.enumerated()), id: \.offset) { _, m in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Self.inline(m.label)).font(.subheadline.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(m.amount).font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Self.tint(m.fraction))
                            .fixedSize()
                    }
                    ProgressView(value: m.fraction)
                        .tint(Self.tint(m.fraction))
                    if let detail = m.detail {
                        Text(Self.inline(detail)).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Nearly all of it: the error colour, as a warning that the rest is small.
    static func tint(_ fraction: Double) -> Color { fraction >= 0.9 ? Brand.needsYou : Brand.accent }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// A slash command the user sent, marked as the skill or command it runs, before the rest of the message.
enum CommandMark {
    static func text(_ message: String) -> AttributedString {
        guard let c = SlashCommand.leading(message) else { return AttributedString(message) }
        var pill = AttributedString(c.command)
        pill.font = .body.monospaced().weight(.semibold)
        pill.foregroundColor = Brand.accent
        pill.backgroundColor = Brand.accent.opacity(0.16)
        return pill + AttributedString(c.rest)
    }
}
