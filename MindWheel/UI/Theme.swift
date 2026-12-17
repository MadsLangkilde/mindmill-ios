import MindWheelCore
import SwiftUI
import UIKit

/// MindWheel's palette: the mark's teal on warm cream, a light teal on the night of dark mode. Coral only marks what
/// needs you, green-teal what runs, green what's done, amber what is held up but not by you (a usage limit, code not in
/// main yet); the same roles as the Android app's `Theme.kt`.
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
    /// Build's accent: amber beside Plan's teal, readable as text on the off-white and on ink.
    static let build = dynamic(light: UIColor(red: 0xB4 / 255, green: 0x53 / 255, blue: 0x09 / 255, alpha: 1),
                                dark: UIColor(red: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255, alpha: 1))
    /// The deep amber in both modes, for fills that carry white text.
    static let buildFill = Color(red: 0xB4 / 255, green: 0x53 / 255, blue: 0x09 / 255)

    /// Each mode's accent: the switch, the selected tab, primary buttons.
    static func accent(_ mode: Mode) -> Color { mode == .plan ? accent : build }
    static func fill(_ mode: Mode) -> Color { mode == .plan ? tealFill : buildFill }

    /// Ink in dark mode, a soft off-white in light mode; each mode's accent glows faintly from the top (`ModeBackdrop`).
    static let background = dynamic(light: UIColor(red: 0xF6 / 255, green: 0xF7 / 255, blue: 0xF8 / 255, alpha: 1),
                                     dark: UIColor(red: 0x0B / 255, green: 0x0F / 255, blue: 0x12 / 255, alpha: 1))
    static let card = dynamic(light: UIColor(red: 1, green: 1, blue: 1, alpha: 0.72),
                               dark: UIColor(red: 0x16 / 255, green: 0x1C / 255, blue: 0x21 / 255, alpha: 0.72))
    /// Hairlines and separators.
    static let hairline = dynamic(light: UIColor(white: 0, alpha: 0.08), dark: UIColor(white: 1, alpha: 0.08))
    /// The coral spark, for the one most urgent number on a screen (the Needs you count). Not a general colour.
    static let urgent = spark
    static let needsYou = dynamic(light: UIColor(red: 0xB3 / 255, green: 0x36 / 255, blue: 0x2B / 255, alpha: 1),
                                   dark: UIColor(red: 0xFF / 255, green: 0xB4 / 255, blue: 0xA8 / 255, alpha: 1))
    static let running = dynamic(light: UIColor(red: 0x1F / 255, green: 0x6A / 255, blue: 0x5B / 255, alpha: 1),
                                  dark: UIColor(red: 0x8F / 255, green: 0xD6 / 255, blue: 0xC0 / 255, alpha: 1))
    static let done = dynamic(light: UIColor(red: 0x2E / 255, green: 0x6B / 255, blue: 0x30 / 255, alpha: 1),
                               dark: UIColor(red: 0x9C / 255, green: 0xD6 / 255, blue: 0x9A / 255, alpha: 1))
    static let heroText = Color.white
    /// The badge on a place with things that wait for the user (`AttentionBadge`), in light and dark.
    static let attention = Color(red: 0xE6 / 255, green: 0x51 / 255, blue: 0x00 / 255)
    /// Amber: held up, but not by you.
    static let waiting = dynamic(light: UIColor(red: 0xA8 / 255, green: 0x62 / 255, blue: 0x00 / 255, alpha: 1),
                                  dark: UIColor(red: 0xFF / 255, green: 0xB7 / 255, blue: 0x4D / 255, alpha: 1))
    static let waitingContainer = dynamic(light: UIColor(red: 0xFF / 255, green: 0xE8 / 255, blue: 0xC2 / 255, alpha: 1),
                                           dark: UIColor(red: 0x5A / 255, green: 0x3A / 255, blue: 0x00 / 255, alpha: 1))
    static let onWaitingContainer = dynamic(light: UIColor(red: 0x4A / 255, green: 0x28 / 255, blue: 0x00 / 255, alpha: 1),
                                             dark: UIColor(red: 0xFF / 255, green: 0xDD / 255, blue: 0xB0 / 255, alpha: 1))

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
        case .needsYou: return Brand.needsYou
        case .running: return Brand.running
        case .done: return Brand.done
        case .idle: return .secondary
        }
    }
}

/// How many things in a place wait for the user: an orange count, white and bold, 99+ at most. Nothing when none.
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

    /// A tile's big number: Space Grotesk with even digits.
    static func number(_ size: CGFloat) -> Font { heading(size, semibold: false, relativeTo: .largeTitle).monospacedDigit() }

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

/// Ink (or off-white) with a very soft glow of the mode's accent at the top.
struct ModeBackdrop: View {
    let mode: Mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Brand.background
            GeometryReader { g in
                RadialGradient(colors: [Brand.accent(mode).opacity(scheme == .dark ? 0.10 : 0.07), .clear],
                               center: UnitPoint(x: 0.5, y: -0.05), startRadius: 0, endRadius: max(g.size.width, 320) * 0.95)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: mode)
    }
}

/// Frosted glass with a 1 pt hairline that fades from the accent at the top left: cards, tiles, chips.
struct Glass: ViewModifier {
    var radius: CGFloat = 22
    var accent: Color = Brand.accent
    var glow = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(.ultraThinMaterial, in: shape)
            .background(Brand.card.opacity(scheme == .dark ? 0.55 : 0.6), in: shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [accent.opacity(0.35), Brand.hairline, Brand.hairline.opacity(0.4)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .shadow(color: glow ? accent.opacity(0.35) : .clear, radius: glow ? 16 : 0)
    }
}

extension View {
    func glass(radius: CGFloat = 22, accent: Color = Brand.accent, glow: Bool = false) -> some View {
        modifier(Glass(radius: radius, accent: accent, glow: glow))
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
                        LinearGradient(colors: [.black.opacity(top ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 28)
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(bottom ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 28)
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
