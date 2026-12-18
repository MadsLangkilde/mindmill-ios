import MindWheelCore
import SwiftUI

/// While the Mac has been gone a while: a full-screen message over the screen, the one thing allowed to float, with
/// large centred text, the pulse and the buttons. Everything under it stays exactly as it was (scroll, edit mode, text,
/// sheets): its own buttons take taps, and nothing reaches the screen beneath. It fades away when the Mac is back.
struct ConnectionOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var why = false

    var body: some View {
        ZStack {
            if app.overlay.shown {
                ZStack {
                    Rectangle()
                        .fill(Brand.background.opacity(scheme == .dark ? 0.9 : 0.92))
                        .background(.ultraThinMaterial)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {}
                        .accessibilityHidden(true)
                    ScrollView {
                        message
                            .padding(.horizontal, 32)
                            .frame(maxWidth: 420)
                            .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.center)
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.26), value: app.overlay.shown)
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

    private var message: some View {
        let c = app.connection
        let closed: (canStart: Bool, stuck: Bool)? = {
            if case let .macClosed(_, canStart, _, notAnswering) = c.state { return (canStart, notAnswering && canStart) }
            return nil
        }()
        return VStack(spacing: 16) {
            Pulse(color: Brand.accent(app.mode))
            Text(title)
                .font(Typeface.heading(28, relativeTo: .title))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let p = problem {
                Button { withAnimation(.mindwheel) { why.toggle() } } label: {
                    Text(p.message(mac)).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                if why {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(p.tips(mac), id: \.self) { Text("• \($0)").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            VStack(spacing: 10) {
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
            .padding(.top, 12)
            Label("Your changes are kept", systemImage: "checkmark.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .tint(Brand.accent(app.mode))
        .padding(.vertical, 40)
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
            Circle().fill(color.opacity(0.18)).frame(width: 72, height: 72)
                .scaleEffect(on ? 1 : 0.35).opacity(on ? 0 : 0.9)
            Circle().stroke(color.opacity(0.35), lineWidth: 2).frame(width: 52, height: 52)
                .scaleEffect(on ? 1.35 : 0.8).opacity(on ? 0 : 1)
            Circle().fill(color).frame(width: 16, height: 16).shadow(color: color.opacity(0.8), radius: 8)
        }
        .frame(width: 80, height: 80)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { on = true }
        }
        .accessibilityHidden(true)
    }
}
