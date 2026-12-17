import MindWheelCore
import SwiftUI

/// Customise…: per mode, which places fill the three tab slots (drag; whatever isn't a tab is in More), its Home, and
/// in Build the strips at the top of Factories and Work. Kept on this phone, per Mac.
struct CustomiseView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.switchMode) private var switchMode
    @State private var picked: Mode?

    var body: some View {
        let mode = picked ?? navigator.state.mode
        let sections = app.structure.sections(mode)
        let slots = app.bar(mode).dropFirst().dropLast().map(\.id)
        let pickable = TabLayout.pickable(mode, sections: sections)
        let order = slots.compactMap { id in pickable.first { $0.id == id } } + pickable.filter { !slots.contains($0.id) }
        List {
            Section {
                Picker("Mode", selection: Binding(get: { mode }, set: { picked = $0 })) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                fixed(.phone(.home))
                ForEach(Array(order.enumerated()), id: \.element.id) { i, p in
                    HStack(spacing: 12) {
                        Image(systemName: p.symbol).foregroundStyle(i < TabLayout.slots ? Brand.accent(mode) : .secondary).frame(width: 28)
                        Text(p.title)
                        Spacer(minLength: 8)
                        Text(i < TabLayout.slots ? "Tab \(i + 2)" : "In More").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onMove { from, to in
                    var ids = order.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    app.setTabs(mode, Array(ids.prefix(TabLayout.slots)))
                }
                fixed(.phone(.more))
            } header: {
                Text("\(mode.title) tabs")
            } footer: {
                Text("Drag to order: the first three are tabs, the rest are listed in More. Home and More always stay.")
            }
            Section {
                Button("Lay out \(mode.title) Home…") {
                    switchMode(mode)
                    navigator.select(NavState.home, root: .home)
                    app.homeEditing = true
                }
                Button("Reset \(mode.title) Home to default") {
                    var l = app.home(mode)
                    l.reset()
                    app.setHome(l)
                }
                .disabled(app.home(mode).isStandard)
            } header: {
                Text("\(mode.title) Home")
            } footer: {
                Text("On Home, Edit or a long press on a tile moves, resizes, removes and adds tiles.")
            }
            if mode == .build {
                Section {
                    stripRows("Factories", .factoriesStrip)
                    stripRows("Work", .workStrip)
                    Button("Show every strip tile again") {
                        app.setStrip(.factoriesStrip, StripLayout())
                        app.setStrip(.workStrip, StripLayout())
                    }
                    .disabled(app.strip(.factoriesStrip).isStandard && app.strip(.workStrip).isStandard)
                } header: {
                    Text("Strips")
                } footer: {
                    Text("The small tiles at the top of Factories and Work. Edit beside them reorders and hides them.")
                }
            }
            Section {
                Button("Reset \(mode.title) tabs to default") { app.setTabs(mode, TabLayout.defaults(mode)) }
                    .disabled(slots == TabLayout.defaults(mode))
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Customise")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Brand.accent(mode))
    }

    private func fixed(_ p: PhonePlace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.symbol).foregroundStyle(.secondary).frame(width: 28)
            Text(p.title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Image(systemName: "lock").imageScale(.small).foregroundStyle(.secondary).accessibilityLabel("Always a tab")
        }
        .moveDisabled(true)
    }

    private func stripRows(_ title: String, _ kind: PhoneLayouts.Kind) -> some View {
        let s = app.strip(kind)
        return HStack {
            Text(title)
            Spacer(minLength: 8)
            Picker(title, selection: Binding(get: { s.rows }, set: { n in
                var c = app.strip(kind)
                c.setRows(n)
                app.setStrip(kind, c)
            })) {
                Text("One row").tag(1)
                Text("Two rows").tag(2)
            }
            .labelsHidden()
        }
    }
}
