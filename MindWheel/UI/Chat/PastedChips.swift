import MindWheelCore
import SwiftUI

/// Long pastes waiting above the message box, one chip each: tapping one shows its text, the cross takes it out.
/// They wrap whole, never scroll sideways.
struct PastedChips: View {
    @Binding var pastes: [PastedText]
    @State private var shown: PastedText?

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(pastes) { p in
                HStack(spacing: 2) {
                    Button { shown = p } label: {
                        Label(p.label, systemImage: "doc.on.clipboard")
                            .font(.caption.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("Shows the pasted text")
                    Button { pastes.removeAll { $0.id == p.id } } label: {
                        Image(systemName: "xmark").font(.caption2.weight(.semibold))
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Remove \(p.label)")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.accent)
                .padding(.trailing, 2)
                .background(Brand.accent.opacity(0.12), in: Capsule())
            }
        }
        .sheet(item: $shown) { PastedTextSheet(paste: $0) }
    }
}

private struct PastedTextSheet: View {
    @Environment(\.dismiss) private var dismiss
    let paste: PastedText

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(paste.text)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .navigationTitle(paste.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
