import MindWheelCore
import SwiftUI

/// Lays children out in rows, wrapping whole children to the next row: chips and pills never scroll sideways and are
/// never cut off.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = fitted(s, width)
            if x > 0, x + size.width > width {
                y += line + lineSpacing
                x = 0
                line = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    /// A child at its ideal size, or wrapped to the row's width when wider; never stretched taller.
    private func fitted(_ s: LayoutSubview, _ width: CGFloat) -> CGSize {
        let ideal = s.sizeThatFits(.unspecified)
        if ideal.width <= width { return ideal }
        return s.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for s in subviews {
            let size = fitted(s, bounds.width)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += line + lineSpacing
                x = bounds.minX
                line = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

/// Buttons that wrap as whole pills, each showing its title.
struct ButtonRow<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        FlowLayout { content }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.bordered)
    }
}

/// A row of chips that wraps.
struct ChipRow: View {
    let items: [String]
    var color: Color = .secondary
    var onTap: ((String) -> Void)?

    var body: some View {
        FlowLayout {
            ForEach(items, id: \.self) { t in
                Chip(text: t, color: color)
                    .onTapGesture { onTap?(t) }
            }
        }
    }
}

struct Chip: View {
    let text: String
    var color: Color = .secondary
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct StatusChip: View {
    let text: String
    let status: ItemStatus

    var body: some View { Chip(text: text, color: status.color) }
}

/// A list's empty state: at the top, never centred.
struct ListEmptyState: View {
    let text: String
    var systemImage: String = "tray"
    var detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }
}

/// A request that failed: the sentence and Retry.
struct ErrorRetry: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou)
            Button("Retry", action: retry).buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

enum Load<T> {
    case loading
    case loaded(T)
    case failed(String)

    var value: T? { if case .loaded(let v) = self { return v }; return nil }
}

/// Loads something from the Mac, again on `index.changed`, when `trigger` changes and on pull to refresh, and shows
/// a placeholder, the content, or the failure with Retry. Everything is top-aligned. A place on screen (where
/// `Loading` is written, and its `key`) starts from what it showed last, while it loads again. Reloads asked for while
/// one runs wait for it and then run once, so a stream of changes (a session talking live) never keeps it from loading.
struct Loading<T, Content: View>: View {
    @Environment(AppModel.self) private var app
    let key: String
    let trigger: AnyHashable
    let site: String
    let load: @MainActor () async throws -> T
    @ViewBuilder let content: (T, @escaping () async -> Void) -> Content
    @State private var value: T?
    @State private var valueKey: String?
    @State private var failure: String?
    @State private var reloads = Reloads()

    init(key: String = "", trigger: AnyHashable = 0, fileID: String = #fileID, line: Int = #line,
         load: @escaping @MainActor () async throws -> T,
         @ViewBuilder content: @escaping (T, @escaping () async -> Void) -> Content) {
        self.key = key
        self.trigger = trigger
        site = "\(fileID):\(line)"
        self.load = load
        self.content = content
    }

    private var cacheKey: String { "\(site)|\(key)" }

    var body: some View {
        let shown: T? = valueKey == key ? value : (app.lastLoaded[cacheKey] as? T) ?? value
        Group {
            if let shown {
                content(shown, reload)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if let failure {
                            ErrorRetry(message: failure) { Task { await reload() } }
                                .padding(.horizontal, 16)
                                .background(.bar)
                        }
                    }
            } else if let failure {
                List { ErrorRetry(message: failure) { Task { await reload() } } }
            } else {
                List {
                    ForEach(0..<4, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Loading a title here").font(.headline)
                            Text("And a line under it that says more").font(.subheadline)
                        }
                        .redacted(reason: .placeholder)
                    }
                }
            }
        }
        .refreshable { await reload() }
        .task(id: "\(key)#\(trigger)#\(app.refresh)") { reloads.ask(fetch) }
    }

    func reload() async { await reloads.ask(fetch).value }

    private func fetch() async {
        let k = key
        let place = cacheKey
        do {
            let v = try await load()
            app.lastLoaded[place] = v
            value = v
            valueKey = k
            failure = nil
        } catch {
            if !error.isCancellation { failure = error.userMessage }
        }
    }
}

extension View {
    /// Counts up `tick` when one of the Mac's events `names` comes: a burst of them (a session talking) is one count,
    /// at most every `every` seconds, so the screen loads again once instead of over and over.
    func reload(on names: Set<String>, tick: Binding<Int>, every: TimeInterval = 2) -> some View {
        modifier(ReloadOnEvents(names: names, tick: tick, every: every))
    }
}

private struct ReloadOnEvents: ViewModifier {
    @Environment(AppModel.self) private var app
    let names: Set<String>
    @Binding var tick: Int
    let every: TimeInterval
    @State private var batch: Coalesce?

    func body(content: Content) -> some View {
        content.task {
            let b = batch ?? Coalesce(every: every)
            batch = b
            defer { b.cancel() }
            for await (name, _) in app.events.stream() where names.contains(name) {
                b.ask { tick += 1 }
            }
        }
    }
}

/// Messages for the user, in the layout under the top bar: never floating over the content.
struct NoticeBar: View {
    @Environment(AppModel.self) private var app
    var go: (Route) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let n = app.notice { bar(n) }
        }
        .animation(.default, value: app.notice)
    }

    private func bar(_ n: Notice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: n.error ? "exclamationmark.circle" : "info.circle")
                .foregroundStyle(n.error ? Brand.needsYou : Brand.accent)
            Text(n.text).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let a = n.action, let r = n.route {
                Button(a) { app.dismissNotice(); go(r) }.buttonStyle(.borderless).fontWeight(.semibold)
            }
            Button { app.dismissNotice() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// A header over a group of rows, with an optional count.
struct SectionTitle: View {
    let text: String
    var count: Int?

    var body: some View {
        HStack {
            Text(text)
            if let count { Text("\(count)").foregroundStyle(.secondary) }
        }
    }
}

/// A count badge for what needs the user.
struct NeedsYouBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Brand.needsYou, in: Capsule())
                .accessibilityLabel("\(count) need you")
        }
    }
}

extension Date {
    var shortText: String { formatted(date: .abbreviated, time: .shortened) }
}
