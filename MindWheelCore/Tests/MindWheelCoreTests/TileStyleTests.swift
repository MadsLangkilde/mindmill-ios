import XCTest
@testable import MindWheelCore

final class TileStyleTests: XCTestCase {
    // MARK: Visuals per data shape

    func testEveryOfferedVisualFitsTheTilesData() {
        for id in TileId.allCases {
            for v in id.visuals {
                XCTAssertFalse(v.fits.isDisjoint(with: id.shapes), "\(id) offers \(v) without the data for it")
            }
            XCTAssertEqual(Set(id.visuals).count, id.visuals.count, "\(id) offers a visual twice")
        }
    }

    func testOnlyMatchingVisualsAreOffered() {
        XCTAssertFalse(TileId.usage.visuals.contains(.line), "Usage has no series")
        XCTAssertFalse(TileId.facts.visuals.contains(.ring), "Facts has no breakdown")
        XCTAssertFalse(TileId.statistics.visuals.contains(.list))
        XCTAssertTrue(TileId.ask.visuals.isEmpty)
        XCTAssertEqual(Set(TileId.factories.visuals).intersection([.segmented, .stacked, .ring, .hbars, .list]).count, 5)
        XCTAssertEqual(Set(TileId.latestBuild.visuals).intersection([.waffle, .stacked, .ring, .list]).count, 4)
        XCTAssertEqual(Set(TileId.usage.visuals).intersection([.gauge, .progress, .ring, .number]).count, 4)
        XCTAssertEqual(TileVisualKind.timeline.fits, [.list])
        XCTAssertEqual(TileId.allCases.filter { $0.visuals.contains(.timeline) }, [.today])
    }

    func testDefaultsAreVariedOnEachHome() {
        for mode in Mode.allCases {
            let visuals = DashboardLayout.standard(mode).tiles.compactMap { $0.id.defaultVisual(mode) }
            XCTAssertGreaterThanOrEqual(Set(visuals).count, 4, "\(mode) Home looks the same everywhere: \(visuals)")
            XCTAssertLessThanOrEqual(visuals.filter { $0 == .ring }.count, 1)
        }
        for id in TileId.allCases where id != .ask {
            for mode in Mode.allCases { XCTAssertTrue(id.visuals.contains(id.defaultVisual(mode)!)) }
        }
    }

    func testAVisualNotOfferedFallsBackToTheDefault() {
        var o = TileOptions()
        o.set(.usage, "visual", "heatmap")
        XCTAssertEqual(o.visual(.usage, mode: .plan), .gauge)
        o.set(.usage, "visual", "progress")
        XCTAssertEqual(o.visual(.usage, mode: .plan), .progress)
    }

    func testDetailsFollowTheData() {
        XCTAssertTrue(TileId.statistics.details.contains(.range))
        XCTAssertTrue(TileId.statistics.details.contains(.metric))
        XCTAssertFalse(TileId.usage.details.contains(.range))
        XCTAssertTrue(TileId.factories.details.contains(.factory))
        XCTAssertTrue(TileId.latestBuild.details.contains(.target))
        XCTAssertTrue(TileId.pullRequests.details.contains(.legend))
        XCTAssertFalse(TileId.working.details.contains(.legend))
        XCTAssertTrue(TileId.ask.details.isEmpty)
    }

    // MARK: Persistence and migration

    func testEveryOptionRoundTrips() {
        var o = TileOptions()
        o.set(.factories, "visual", "segmented")
        o.set(.factories, "color", "rose")
        o.set(.factories, "palette", "shades")
        o.set(.factories, "rows", "3")
        o.set(.factories, "legend", "0")
        o.set(.factories, "values", "0")
        o.set(.factories, "subtitle", "0")
        o.set(.factories, "days", "30")
        o.set(.factories, "metric", "prsMerged")
        o.set(.factories, "density", "compact")
        o.set(.factories, "style", "tinted")
        let back = TileOptions.parse(o.serialized)
        XCTAssertEqual(back, o)
        XCTAssertEqual(back.visual(.factories, mode: .build), .segmented)
        XCTAssertEqual(back.color(.factories), .rose)
        XCTAssertEqual(back.palette(.factories), .shades)
        XCTAssertEqual(back.rows(.factories), 3)
        XCTAssertFalse(back.legend(.factories))
        XCTAssertFalse(back.values(.factories))
        XCTAssertFalse(back.subtitle(.factories))
        XCTAssertEqual(back.range(.factories), 30)
        XCTAssertEqual(back.factoryMetric, .merged)
        XCTAssertEqual(back.density(.factories), .compact)
        XCTAssertEqual(back.fill(.factories), .tinted)
    }

    func testDefaultsWhenNothingIsSet() {
        let o = TileOptions()
        XCTAssertEqual(o.color(.goals), .auto)
        XCTAssertEqual(o.fill(.goals), .glass)
        XCTAssertEqual(o.density(.goals), .comfortable)
        XCTAssertNil(o.rows(.goals))
        XCTAssertTrue(o.legend(.goals) && o.values(.goals) && o.subtitle(.goals))
        XCTAssertEqual(o.range(.statistics), 14)
        XCTAssertEqual(o.range(.followups), 14)
        XCTAssertEqual(o.palette(.pullRequests), .meaning)
        XCTAssertEqual(o.palette(.backlog), .multi)
    }

    func testBadValuesAreIgnored() {
        let o = TileOptions.parse("goals.rows=12;goals.days=5;goals.color=orange;goals.style=chrome;backlog.palette=meaning")
        XCTAssertNil(o.rows(.goals))
        XCTAssertEqual(o.range(.goals), 14)
        XCTAssertEqual(o.color(.goals), .auto)
        XCTAssertEqual(o.fill(.goals), .glass)
        XCTAssertEqual(o.palette(.backlog), .multi, "Backlog's states have no colours of their own")
    }

    func testTheStoredIdsMatchTheAndroidApp() {
        XCTAssertEqual(TileVisualKind.allCases.map(\.rawValue), ["number", "spark", "bars", "hbars", "line", "area", "ring", "gauge",
                                                               "segmented", "stacked", "waffle", "heatmap", "list", "progress", "timeline"])
        XCTAssertEqual(TileColor.allCases.map(\.rawValue), ["auto", "teal", "cyan", "sky", "blue", "indigo", "violet", "rose", "green", "lime", "slate"])
        XCTAssertEqual(TilePalette.allCases.map(\.rawValue), ["meaning", "shades", "multi"])
        XCTAssertEqual(TileFill.allCases.map(\.rawValue), ["glass", "tinted", "solid"])
        XCTAssertEqual(Set(TileDensity.allCases.map(\.rawValue)), ["comfortable", "compact"])
        XCTAssertEqual(FactoryMetric.allCases.map(\.rawValue), ["factoryDone", "prsMerged"])
        let o = TileOptions.parse("goals.legend=false;goals.values=1")
        XCTAssertFalse(o.legend(.goals))
        XCTAssertTrue(o.values(.goals))
    }

    func testTwoStatisticsMetricsAreStoredTogether() {
        var o = TileOptions()
        o.setStatistics(metric: .messages, second: .prsMerged)
        XCTAssertEqual(o.value(.statistics, "metric"), "messages+prsMerged")
        XCTAssertEqual(o.metric, .messages)
        XCTAssertEqual(o.second, .prsMerged)
        o.setStatistics(metric: .sessions, second: nil)
        XCTAssertTrue(o.isDefault(.statistics), "Only what differs from the default is written")
        let old = TileOptions.parse("statistics.metric=messages;statistics.second=buildsOk;statistics.range=30")
        XCTAssertEqual(old.value(.statistics, "metric"), "messages+buildsOk")
        XCTAssertEqual(old.second, .buildsOk)
        XCTAssertEqual(old.range, 30)
        XCTAssertEqual(old.keys(.statistics), ["days", "metric"])
    }

    func testTheOldStatisticsChartBecomesItsVisual() {
        let o = TileOptions.parse("statistics.chart=heatmap;statistics.metric=prsMerged;statistics.range=30;factories.factory=f1;latestBuild.target=app")
        XCTAssertEqual(o.visual(.statistics, mode: .plan), .heatmap)
        XCTAssertNil(o.value(.statistics, "chart"))
        XCTAssertEqual(o.metric, .prsMerged)
        XCTAssertEqual(o.range, 30)
        XCTAssertEqual(o.factory, "f1")
        XCTAssertEqual(o.buildTarget, "app")
        XCTAssertFalse(o.serialized.contains("chart="))
        XCTAssertEqual(TileOptions.parse("statistics.chart=ring;statistics.visual=line").visual(.statistics, mode: .plan), .line,
                       "A visual already picked wins")
    }

    func testResetForgetsOnlyThatTile() {
        var o = TileOptions.parse("goals.color=rose;goals.visual=list;backlog.color=lime")
        XCTAssertFalse(o.isDefault(.goals))
        o.reset(.goals)
        XCTAssertTrue(o.isDefault(.goals))
        XCTAssertEqual(o.color(.backlog), .lime)
    }

    func testOptionsAreKeptPerModeAndMac() {
        let layouts = PhoneLayouts(store: OptionsStore())
        layouts.save(.tileOptions, mode: .plan, instance: "mac1", "goals.color=rose")
        XCTAssertEqual(layouts.options(.plan, instance: "mac1").color(.goals), .rose)
        XCTAssertEqual(layouts.options(.build, instance: "mac1").color(.goals), .auto)
        XCTAssertEqual(layouts.options(.plan, instance: "mac2").color(.goals), .rose, "Another Mac starts from the mode's last")
    }

    // MARK: Colours

    func testColoursAreCuratedWithoutOrange() {
        let named = TileColor.allCases.filter { $0 != .auto }
        XCTAssertGreaterThanOrEqual(named.count, 10)
        XCTAssertNil(TileColor.auto.rgb)
        for c in named {
            for v in [c.rgb!.light, c.rgb!.dark] where c != .slate {
                let h = TileColor.hue(v)
                XCTAssertFalse((15...55).contains(h), "\(c) is orange or amber (hue \(h))")
            }
        }
    }

    func testLightColoursAreDeepAndDarkOnesLight() {
        func luminance(_ rgb: UInt32) -> Double {
            func lin(_ c: UInt32) -> Double { let v = Double(c) / 255; return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin((rgb >> 16) & 0xFF) + 0.7152 * lin((rgb >> 8) & 0xFF) + 0.0722 * lin(rgb & 0xFF)
        }
        for c in TileColor.allCases {
            guard let rgb = c.rgb else { continue }
            // Against white (light glass) and near-black graphite (dark glass), AA for large text and graphics.
            XCTAssertGreaterThan(1.05 / (luminance(rgb.light) + 0.05), 3, "\(c) on light glass")
            XCTAssertGreaterThan((luminance(rgb.dark) + 0.05) / (0.012 + 0.05), 3, "\(c) on dark glass")
        }
    }

    func testHue() {
        XCTAssertEqual(TileColor.hue(0xFF0000), 0, accuracy: 0.1)
        XCTAssertEqual(TileColor.hue(0x00FF00), 120, accuracy: 0.1)
        XCTAssertEqual(TileColor.hue(0xFF8000), 30, accuracy: 1)
    }
}

private final class OptionsStore: PlainStore {
    var values: [String: String] = [:]
    func string(_ name: String) -> String? { values[name] }
    func set(_ name: String, _ value: String?) { values[name] = value }
}
