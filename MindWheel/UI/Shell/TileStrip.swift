import MindWheelCore
import SwiftUI

/// One small tile in a strip: a number or a word in large type, what it is, and where tapping leads.
struct StripTile: Identifiable {
    let id: String
    let title: String
    let value: String
    var detail: String?
    var status: ItemStatus = .idle
    let route: Route
}

/// The small tiles at the top of Factories and Work, in one row or two. Edit (in its heading) reorders them by drag,
/// hides and shows them, and picks the rows, as Home's edit mode does; kept per mode and Mac like Home.
struct TileStripSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.horizontalSizeClass) private var sizeClass
    let kind: PhoneLayouts.Kind
    let title: String
    let tiles: [StripTile]
    @State private var editing = false
    @State private var dragging: String?

    private var columns: Int { sizeClass == .regular ? 4 : 2 }

    var body: some View {
        let strip = app.strip(kind)
        let ids = tiles.map(\.id)
        let byId = Dictionary(tiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = (editing ? strip.shown(ids) : strip.visible(ids, columns: columns)).compactMap { byId[$0] }
        Section {
            if tiles.isEmpty {
                Text("Nothing to show here yet.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 10) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                        tile(t, faded: editing && i >= strip.rows * columns)
                            .modifier(StripEditing(id: t.id, kind: kind, ids: ids, editing: editing, dragging: $dragging))
                    }
                }
                .animation(.spring(duration: 0.3), value: list.map(\.id))
                if editing { editControls(strip, ids: ids, byId: byId) }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 8)
                if !tiles.isEmpty {
                    Button(editing ? "Done" : "Edit") { withAnimation { editing.toggle() } }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .sensoryFeedback(.impact(weight: .light), trigger: dragging) { _, new in new != nil }
    }

    private func tile(_ t: StripTile, faded: Bool) -> some View {
        Button { if !editing { navigate(t.route) } } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle().fill(t.status == .idle ? Color.secondary.opacity(0.5) : t.status.color).frame(width: 7, height: 7)
                    Text(t.title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                Text(t.value).font(.title2.bold()).foregroundStyle(t.status == .needsYou ? Brand.needsYou : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = t.detail {
                    Text(d).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .opacity(faded ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(t.title): \(t.value)" + (t.detail.map { ", \($0)" } ?? ""))
    }

    private func editControls(_ strip: StripLayout, ids: [String], byId: [String: StripTile]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 8) {
                ChoicePill("One row", selected: strip.rows == 1) { set { $0.setRows(1) } }
                ChoicePill("Two rows", selected: strip.rows == 2) { set { $0.setRows(2) } }
            }
            let hidden = strip.hiddenOf(ids).compactMap { byId[$0] }
            if !hidden.isEmpty {
                Text("Hidden").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(hidden) { t in
                        Button { set { $0.show(t.id) } } label: { Label(t.title, systemImage: "plus") }
                            .buttonStyle(.bordered)
                    }
                }
            }
            Text("Drag to reorder. Only the first \(strip.rows * columns) show.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func set(_ change: (inout StripLayout) -> Void) {
        var s = app.strip(kind)
        change(&s)
        withAnimation { app.setStrip(kind, s) }
    }
}

/// A strip tile in edit mode: a remove badge, and drag to move it.
private struct StripEditing: ViewModifier {
    @Environment(AppModel.self) private var app
    let id: String
    let kind: PhoneLayouts.Kind
    let ids: [String]
    let editing: Bool
    @Binding var dragging: String?

    func body(content: Content) -> some View {
        if editing {
            content
                .overlay(alignment: .topLeading) {
                    Button {
                        var s = app.strip(kind)
                        s.hide(id)
                        withAnimation { app.setStrip(kind, s) }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.secondary)
                            .font(.title3)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: -10, y: -10)
                    .accessibilityLabel("Hide")
                }
                .onDrag {
                    dragging = id
                    return NSItemProvider(object: id as NSString)
                }
                .onDrop(of: [.text], delegate: StripDrop(target: id, kind: kind, ids: ids, app: app, dragging: $dragging))
        } else {
            content
        }
    }
}

private struct StripDrop: DropDelegate {
    let target: String
    let kind: PhoneLayouts.Kind
    let ids: [String]
    let app: AppModel
    @Binding var dragging: String?

    func dropEntered(info: DropInfo) {
        guard let d = dragging, d != target else { return }
        Task { @MainActor in
            var s = app.strip(kind)
            s.move(d, onto: target, available: ids)
            withAnimation(.spring(duration: 0.3)) { app.setStrip(kind, s) }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}
