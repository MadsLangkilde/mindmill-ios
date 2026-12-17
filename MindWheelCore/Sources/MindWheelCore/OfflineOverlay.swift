import Foundation

/// When the "Reconnecting…" overlay covers the screen: only once the Mac has been gone for `delay` seconds, so a blip
/// (a socket swapped after a network change) never flashes it, and away as soon as the Mac is back. It never changes
/// anything beneath: `dropsDrag` says when a tile being dragged should be put down where it is.
public struct OfflineOverlay: Equatable, Sendable {
    public static let delay: TimeInterval = 1.5

    public let delay: TimeInterval
    /// Since when the Mac has been gone; nil while connected (or not paired).
    public private(set) var downSince: Date?
    public private(set) var shown = false
    /// How many times it came up: a screen that keeps something half done (a drag) puts it down when this changes.
    public private(set) var appearances = 0

    public init(delay: TimeInterval = OfflineOverlay.delay) { self.delay = delay }

    /// The connection now. `paired` false (the pairing screen shows) never shows the overlay.
    public mutating func update(connected: Bool, paired: Bool = true, now: Date) {
        if connected || !paired {
            downSince = nil
            shown = false
            return
        }
        if downSince == nil { downSince = now }
        tick(now)
    }

    /// Time passed: shows it once the Mac has been gone long enough.
    public mutating func tick(_ now: Date) {
        guard let since = downSince, !shown, now.timeIntervalSince(since) >= delay else { return }
        shown = true
        appearances += 1
    }

    /// When to look again (to show it on time); nil when nothing waits.
    public func nextCheck() -> Date? {
        guard let since = downSince, !shown else { return nil }
        return since.addingTimeInterval(delay)
    }

    /// True when the overlay just came up compared with `before`: put a drag down in place.
    public func dropsDrag(since before: OfflineOverlay) -> Bool { appearances > before.appearances }

    /// What the card says: the Mac's name, and whether it is still the first try.
    public static func title(mac: String, everConnected: Bool) -> String {
        everConnected ? "Reconnecting to \(mac)…" : "Connecting to \(mac)…"
    }
}
