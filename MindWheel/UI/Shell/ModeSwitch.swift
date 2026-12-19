import MindWheelCore
import SwiftUI

/// Plan | Build in the top bar of every tab's root: a glass capsule of two fixed-width halves whose indicator glides to
/// the mode on a spring, with a soft glow of its accent. The mode the user isn't in shows how much waits there as a
/// tiny coral count in its corner, so nothing is missed just because it sits in the other mode, and tapping never
/// changes the switch's size.
struct ModeSwitch: View {
    static let segment: CGFloat = 78
    /// Narrower on the smallest screens, so the bar's buttons keep their room.
    static func segment(_ width: CGFloat) -> CGFloat { width > 0 && width < 370 ? 66 : segment }
    static let height: CGFloat = 46

    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.switchMode) private var switchMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.screenWidth) private var screenWidth
    @Namespace private var ns

    var body: some View {
        let mode = navigator.state.mode
        let others = TabBadges.otherMode(current: mode, structure: app.structure,
                                         extras: Dictionary(uniqueKeysWithValues: Mode.allCases.map { ($0, app.badgeExtras($0)) }))
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { m in
                let on = m == mode
                let n = others[m] ?? 0
                Button { if !on { switchMode(m) } } label: {
                    Text(m.title).font(Typeface.heading(16, relativeTo: .subheadline)).tracking(-0.1).lineLimit(1)
                        .minimumScaleFactor(0.7)
                    .foregroundStyle(on ? Color.white : .secondary)
                    .frame(width: Self.segment(screenWidth), height: Self.height - 6)
                    .overlay(alignment: .topTrailing) {
                        if n > 0 { AttentionBadge(count: n).scaleEffect(0.85).offset(x: -4, y: 1) }
                    }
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
        .frame(width: Self.segment(screenWidth) * 2 + 6, height: Self.height)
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

private struct TreeModeKey: EnvironmentKey {
    static let defaultValue: Mode? = nil
}

private struct TreeShownKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// The mode whose tabs this view is in. Both modes stay built, so a screen asks this, not the navigator, which
    /// mode it belongs to.
    var treeMode: Mode? {
        get { self[TreeModeKey.self] }
        set { self[TreeModeKey.self] = newValue }
    }

    /// Whether this view's mode is the one on screen; the hidden mode holds back its reloads until it shows.
    var treeShown: Bool {
        get { self[TreeShownKey.self] }
        set { self[TreeShownKey.self] = newValue }
    }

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
