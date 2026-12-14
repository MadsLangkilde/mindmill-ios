import MindWheelCore
import SwiftUI
import WebKit

/// Markdown with its Mermaid diagrams drawn (tap one to open it large and zoom) instead of shown as code.
struct MarkdownWithDiagrams: View {
    let markdown: String
    let title: String
    var large = false

    var body: some View {
        let parts = Diagrams.split(markdown)
        let count = parts.filter { if case .diagram = $0 { return true }; return false }.count
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                switch p {
                case .text(let t):
                    MarkdownText(text: t).font(large ? .body : .subheadline)
                case .diagram(let source, let index):
                    DiagramCard(source: source, title: Diagrams.title(title, index: index, count: count))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A diagram drawn to fit, as a card; tapping it, or Open larger, opens it on the whole screen.
struct DiagramCard: View {
    @Environment(\.navigate) private var navigate
    let source: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DiagramWeb(source: source, thumb: true)
                .frame(height: 240)
                .frame(maxWidth: .infinity)
                .overlay { Color.clear.contentShape(Rectangle()).onTapGesture(perform: open) }
                .accessibilityLabel("Open the diagram larger")
                .accessibilityAddTraits(.isButton)
            Button("Open larger", action: open).buttonStyle(.borderless)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func open() { navigate(.diagram(title: title, source: source)) }
}

/// A diagram on the whole screen: pinch or use the buttons to zoom, drag to move.
struct DiagramView: View {
    let title: String
    let source: String

    var body: some View {
        DiagramWeb(source: source, thumb: false)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// The page the Mac shows for a diagram, drawn by Mermaid in a web view.
struct DiagramWeb: UIViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    let source: String
    let thumb: Bool

    final class Coordinator {
        var html = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        w.isOpaque = false
        w.backgroundColor = .clear
        w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false
        w.scrollView.bounces = false
        w.scrollView.showsVerticalScrollIndicator = false
        w.scrollView.showsHorizontalScrollIndicator = false
        w.scrollView.pinchGestureRecognizer?.isEnabled = false
        if thumb { w.isUserInteractionEnabled = false }
        return w
    }

    func updateUIView(_ w: WKWebView, context: Context) {
        let html = Diagrams.page(source, dark: scheme == .dark, thumb: thumb)
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        w.loadHTMLString(html, baseURL: URL(string: "https://mindwheel.local/"))
    }
}
