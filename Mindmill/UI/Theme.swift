import MindmillCore
import SwiftUI
import UIKit

/// Mindmill's palette, from the app icon: navy on warm cream, a navy night in dark mode. Coral only marks what needs
/// you, teal what runs, green what's done, amber what is held up but not by you (a usage limit, code not in main yet);
/// the same roles as the Android app's `Theme.kt`.
enum Brand {
    static let navy = Color(red: 0x1F / 255, green: 0x3A / 255, blue: 0x6E / 255)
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
