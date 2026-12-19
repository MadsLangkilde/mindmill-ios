import MindWheelCore
import SwiftUI

/// A tile's own options, from its gear in edit mode or a long press → Customise: a glass sheet with the tile live at
/// its size on top, then its visual (live previews to tap), colour, style and details as segments and chips, and
/// Reset at the bottom. Kept with the Home, per mode and per Mac.
struct TileOptionsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: TileId
    let mode: Mode
    @State private var data: HomeData?
    @State private var width: CGFloat = 360
    @State private var detent = PresentationDetent.large

    var body: some View {
        let o = app.homeOptions(mode)
        let tile = app.home(mode).tiles.first { $0.id == id } ?? Tile(id, id.defaultSize(mode))
        let accent = TileColors.color(o.color(id), mode: mode)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    preview(tile, o)
                    if !id.visuals.isEmpty { visuals(o) }
                    colours(o)
                    style(o)
                    if !id.details.isEmpty { details(o, tile: tile) }
                    Button(role: .destructive) {
                        var all = app.homeOptions(mode)
                        all.reset(id)
                        withAnimation(.mindwheel) { app.setHomeOptions(mode, all) }
                    } label: {
                        Label("Reset to default", glyph: .refresh).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(o.isDefault(id))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
            }
            #if DEBUG
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["MINDWHEEL_SHEET_END"] == "1" ? .bottom : .top)
            #endif
            .background { if !LiquidGlass.on { ModeBackdrop(mode: mode).opacity(0.6) } }
            .navigationTitle(id.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(glyph: .check) }.accessibilityLabel("Done")
                }
            }
            .task(id: "\(o.range)#\(o.range(.factories))") { data = await HomeData.load(app, tiles: [id], options: o) }
        }
        .tint(accent)
        .accentColor(Brand.accent(mode))
        .environment(\.modeFill, TileColors.deep(o.color(id), mode: mode))
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationBackground { if !LiquidGlass.on { Rectangle().fill(.ultraThinMaterial) } }
        .presentationCornerRadius(Radius.tile + 4)
    }

    private func set(_ key: String, _ value: String?) {
        edit { $0.set(id, key, value) }
    }

    private func edit(_ change: (inout TileOptions) -> Void) {
        var o = app.homeOptions(mode)
        change(&o)
        withAnimation(.mindwheel) { app.setHomeOptions(mode, o) }
    }

    // MARK: Preview

    private func preview(_ tile: Tile, _ o: TileOptions) -> some View {
        let s = TileMetrics.size(tile.size, width: Double(width), columns: 2, spacing: 12, textScale: TileText.scale(typeSize))
        return TileView(tile: tile, data: data, mode: mode, options: o)
            .frame(width: s.width, height: s.height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .padding(.vertical, 6)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(.secondary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: Radius.card, shadow: false)
    }

    // MARK: Visual

    private func visuals(_ o: TileOptions) -> some View {
        let current = o.visual(id, mode: mode)
        let tint = TileColors.color(o.color(id), mode: mode)
        return card("Visual") {
            FlowLayout(spacing: 10) {
                ForEach(id.visuals) { v in
                    let on = v == current
                    Button { set("visual", v == id.defaultVisual(mode) ? nil : v.rawValue) } label: {
                        VStack(spacing: 6) {
                            TileView(tile: Tile(id, .wide), data: data, mode: mode, options: Self.with(o, id, v), mini: true)
                                .frame(width: 76, height: 44)
                                .padding(10)
                                .background(on ? tint.opacity(0.14) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                        .strokeBorder(on ? tint : Brand.hairline, lineWidth: on ? 2 : 1)
                                }
                            Text(v.title).font(.caption.weight(on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(v.title)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private static func with(_ o: TileOptions, _ id: TileId, _ v: TileVisualKind) -> TileOptions {
        var w = o
        w.set(id, "visual", v.rawValue)
        return w
    }

    // MARK: Colour and style

    private func colours(_ o: TileOptions) -> some View {
        let current = o.color(id)
        return card("Colour") {
            FlowLayout(spacing: 8) {
                ForEach(TileColor.allCases) { c in
                    let col = TileColors.color(c, mode: mode)
                    let on = c == current
                    Button { set("color", c == .auto ? nil : c.rawValue) } label: {
                        ZStack {
                            Circle().fill(col.gradient)
                            if c == .auto {
                                Text("A").font(.caption.weight(.bold)).foregroundStyle(.white)
                            } else if on {
                                Image(glyph: .check).font(.caption.weight(.bold)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 30, height: 30)
                        .padding(3)
                        .overlay { Circle().strokeBorder(on ? col : .clear, lineWidth: 2) }
                        .shadow(color: on ? col.opacity(0.5) : .clear, radius: 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c == .auto ? "Auto, the mode's colour" : c.title)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if id.details.contains(.palette) {
                Text("Parts").font(.subheadline.weight(.medium))
                Picker("Parts", selection: Binding(get: { o.palette(id) }, set: { set("palette", $0 == .meaning ? nil : $0.rawValue) })) {
                    ForEach(TilePalette.allCases.filter { $0 != .meaning || id.hasMeaningColours }) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func style(_ o: TileOptions) -> some View {
        card("Style") {
            Picker("Style", selection: Binding(get: { o.fill(id) }, set: { set("style", $0 == .glass ? nil : $0.rawValue) })) {
                ForEach(TileFill.allCases) { f in Text(f.title).tag(f) }
            }
            .pickerStyle(.segmented)
            Picker("Density", selection: Binding(get: { o.density(id) }, set: { set("density", $0 == .comfortable ? nil : $0.rawValue) })) {
                ForEach(TileDensity.allCases) { d in Text(d.title).tag(d) }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Details

    private func details(_ o: TileOptions, tile: Tile) -> some View {
        let d = id.details
        let kind = o.visual(id, mode: mode)
        return card("Details") {
            if d.contains(.rows) {
                Text("How many").font(.subheadline.weight(.medium))
                FlowLayout(spacing: 6) {
                    ChoicePill("As fit", selected: o.rows(id) == nil) { set("rows", nil) }
                    ForEach(1...8, id: \.self) { n in ChoicePill("\(n)", selected: o.rows(id) == n) { set("rows", "\(n)") } }
                }
            }
            if d.contains(.range) && (kind?.overTime ?? false) {
                Text("Days").font(.subheadline.weight(.medium))
                Picker("Days", selection: Binding(get: { o.range(id) }, set: { set("days", $0 == TileRange.standard(id) ? nil : "\($0)") })) {
                    ForEach(TileRange.choices, id: \.self) { n in Text("\(n)").tag(n) }
                }
                .pickerStyle(.segmented)
            }
            VStack(spacing: 2) {
                if d.contains(.legend) { toggle("Legend", "legend", o.legend(id)) }
                if d.contains(.values) { toggle("Labels and values", "values", o.values(id)) }
                if d.contains(.subtitle) { toggle("Subtitle line", "subtitle", o.subtitle(id)) }
            }
            if d.contains(.metric) && id == .statistics { statisticsMetric(o, tile: tile) }
            if d.contains(.metric) && id == .factories && (kind?.overTime ?? false) {
                Text("Counts").font(.subheadline.weight(.medium))
                Picker("Counts", selection: Binding(get: { o.factoryMetric }, set: { set("metric", $0 == .done ? nil : $0.rawValue) })) {
                    ForEach(FactoryMetric.allCases) { m in Text(m.title).tag(m) }
                }
                .pickerStyle(.segmented)
            }
            if d.contains(.factory) { factories(o) }
            if d.contains(.target) { targets(o) }
        }
    }

    private func toggle(_ title: String, _ key: String, _ on: Bool) -> some View {
        Toggle(title, isOn: Binding(get: { on }, set: { set(key, $0 ? nil : "0") }))
            .font(.subheadline)
            .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statisticsMetric(_ o: TileOptions, tile: Tile) -> some View {
        Text("What it counts").font(.subheadline.weight(.medium))
        FlowLayout(spacing: 6) {
            ForEach(StatsMetric.allCases) { m in ChoicePill(m.title, selected: o.metric == m) { edit { $0.setStatistics(metric: m, second: o.second == m ? nil : o.second) } } }
        }
        if data?.stats?.fromPhone == true {
            Text("This Mac's MindWheel is older: the phone counts sessions and builds itself. Update it to count the rest.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Text("A second chart").font(.subheadline.weight(.medium))
        FlowLayout(spacing: 6) {
            ChoicePill("None", selected: o.second == nil) { edit { $0.setStatistics(metric: o.metric, second: nil) } }
            ForEach(StatsMetric.allCases.filter { $0 != o.metric }) { m in ChoicePill(m.title, selected: o.second == m) { edit { $0.setStatistics(metric: o.metric, second: m) } } }
        }
        Text(tile.size == .large ? "Shown under the first." : "Shown when the tile is large.").font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func factories(_ o: TileOptions) -> some View {
        Text("Factory").font(.subheadline.weight(.medium))
        if let fs = data?.factories {
            FlowLayout(spacing: 6) {
                ChoicePill("All factories", selected: o.factory == nil) { set("factory", nil) }
                ForEach(fs) { f in ChoicePill(f.name, selected: o.factory == f.id) { set("factory", f.id) } }
            }
        } else {
            SkeletonBar(width: 200, height: 12).modifier(Shimmer())
        }
    }

    @ViewBuilder
    private func targets(_ o: TileOptions) -> some View {
        Text("Target").font(.subheadline.weight(.medium))
        if let b = data?.builds {
            FlowLayout(spacing: 6) {
                ChoicePill("Every target", selected: o.buildTarget == nil) { set("target", nil) }
                ForEach(BuildStrip.targets(b), id: \.self) { t in ChoicePill(t, selected: o.buildTarget == t) { set("target", t) } }
            }
        } else {
            SkeletonBar(width: 200, height: 12).modifier(Shimmer())
        }
    }
}
