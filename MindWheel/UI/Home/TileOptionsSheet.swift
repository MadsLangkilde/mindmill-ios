import MindWheelCore
import SwiftUI

/// A tile's own options, from its gear in edit mode: the Statistics chart, what it counts and over how long; which
/// factory the Factories tile shows; which target Latest build follows. Kept with the Home, per mode and per Mac.
struct TileOptionsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: TileId
    let mode: Mode
    @State private var data: HomeData?

    var body: some View {
        let o = app.homeOptions(mode)
        let tile = app.home(mode).tiles.first { $0.id == id } ?? Tile(id, id.defaultSize(mode))
        NavigationStack {
            List {
                Section {
                    TileView(tile: tile, data: data, mode: mode, options: o)
                        .frame(height: tile.size == .large ? 300 : 150)
                        .frame(maxWidth: tile.size == .small ? 160 : .infinity, alignment: .leading)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
                switch id {
                case .statistics: statistics(o, tile: tile)
                case .factories: factories(o)
                case .latestBuild: targets(o)
                default: EmptyView()
                }
            }
            .scrollContentBackground(.hidden)
            .background(ModeBackdrop(mode: mode))
            .navigationTitle(id.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: o.range) { data = await HomeData.load(app, tiles: [id], options: o) }
        }
        .tint(Brand.accent(mode))
    }

    private func set(_ key: String, _ value: String?) {
        var o = app.homeOptions(mode)
        o.set(id, key, value)
        withAnimation(.mindwheel) { app.setHomeOptions(mode, o) }
    }

    @ViewBuilder
    private func statistics(_ o: TileOptions, tile: Tile) -> some View {
        Section("Chart") {
            FlowLayout(spacing: 8) {
                ForEach(StatsChart.allCases) { c in
                    pill(c.title, symbol: c.symbol, selected: o.chart == c) { set("chart", c.rawValue) }
                }
            }
            .padding(.vertical, 4)
        }
        Section {
            FlowLayout(spacing: 8) {
                ForEach(StatsMetric.allCases) { m in
                    ChoicePill(m.title, selected: o.metric == m) { set("metric", m.rawValue) }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("What it counts")
        } footer: {
            if data?.stats?.fromPhone == true {
                Text("This Mac's MindWheel is older: the phone counts sessions and builds itself. Update it to count the rest.")
            }
        }
        if o.chart != .ring {
            Section {
                FlowLayout(spacing: 8) {
                    ChoicePill("None", selected: o.second == nil) { set("second", nil) }
                    ForEach(StatsMetric.allCases.filter { $0 != o.metric }) { m in
                        ChoicePill(m.title, selected: o.second == m) { set("second", m.rawValue) }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("A second chart")
            } footer: {
                Text(tile.size == .large ? "Shown under the first." : "Shown when the tile is large.")
            }
        }
        Section("Days") {
            FlowLayout(spacing: 8) {
                ForEach(StatsRange.choices, id: \.self) { n in
                    ChoicePill("\(n) days", selected: o.range == n) { set("range", "\(n)") }
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func factories(_ o: TileOptions) -> some View {
        Section("Factory") {
            if let fs = data?.factories {
                FlowLayout(spacing: 8) {
                    ChoicePill("All factories", selected: o.factory == nil) { set("factory", nil) }
                    ForEach(fs) { f in ChoicePill(f.name, selected: o.factory == f.id) { set("factory", f.id) } }
                }
                .padding(.vertical, 4)
            } else {
                SkeletonBar(width: 200, height: 12).modifier(Shimmer())
            }
        }
    }

    @ViewBuilder
    private func targets(_ o: TileOptions) -> some View {
        Section {
            if let b = data?.builds {
                FlowLayout(spacing: 8) {
                    ChoicePill("Every target", selected: o.buildTarget == nil) { set("target", nil) }
                    ForEach(BuildStrip.targets(b), id: \.self) { t in ChoicePill(t, selected: o.buildTarget == t) { set("target", t) } }
                }
                .padding(.vertical, 4)
            } else {
                SkeletonBar(width: 200, height: 12).modifier(Shimmer())
            }
        } header: {
            Text("Target")
        } footer: {
            Text("The builds the tile follows.")
        }
    }

    private func pill(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? AnyShapeStyle(Brand.fill(mode)) : AnyShapeStyle(Color.secondary.opacity(0.14)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
