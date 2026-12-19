import MindWheelCore
import SwiftUI
import UIKit

/// MindWheel's palette: the mark's teal on warm cream, a light teal on the night of dark mode; Build in violet on
/// graphite. Coral is only the small count badge; what needs you is the mode's accent, green-teal what runs, green what's done, a quiet
/// slate what is held up but not by you (a usage limit, code not in main yet). No amber or orange anywhere; the same
/// roles as the Android app's `Theme.kt`.
enum Brand {
    /// The brand teal for text, symbols and tints: deep in light mode, light in dark mode (as `AccentColor`).
    static let teal = dynamic(light: UIColor(red: 0x0B / 255, green: 0x4F / 255, blue: 0x5C / 255, alpha: 1),
                               dark: UIColor(red: 0x19 / 255, green: 0xA7 / 255, blue: 0xB8 / 255, alpha: 1))
    /// The deep teal in both modes, for fills that carry white text.
    static let tealFill = Color(red: 0x0B / 255, green: 0x4F / 255, blue: 0x5C / 255)
    /// The mark's spark.
    static let spark = dynamic(light: UIColor(red: 0xE8 / 255, green: 0x61 / 255, blue: 0x3C / 255, alpha: 1),
                                dark: UIColor(red: 0xFF / 255, green: 0x8A / 255, blue: 0x65 / 255, alpha: 1))
    static let sparkOnTeal = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x65 / 255)
    static let accent = teal
    /// Build's accent: violet beside Plan's teal, readable as text on the off-white and on graphite.
    static let build = dynamic(light: UIColor(red: 0x6D / 255, green: 0x28 / 255, blue: 0xD9 / 255, alpha: 1),
                                dark: UIColor(red: 0xA7 / 255, green: 0x8B / 255, blue: 0xFA / 255, alpha: 1))
    /// The deep violet in both modes, for fills that carry white text.
    static let buildFill = Color(red: 0x6D / 255, green: 0x28 / 255, blue: 0xD9 / 255)

    /// Each mode's accent: the switch, the selected tab, primary buttons.
    static func accent(_ mode: Mode) -> Color { mode == .plan ? accent : build }
    static func fill(_ mode: Mode) -> Color { mode == .plan ? tealFill : buildFill }

    /// Ink in dark mode, a soft off-white in light mode; each mode's accent glows faintly from the top (`ModeBackdrop`).
    static let background = dynamic(light: UIColor(red: 0xF6 / 255, green: 0xF7 / 255, blue: 0xF8 / 255, alpha: 1),
                                     dark: UIColor(red: 0x0B / 255, green: 0x0F / 255, blue: 0x12 / 255, alpha: 1))
    static let card = dynamic(light: UIColor(red: 1, green: 1, blue: 1, alpha: 0.72),
                               dark: UIColor(red: 0x16 / 255, green: 0x1C / 255, blue: 0x21 / 255, alpha: 0.72))
    /// What glass is washed with over its blur: frosted white on light, smoky graphite on dark.
    static let glassTint = dynamic(light: UIColor(white: 1, alpha: 0.42), dark: UIColor(red: 0x1A / 255, green: 0x20 / 255, blue: 0x26 / 255, alpha: 0.46))
    /// Hairlines and separators.
    static let hairline = dynamic(light: UIColor(white: 0, alpha: 0.08), dark: UIColor(white: 1, alpha: 0.08))
    /// The coral spark: only the small count badge. Not a general colour.
    static let urgent = spark
    /// What waits for the user (questions, refusals, a lane that needs you): the mode's accent, violet in Build and
    /// teal in Plan, as each tree tints itself. Never coral: that is only the count badge.
    static let attention = Color.accentColor
    /// Something went wrong (a failed build, an error line): a red in light mode, a rose in dark mode, so it never
    /// reads as coral or orange.
    static let error = dynamic(light: UIColor(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255, alpha: 1),
                                dark: UIColor(red: 0xFB / 255, green: 0x71 / 255, blue: 0x85 / 255, alpha: 1))
    static let running = dynamic(light: UIColor(red: 0x1F / 255, green: 0x6A / 255, blue: 0x5B / 255, alpha: 1),
                                  dark: UIColor(red: 0x8F / 255, green: 0xD6 / 255, blue: 0xC0 / 255, alpha: 1))
    static let done = dynamic(light: UIColor(red: 0x2E / 255, green: 0x6B / 255, blue: 0x30 / 255, alpha: 1),
                               dark: UIColor(red: 0x9C / 255, green: 0xD6 / 255, blue: 0x9A / 255, alpha: 1))
    static let heroText = Color.white
    /// Slate: held up, but not by you. Neutral on purpose: nothing for the user to do.
    static let waiting = dynamic(light: UIColor(red: 0x4B / 255, green: 0x55 / 255, blue: 0x63 / 255, alpha: 1),
                                  dark: UIColor(red: 0xAE / 255, green: 0xB8 / 255, blue: 0xC4 / 255, alpha: 1))
    static let waitingContainer = dynamic(light: UIColor(red: 0xE6 / 255, green: 0xE9 / 255, blue: 0xEE / 255, alpha: 1),
                                           dark: UIColor(red: 0x26 / 255, green: 0x2D / 255, blue: 0x35 / 255, alpha: 1))
    static let onWaitingContainer = dynamic(light: UIColor(red: 0x27 / 255, green: 0x2E / 255, blue: 0x37 / 255, alpha: 1),
                                             dark: UIColor(red: 0xDD / 255, green: 0xE3 / 255, blue: 0xEA / 255, alpha: 1))

    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// What a row's status chip says about it.
enum ItemStatus {
    case needsYou, running, done, idle, waiting

    var color: Color {
        switch self {
        case .waiting: return Brand.waiting
        case .needsYou: return Brand.error
        case .running: return Brand.running
        case .done: return Brand.done
        case .idle: return .secondary
        }
    }
}

/// How many things in a place wait for the user: the coral spark with the count, white and bold, 99+ at most. Nothing
/// when none.
struct AttentionBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(TabBadges.text(count))
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5)
                .frame(minWidth: 16, minHeight: 16)
                .background(Brand.urgent, in: Capsule())
                .shadow(color: Brand.urgent.opacity(0.55), radius: 4)
                .accessibilityLabel("\(TabBadges.text(count)) waiting for you")
        }
    }
}

/// The MindWheel mark (`branding/logo/svg/mindwheel-mark.svg`): a wheel of seven spokes, four ending in a node, one
/// of them the coral spark. Drawn from the SVG's 200-unit grid, cropped to the rim.
struct BrandMark: View {
    var size: CGFloat = 28
    var wheel: Color = Brand.teal
    var spark: Color = Brand.spark

    private static let spokes: [(CGPoint, CGFloat)] = [
        (CGPoint(x: 100, y: 30), 0), (CGPoint(x: 137.30, y: 69.79), 8), (CGPoint(x: 168.21, y: 115.75), 0),
        (CGPoint(x: 118.41, y: 137.75), 8), (CGPoint(x: 69.31, y: 162.92), 0), (CGPoint(x: 47.38, y: 112.15), 8),
        (CGPoint(x: 64.25, y: 71.05), 0),
    ]
    private static let sparkAt = CGPoint(x: 64.25, y: 71.05)

    var body: some View {
        Canvas { ctx, canvas in
            let unit = canvas.width / 160
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - 20) * unit, y: (p.y - 20) * unit) }
            func dot(_ p: CGPoint, _ r: CGFloat) -> Path {
                let c = at(p)
                return Path(ellipseIn: CGRect(x: c.x - r * unit, y: c.y - r * unit, width: 2 * r * unit, height: 2 * r * unit))
            }
            let hub = CGPoint(x: 100, y: 100)
            var lines = dot(hub, 74)
            for (end, _) in Self.spokes {
                lines.move(to: at(hub))
                lines.addLine(to: at(end))
            }
            ctx.stroke(lines, with: .color(wheel), style: StrokeStyle(lineWidth: 6 * unit, lineCap: .round))
            for (end, r) in Self.spokes where r > 0 { ctx.fill(dot(end, r), with: .color(wheel)) }
            ctx.fill(dot(hub, 13), with: .color(wheel))
            ctx.fill(dot(Self.sparkAt, 9), with: .color(spark))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: The look

/// Space Grotesk, the brand's heading face (SIL OFL, bundled in medium and semibold): screen titles, tile numbers and
/// the mode switch. Body text stays the system font.
enum Typeface {
    static func heading(_ size: CGFloat, semibold: Bool = true, relativeTo style: Font.TextStyle = .headline) -> Font {
        .custom(semibold ? "SpaceGrotesk-SemiBold" : "SpaceGrotesk-Medium", size: size, relativeTo: style)
    }

    /// A tile's big number, in the system face with even digits: Space Grotesk's one has a hook (in every one of its
    /// stylistic sets) that reads as an "ɩ", and both phones show a plain 1.
    static func number(_ size: CGFloat) -> Font {
        Font(UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: size, weight: .medium))).monospacedDigit()
    }

    /// Navigation titles in Space Grotesk, a little tighter.
    static func styleBars() {
        let nav = UINavigationBar.appearance()
        if let f = UIFont(name: "SpaceGrotesk-SemiBold", size: 17) {
            nav.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: f), .kern: -0.2]
        }
        if let f = UIFont(name: "SpaceGrotesk-SemiBold", size: 32) {
            nav.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: f), .kern: -0.6]
        }
    }
}

/// Ink (or off-white) with soft glows of the mode's accent and a companion hue, for the glass above to blur.
struct ModeBackdrop: View {
    let mode: Mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let second = mode == .plan ? Color(red: 0.36, green: 0.55, blue: 0.95) : Color(red: 0.85, green: 0.35, blue: 0.75)
        ZStack {
            Brand.background
            GeometryReader { g in
                let w = max(g.size.width, 320)
                ZStack {
                    RadialGradient(colors: [Brand.accent(mode).opacity(dark ? 0.22 : 0.14), .clear],
                                   center: UnitPoint(x: 0.15, y: -0.02), startRadius: 0, endRadius: w * 0.95)
                    RadialGradient(colors: [second.opacity(dark ? 0.12 : 0.09), .clear],
                                   center: UnitPoint(x: 1.0, y: 0.38), startRadius: 0, endRadius: w * 0.8)
                    RadialGradient(colors: [Brand.accent(mode).opacity(dark ? 0.10 : 0.07), .clear],
                                   center: UnitPoint(x: 0.0, y: 0.85), startRadius: 0, endRadius: w * 0.75)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: mode)
    }
}

/// One corner radius scale for the whole app.
enum Radius {
    static let tile: CGFloat = 28
    static let card: CGFloat = 20
    static let chip: CGFloat = 14
}

/// Whether Liquid Glass is used (iOS 26 and later). Debug builds can show the iOS 18–25 look with
/// `MINDWHEEL_GLASS=classic`.
enum LiquidGlass {
    static let on: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["MINDWHEEL_GLASS"] == "classic" { return false }
        #endif
        if #available(iOS 26, *) { return true }
        return false
    }()
}

/// The glass every surface shares: a real blur of what is beneath, a light tint (frosted white on light, smoky
/// graphite on dark), a 1 pt highlight along the top edge and a soft shadow. Tinted glass washes it with a colour;
/// solid is that colour, deep, with light content.
struct Glass: ViewModifier {
    var radius: CGFloat = Radius.card
    var tint: Color = Brand.accent
    var fill: TileFill = .glass
    var glow = false
    var shadow = true
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .environment(\.colorScheme, fill == .solid ? .dark : scheme)
            .background {
                ZStack {
                    switch fill {
                    case .solid:
                        shape.fill(LinearGradient(colors: [tint.opacity(0.98), tint.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    case .glass, .tinted:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Brand.glassTint)
                        if fill == .tinted {
                            shape.fill(LinearGradient(colors: [tint.opacity(dark ? 0.30 : 0.20), tint.opacity(dark ? 0.14 : 0.08)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                        }
                    }
                }
                .compositingGroup()
                .shadow(color: glow ? tint.opacity(0.45) : shadow ? Color.black.opacity(dark ? 0.35 : 0.07) : .clear,
                        radius: glow ? 18 : 14, y: glow ? 0 : 6)
            }
            .overlay { GlassEdge(shape: shape, tint: fill == .glass ? nil : tint) }
    }
}

/// The edge of a glass surface: a bright hairline along the top fading down the sides, and a faint hairline round
/// the rest, as light catching the rim.
struct GlassEdge<S: InsettableShape>: View {
    let shape: S
    var tint: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            shape.strokeBorder(Color.white.opacity(dark ? 0.06 : 0.35), lineWidth: 0.5)
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(dark ? 0.32 : 0.95), Color.white.opacity(dark ? 0.04 : 0.2), .clear],
                                              startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45)), lineWidth: 1)
            if let tint { shape.strokeBorder(tint.opacity(0.25), lineWidth: 0.5) }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Liquid Glass on iOS 26, else the material glass with its rim: for bars and floating controls.
    @ViewBuilder
    func barGlass<S: InsettableShape>(_ shape: S, tint: Color? = nil) -> some View {
        if #available(iOS 26, *), LiquidGlass.on {
            self.glassEffect(tint.map { Glass26.tinted($0) } ?? .regular, in: shape)
        } else {
            self
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Brand.glassTint)
                        if let tint { shape.fill(tint.opacity(0.12)) }
                    }
                    .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
                }
                .overlay { GlassEdge(shape: shape) }
                .overlay { shape.inset(by: 1).stroke(Color.black.opacity(0.05), lineWidth: 1).blur(radius: 1.5).clipShape(shape).allowsHitTesting(false) }
        }
    }
}

@available(iOS 26, *)
enum Glass26 {
    static func tinted(_ c: Color) -> SwiftUI.Glass { SwiftUI.Glass.regular.tint(c.opacity(0.18)) }
}

extension View {
    func glass(radius: CGFloat = Radius.card, accent: Color = Brand.accent, fill: TileFill = .glass, glow: Bool = false, shadow: Bool = true) -> some View {
        modifier(Glass(radius: radius, tint: accent, fill: fill, glow: glow, shadow: shadow))
    }

    /// Content fades out towards the top and bottom where it slides under the bars, once it is actually under them:
    /// the system's soft scroll edge on iOS 26, a gradient mask before that.
    func fadingEdges() -> some View { modifier(FadingEdges()) }
}

private struct FadingEdges: ViewModifier {
    @State private var top = false
    @State private var bottom = false

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            content
                .onScrollGeometryChange(for: [Bool].self) { g in
                    [g.contentOffset.y > -g.contentInsets.top + 1,
                     g.contentOffset.y + g.containerSize.height < g.contentSize.height + g.contentInsets.bottom - 1]
                } action: { _, v in
                    top = v[0]
                    bottom = v[1]
                }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(top ? 0.35 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(bottom ? 0.35 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 16)
                    }
                    .ignoresSafeArea(edges: [])
                }
        }
    }
}

/// A small status dot with a soft glow of its colour.
struct StatusDot: View {
    let color: Color
    var size: CGFloat = 7
    var glows = true

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: glows ? color.opacity(0.7) : .clear, radius: glows ? 4 : 0)
            .accessibilityHidden(true)
    }
}

/// A quiet shimmer in the shape of what is still to come.
struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.6)
                            .offset(x: phase * g.size.width * 1.6)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}

struct SkeletonBar: View {
    var width: CGFloat? = nil
    var height: CGFloat = 10

    var body: some View {
        Capsule().fill(Color.secondary.opacity(0.16)).frame(width: width, height: height).frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// The app's gentle spring.
extension Animation {
    static let mindwheel = Animation.spring(response: 0.35, dampingFraction: 0.86)
}
