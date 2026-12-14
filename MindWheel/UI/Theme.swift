import MindWheelCore
import SwiftUI
import UIKit

/// MindWheel's palette: the mark's teal on warm cream, a light teal on the night of dark mode. Coral only marks what
/// needs you, green-teal what runs, green what's done, amber what is held up but not by you (a usage limit, code not in
/// main yet); the same roles as the Android app's `Theme.kt`.
enum Brand {
    /// The brand teal for text, symbols and tints: deep in light mode, light in dark mode (as `AccentColor`).
    static let teal = dynamic(light: UIColor(red: 0x0B / 255, green: 0x4F / 255, blue: 0x5C / 255, alpha: 1),
                               dark: UIColor(red: 0x7C / 255, green: 0xC4 / 255, blue: 0xCF / 255, alpha: 1))
    /// The deep teal in both modes, for fills that carry white text.
    static let tealFill = Color(red: 0x0B / 255, green: 0x4F / 255, blue: 0x5C / 255)
    /// The mark's spark.
    static let spark = dynamic(light: UIColor(red: 0xE8 / 255, green: 0x61 / 255, blue: 0x3C / 255, alpha: 1),
                                dark: UIColor(red: 0xFF / 255, green: 0x8A / 255, blue: 0x65 / 255, alpha: 1))
    static let sparkOnTeal = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x65 / 255)
    static let accent = Color("AccentColor")

    static let background = dynamic(light: UIColor(red: 0xFB / 255, green: 0xF1 / 255, blue: 0xE8 / 255, alpha: 1),
                                     dark: UIColor(red: 0x10 / 255, green: 0x14 / 255, blue: 0x1D / 255, alpha: 1))
    static let card = dynamic(light: UIColor(red: 0xFF / 255, green: 0xF7 / 255, blue: 0xF0 / 255, alpha: 1),
                               dark: UIColor(red: 0x1B / 255, green: 0x20 / 255, blue: 0x2C / 255, alpha: 1))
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
            Text(DrawerModel.badgeText(count))
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .frame(minWidth: 20, minHeight: 20)
                .background(Brand.attention, in: Capsule())
                .accessibilityLabel("\(DrawerModel.badgeText(count)) waiting for you")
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
