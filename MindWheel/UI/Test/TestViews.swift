import MindWheelCore
import SwiftUI

/// What the phone can do with a delivery: install an ad hoc build, open TestFlight, a page or a preview.
struct DeliveryButtons: View {
    @Environment(\.navigate) private var navigate
    @Environment(\.openURL) private var openURL
    let delivery: Delivery

    var body: some View {
        switch delivery.action {
        case .installLink(let u):
            VStack(alignment: .leading, spacing: 4) {
                Button { openURL(u) } label: { Label("Install", systemImage: "arrow.down.app") }.buttonStyle(.borderedProminent)
                Text("iOS asks to install it. Away from home, keep Tailscale on.").font(.caption).foregroundStyle(.secondary)
            }
        case .testFlight(let u):
            VStack(alignment: .leading, spacing: 4) {
                Button { openURL(u) } label: { Label("Open TestFlight", systemImage: "airplane") }.buttonStyle(.borderedProminent)
                Text("TestFlight shows the build once Apple has processed it, usually within 15–30 minutes.").font(.caption).foregroundStyle(.secondary)
            }
        case .web(let u):
            ButtonRow {
                Button { navigate(.web(title: delivery.title, url: u.absoluteString, preview: false)) } label: { Label("Open", systemImage: "safari") }
                Button("Open in Safari") { openURL(u) }
            }
        case .external(let u):
            Button { openURL(u) } label: { Label("Open", systemImage: "arrow.up.right.square") }.buttonStyle(.bordered)
        case .preview:
            Button { navigate(.web(title: delivery.title, url: PreviewURL.make(delivery: delivery.id).absoluteString, preview: true)) } label: {
                Label("Open preview", systemImage: "eye")
            }
            .buttonStyle(.borderedProminent)
        case .otherPlatform(let why):
            Text(why).font(.caption).foregroundStyle(.secondary)
        }
    }
}
