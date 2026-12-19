import Foundation

// What a Home tile shows and how it looks: the visuals defined once, the data shapes each tile has, and the options
// the user sets per tile (visual, colour, details, style). The same catalogue and keys as the Android app.

/// The kinds of data a tile can show.
public enum TileDataShape: String, CaseIterable, Sendable, Hashable {
    /// One number ("3 wait for you").
    case count
    /// A value per day.
    case series
    /// Parts of a whole: by state, by kind, by lane.
    case breakdown
    /// Rows to open.
    case list
    /// One value against a goal or limit.
    case limit
}

/// The visuals a tile can draw, defined once for every tile.
public enum TileVisualKind: String, CaseIterable, Sendable, Hashable, Identifiable {
    case number, sparkline = "spark", bars, hbars, line, area, ring, gauge, segmented, stacked, waffle, heatmap, list, progress
    /// Today's meetings on a bar from morning to evening (Today and meetings only).
    case timeline

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .number: return "Number"
        case .sparkline: return "Number + sparkline"
        case .bars: return "Bars"
        case .hbars: return "Bars across"
        case .line: return "Line"
        case .area: return "Area"
        case .ring: return "Ring"
        case .gauge: return "Gauge"
        case .segmented: return "Segmented bar"
        case .stacked: return "Stacked bars"
        case .waffle: return "Dot grid"
        case .heatmap: return "Calendar"
        case .list: return "List"
        case .progress: return "Progress"
        case .timeline: return "Day line"
        }
    }

    /// The data shapes it can draw; one of them is enough.
    public var fits: Set<TileDataShape> {
        switch self {
        case .number: return [.count, .limit]
        case .sparkline, .line, .area, .heatmap: return [.series]
        case .bars: return [.series, .breakdown]
        case .hbars, .segmented, .ring: return [.breakdown, .limit]
        case .stacked: return [.breakdown, .series]
        case .waffle: return [.count, .breakdown]
        case .gauge, .progress: return [.limit]
        case .list, .timeline: return [.list]
        }
    }

    /// Whether it draws something over time, so the range applies.
    public var overTime: Bool { [.sparkline, .bars, .line, .area, .heatmap, .stacked].contains(self) }
}

/// The colours a tile can take: Auto is the mode's accent; the rest are curated to read on glass in light and dark.
/// No orange or amber.
public enum TileColor: String, CaseIterable, Sendable, Hashable, Identifiable {
    case auto, teal, cyan, sky, blue, indigo, violet, rose, green, lime, slate

    public var id: String { rawValue }

    public var title: String { self == .auto ? "Auto" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// RGB for light mode (deep enough for text on frosted white) and dark mode (light enough on graphite); nil for
    /// Auto.
    public var rgb: (light: UInt32, dark: UInt32)? {
        switch self {
        case .auto: return nil
        case .teal: return (0x0B6E7D, 0x2CC2D1)
        case .cyan: return (0x0E7490, 0x22D3EE)
        case .sky: return (0x0369A1, 0x38BDF8)
        case .blue: return (0x1D4ED8, 0x60A5FA)
        case .indigo: return (0x4338CA, 0x818CF8)
        case .violet: return (0x6D28D9, 0xA78BFA)
        case .rose: return (0xBE123C, 0xFB7185)
        case .green: return (0x15803D, 0x4ADE80)
        case .lime: return (0x4D7C0F, 0xA3E635)
        case .slate: return (0x475569, 0x94A3B8)
        }
    }

    /// Hue in degrees (0…360) of an RGB value.
    public static func hue(_ rgb: UInt32) -> Double {
        let r = Double((rgb >> 16) & 0xFF) / 255, g = Double((rgb >> 8) & 0xFF) / 255, b = Double(rgb & 0xFF) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        guard d > 0 else { return 0 }
        var h: Double
        if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }
}

/// How the parts of a breakdown are coloured.
public enum TilePalette: String, CaseIterable, Sendable, Hashable, Identifiable {
    /// Each part in the colour of what it means (failed, working, done…), where the tile has that.
    case meaning
    /// The tile's colour in lighter and deeper shades.
    case shades
    /// A set of distinct colours starting from the tile's.
    case multi

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meaning: return "By meaning"
        case .shades: return "Shades"
        case .multi: return "Many colours"
        }
    }
}

/// What the tile itself looks like.
public enum TileFill: String, CaseIterable, Sendable, Hashable, Identifiable {
    case glass, tinted, solid

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .glass: return "Glass"
        case .tinted: return "Tinted glass"
        case .solid: return "Solid"
        }
    }
}

public enum TileDensity: String, CaseIterable, Sendable, Hashable, Identifiable {
    case compact, comfortable

    public var id: String { rawValue }
    public var title: String { self == .compact ? "Compact" : "Comfortable" }
}

/// The details a tile can be set up with besides its visual, colour and style.
public enum TileDetail: String, CaseIterable, Sendable, Hashable {
    case rows, legend, values, subtitle, range, metric, factory, target, palette
}

/// What the Factories tile counts per day when it draws over time.
public enum FactoryMetric: String, CaseIterable, Sendable, Hashable, Identifiable {
    case done = "factoryDone", merged = "prsMerged"

    public var id: String { rawValue }
    public var title: String { self == .done ? "Done per day" : "Pull requests merged" }
    public var stats: StatsMetric { self == .done ? .factoryDone : .prsMerged }
}

extension TileId {
    /// The data this tile has.
    public var shapes: Set<TileDataShape> {
        switch self {
        case .ask: return []
        case .connection: return [.list, .count]
        case .needsYou, .goals, .pullRequests, .myWork, .backlog, .outside: return [.count, .breakdown, .list]
        case .usage: return [.limit, .breakdown, .list]
        case .recentPlan, .followups, .reminders, .meetingNotes: return [.count, .series, .list]
        case .facts, .working, .today: return [.count, .list]
        case .factories, .latestBuild: return [.count, .series, .breakdown, .list]
        case .statistics: return [.count, .series, .breakdown]
        }
    }

    /// The visuals offered for it, the default first.
    public var visuals: [TileVisualKind] {
        switch self {
        case .ask: return []
        case .needsYou: return [.list, .number, .waffle, .ring, .segmented, .hbars]
        case .usage: return [.gauge, .progress, .ring, .hbars, .number, .list]
        case .connection: return [.list, .number]
        case .recentPlan: return [.list, .sparkline, .bars, .line, .area, .heatmap, .number]
        case .facts: return [.waffle, .list, .number]
        case .today: return [.timeline, .list, .number]
        case .followups: return [.sparkline, .list, .bars, .line, .area, .heatmap, .number]
        case .reminders: return [.list, .sparkline, .bars, .heatmap, .number]
        case .goals: return [.ring, .segmented, .hbars, .waffle, .list, .number]
        case .meetingNotes: return [.list, .sparkline, .bars, .heatmap, .number]
        case .working: return [.list, .waffle, .number]
        case .factories: return [.hbars, .stacked, .segmented, .ring, .list, .bars, .area, .number]
        case .pullRequests: return [.ring, .segmented, .hbars, .waffle, .list, .number]
        case .myWork: return [.segmented, .ring, .hbars, .waffle, .list, .number]
        case .latestBuild: return [.waffle, .stacked, .ring, .list, .number]
        case .backlog: return [.hbars, .segmented, .ring, .waffle, .list, .number]
        case .outside: return [.list, .ring, .segmented, .waffle, .number]
        case .statistics: return [.bars, .area, .line, .heatmap, .sparkline, .ring, .number]
        }
    }

    /// Its visual until the user picks one: varied across a Home, not rings everywhere.
    public func defaultVisual(_ mode: Mode) -> TileVisualKind? {
        if self == .statistics { return mode == .plan ? .area : .bars }
        return visuals.first
    }

    /// The details its options offer.
    public var details: [TileDetail] {
        var out: [TileDetail] = []
        if shapes.contains(.list) || shapes.contains(.breakdown) { out.append(.rows) }
        if shapes.contains(.breakdown) { out += [.legend, .palette] }
        if shapes.contains(.series) || shapes.contains(.breakdown) || shapes.contains(.limit) { out.append(.values) }
        if !shapes.isEmpty { out.append(.subtitle) }
        if shapes.contains(.series) { out.append(.range) }
        if self == .statistics || self == .factories { out.append(.metric) }
        if self == .factories { out.append(.factory) }
        if self == .latestBuild { out.append(.target) }
        return out
    }

    /// Whether its parts have colours of their own (lanes, build states, review states).
    public var hasMeaningColours: Bool { [.needsYou, .factories, .latestBuild, .pullRequests, .usage, .outside, .goals].contains(self) }
}

/// The ranges a tile over time can show.
public enum TileRange {
    public static let choices = StatsRange.choices
    public static func standard(_ id: TileId) -> Int { StatsRange.standard }
}

extension TileOptions {
    /// Every tile has options: at least its colour and style.
    public static func has(_ id: TileId) -> Bool { true }

    /// The tile's visual: the one picked when it is offered for the tile, else the default.
    public func visual(_ id: TileId, mode: Mode) -> TileVisualKind? {
        if let v = value(id, "visual").flatMap(TileVisualKind.init(rawValue:)), id.visuals.contains(v) { return v }
        return id.defaultVisual(mode)
    }

    public func color(_ id: TileId) -> TileColor { value(id, "color").flatMap(TileColor.init(rawValue:)) ?? .auto }

    public func palette(_ id: TileId) -> TilePalette {
        let p = value(id, "palette").flatMap(TilePalette.init(rawValue:))
        if p == .meaning && !id.hasMeaningColours { return .multi }
        return p ?? (id.hasMeaningColours ? .meaning : .multi)
    }

    public func fill(_ id: TileId) -> TileFill { value(id, "style").flatMap(TileFill.init(rawValue:)) ?? .glass }

    public func density(_ id: TileId) -> TileDensity { value(id, "density").flatMap(TileDensity.init(rawValue:)) ?? .comfortable }

    /// How many rows or items it lists at most (1…8); nil for as many as fit.
    public func rows(_ id: TileId) -> Int? { value(id, "rows").flatMap(Int.init).flatMap { (1...8).contains($0) ? $0 : nil } }

    public func legend(_ id: TileId) -> Bool { flag(id, "legend") }
    public func values(_ id: TileId) -> Bool { flag(id, "values") }
    public func subtitle(_ id: TileId) -> Bool { flag(id, "subtitle") }

    /// A switch that is on unless set to `0` (or `false`).
    private func flag(_ id: TileId, _ key: String) -> Bool { value(id, key).map { $0 != "0" && $0 != "false" } ?? true }

    /// Days a tile over time shows.
    public func range(_ id: TileId) -> Int {
        value(id, "days").flatMap(Int.init).flatMap { TileRange.choices.contains($0) ? $0 : nil } ?? TileRange.standard(id)
    }

    public var factoryMetric: FactoryMetric {
        value(.factories, "metric").flatMap { FactoryMetric(rawValue: String($0.split(separator: "+").first ?? "")) } ?? .done
    }

    /// Everything set for one tile, gone: it is back to its defaults.
    public mutating func reset(_ id: TileId) {
        for k in keys(id) { set(id, k, nil) }
    }

    public func isDefault(_ id: TileId) -> Bool { keys(id).isEmpty }

    /// Options written by older versions, in today's keys: the Statistics tile's `chart` is its visual now, its
    /// `second` metric joins the first (`metric=a+b`) and `range` is `days`.
    mutating func migrate() {
        if let chart = value(.statistics, "chart") {
            let map = ["bars": TileVisualKind.bars, "line": .line, "area": .area, "ring": .ring, "heatmap": .heatmap]
            if value(.statistics, "visual") == nil, let v = map[chart] { set(.statistics, "visual", v.rawValue) }
            set(.statistics, "chart", nil)
        }
        if let second = value(.statistics, "second") {
            let first = value(.statistics, "metric") ?? StatsMetric.sessions.rawValue
            if !first.contains("+"), second != first { set(.statistics, "metric", first + "+" + second) }
            set(.statistics, "second", nil)
        }
        for id in TileId.allCases {
            if let r = value(id, "range") {
                if value(id, "days") == nil { set(id, "days", r) }
                set(id, "range", nil)
            }
        }
    }
}
