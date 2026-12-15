import MindWheelCore
import SwiftUI

/// Where the session is in its work, in one quiet line at the top of the session: a dot per step, the step it is on,
/// and what it does now and next. A tap shows every step, another hides them. It changes in place and never adds to
/// the conversation.
struct SessionProgressLine: View {
    let progress: SessionProgress
    let busy: Bool
    @State private var open = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .center, spacing: 8) {
                            dots
                            Text(progress.headline)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: open ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        if let detail = progress.detail(busy: busy) {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(open ? "Hides the steps" : "Shows every step")
                if open { steps.transition(.opacity) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
        .background(Brand.accent.opacity(0.06))
        .animation(.easeInOut(duration: 0.25), value: progress)
    }

    private var dots: some View {
        HStack(spacing: 3) {
            ForEach(progress.steps.indices, id: \.self) { i in
                let state = progress.state(of: i)
                Capsule()
                    .fill(color(state))
                    .frame(width: state == .current ? 14 : 6, height: 6)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    private func color(_ state: SessionProgress.StepState) -> Color {
        switch state {
        case .done: return Brand.accent.opacity(0.5)
        case .current: return Brand.accent
        case .later: return Color.secondary.opacity(0.3)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(progress.steps.enumerated()), id: \.offset) { i, step in
                let state = progress.state(of: i)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: state == .done ? "checkmark.circle.fill" : state == .current ? "circle.inset.filled" : "circle")
                        .font(.caption)
                        .foregroundStyle(state == .later ? Color.secondary : Brand.accent)
                    Text(step)
                        .font(.subheadline)
                        .fontWeight(state == .current ? .medium : .regular)
                        .foregroundStyle(state == .current ? .primary : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(step + (state == .done ? ", done" : state == .current ? ", current step" : ""))
            }
        }
        .padding(.leading, 2)
    }
}
