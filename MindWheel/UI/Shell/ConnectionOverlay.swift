import MindWheelCore
import SwiftUI

/// While the Mac has been gone a moment: a blurred scrim over the screen with a small card, the one thing allowed to
/// float. Everything under it stays exactly as it was (scroll, edit mode, text, sheets); taps don't reach it. It fades
/// away when the Mac is back.
struct ConnectionOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var why = false

    var body: some View {
        ZStack {
            if app.overlay.shown {
                Rectangle()
                    .fill(Brand.background.opacity(0.35))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
                card
                    .padding(28)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .mindwheel, value: app.overlay.shown)
    }

    private var mac: String { app.connection.state.macName ?? app.connection.pairedMacName ?? "the Mac" }

    private var title: String {
        let c = app.connection
        if let s = c.switching { return "Switching to \(s.name)…" }
        if case .restarting(let m, _) = c.restart { return "Restarting MindWheel on \(m)…" }
        switch c.launch {
        case .asking(let m), .starting(let m, _, _): return "Starting MindWheel on \(m)…"
        default: break
        }
        if case .macClosed = c.state { return "MindWheel is closed on \(mac)" }
        return OfflineOverlay.title(mac: mac, everConnected: app.connectedOnce)
    }

    private var problem: ConnectionProblem? {
        switch app.connection.state {
        case let .reconnecting(_, p, _, _, _), let .unreachable(_, p, _, _): return p
        default: return nil
        }
    }

    private var card: some View {
        let c = app.connection
        let closed: (canStart: Bool, stuck: Bool)? = {
            if case let .macClosed(_, canStart, _, notAnswering) = c.state { return (canStart, notAnswering && canStart) }
            return nil
        }()
        return VStack(spacing: 14) {
            Pulse(color: Brand.accent(app.mode))
            Text(title)
                .font(Typeface.heading(19, relativeTo: .headline))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let p = problem {
                Button { withAnimation(.mindwheel) { why.toggle() } } label: {
                    Text(p.message(mac)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                if why {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(p.tips(mac), id: \.self) { Text("• \($0)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            VStack(spacing: 8) {
                if let closed, closed.canStart, !closed.stuck {
                    Button { c.startMac() } label: { Text("Start MindWheel").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                } else if canRestartMindWheel(c.active, c.state) {
                    RestartMindWheelButton(short: true, prominent: true)
                }
                Button { closed != nil ? c.connectNow() : c.retryNow() } label: { Text("Retry now").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button { app.showingMacPicker = true } label: { Text("Choose another MindWheel").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderless)
            }
            .controlSize(.large)
            Label("Your changes are kept", systemImage: "checkmark.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .tint(Brand.accent(app.mode))
        .padding(22)
        .frame(maxWidth: 360)
        .glass(radius: 26, accent: Brand.accent(app.mode))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// A calm ring that breathes while it reconnects.
private struct Pulse: View {
    let color: Color
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 2).frame(width: 34, height: 34)
                .scaleEffect(on ? 1.35 : 0.9).opacity(on ? 0 : 1)
            Circle().fill(color).frame(width: 10, height: 10).shadow(color: color.opacity(0.8), radius: 6)
        }
        .frame(width: 48, height: 48)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { on = true }
        }
        .accessibilityHidden(true)
    }
}
