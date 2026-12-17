import MindWheelCore
import SwiftUI

/// Plan | Build in the top bar of every tab's root: a glass capsule whose indicator glides to the mode on a spring,
/// with a soft glow of its accent. The mode the user isn't in shows how much waits there as a tiny coral count, so
/// nothing is missed just because it sits in the other mode.
struct ModeSwitch: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.switchMode) private var switchMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var ns

    var body: some View {
        let mode = navigator.state.mode
        let others = TabBadges.otherMode(current: mode, structure: app.structure,
                                         extras: Dictionary(uniqueKeysWithValues: Mode.allCases.map { ($0, app.badgeExtras($0)) }))
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { m in
                let on = m == mode
                let n = others[m] ?? 0
                Button { switchMode(m) } label: {
                    HStack(spacing: 5) {
                        Text(m.title).font(Typeface.heading(15, relativeTo: .subheadline)).tracking(-0.1).lineLimit(1).fixedSize()
                        if n > 0 { AttentionBadge(count: n) }
                    }
                    .foregroundStyle(on ? Color.white : .secondary)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 32)
                    .background {
                        if on {
                            Capsule()
                                .fill(Brand.fill(m).gradient)
                                .shadow(color: Brand.accent(m).opacity(0.55), radius: 10)
                                .matchedGeometryEffect(id: "mode", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title + (n > 0 ? ", \(n) waiting for you" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(LinearGradient(colors: [Brand.accent(mode).opacity(0.4), Brand.hairline], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1) }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.8), value: mode)
    }
}

private struct ModeFillKey: EnvironmentKey {
    static let defaultValue: Color = Brand.tealFill
}

private struct SwitchModeKey: EnvironmentKey {
    static let defaultValue: (Mode) -> Void = { _ in }
}

extension EnvironmentValues {
    /// The mode's deep accent, for selected pills and other fills that carry white text.
    var modeFill: Color {
        get { self[ModeFillKey.self] }
        set { self[ModeFillKey.self] = newValue }
    }

    /// Switches between Plan and Build, through the screen on top's question when it asks first.
    var switchMode: (Mode) -> Void {
        get { self[SwitchModeKey.self] }
        set { self[SwitchModeKey.self] = newValue }
    }
}
