import MindWheelCore
import SwiftUI

/// Settings → Update MindWheel: the version the Mac runs, and whether a newer one is out, with its notes and Update.
/// It looks when the screen opens, and again with Check now.
struct UpdateMindWheelView: View {
    @Environment(AppModel.self) private var app
    @State private var confirming: MacUpdate.Release?

    private var updates: MacUpdates { app.updates }
    private var mac: String { app.connection.pairedMacName ?? "the Mac" }

    var body: some View {
        Form {
            Section {
                LabeledContent("Running on \(mac)", value: updates.check?.running ?? app.connection.lastHello?.appVersion ?? "–")
                if updates.checking && updates.check == nil {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for a newer MindWheel…").foregroundStyle(.secondary) }
                } else if let e = updates.checkError {
                    ErrorRetry(message: e) { Task { await updates.refresh() } }
                } else if let c = updates.check {
                    Text(c.headline).font(.headline).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let c = updates.check, let latest = c.latest {
                Section {
                    if let t = latest.title { Text(t).font(.subheadline.weight(.semibold)) }
                    if latest.beta { Chip(text: "Beta", color: Brand.accent(app.mode)) }
                    ForEach(Array(latest.notes.enumerated()), id: \.offset) { _, n in
                        Label { Text(n).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "sparkle").foregroundStyle(Brand.accent(app.mode)) }
                            .font(.subheadline)
                    }
                    if c.canInstall {
                        Button { confirming = latest } label: { Text("Update").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(updates.flow.showsScreen)
                    } else {
                        Text(c.reason ?? "This MindWheel can't update itself from the phone. Update it on \(mac).")
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("What's new")
                }
            }
            Section {
                Button {
                    Task { await updates.refresh() }
                } label: {
                    HStack {
                        Label("Check now", systemImage: "arrow.clockwise")
                        if updates.checking { Spacer(); ProgressView().controlSize(.small) }
                    }
                }
                .disabled(updates.checking)
            } footer: {
                Text("MindWheel on \(mac) downloads the update, checks it, installs it and restarts. The phone reconnects by itself.")
            }
        }
        .navigationTitle("Update MindWheel")
        .navigationBarTitleDisplayMode(.inline)
        .task { await updates.refresh() }
        .refreshable { await updates.refresh() }
        .alert("Update MindWheel to \(confirming?.version ?? "")?", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
               presenting: confirming) { r in
            Button("Update") { updates.install(r.version) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(MacUpdate.confirmation(mac: mac))
        }
    }
}

/// An update on its way, over the whole screen: the step, a bar while it downloads, then "Restarting MindWheel…",
/// and at the end "MindWheel is updated to X" with Done, or what went wrong in plain words with Try again.
struct UpdateProgressView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var updates: MacUpdates { app.updates }

    var body: some View {
        let f = updates.flow
        ZStack {
            ModeBackdrop(mode: app.mode)
            VStack(spacing: 20) {
                Spacer(minLength: 20)
                icon(f.step)
                Text(f.title)
                    .font(Typeface.heading(28, relativeTo: .title))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                detail(f.step)
                if case .running(let p) = f.step, p.phase == .downloading {
                    if let x = p.fraction {
                        ProgressView(value: x).progressViewStyle(.linear).tint(Brand.accent(app.mode))
                        Text(verbatim: "\(Int((x * 100).rounded())) %").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(Brand.accent(app.mode))
                    }
                }
                buttons(f.step)
                    .padding(.top, 8)
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: 440)
            .animation(.motion(reduceMotion), value: f)
        }
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private func icon(_ s: UpdateFlow.Step) -> some View {
        switch s {
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(Brand.done)
                .transition(.scale.combined(with: .opacity))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 56)).foregroundStyle(Brand.needsYou)
        default:
            BrandMark(size: 64)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 6).repeatForever(autoreverses: false), value: spin)
                .onAppear { spin = true }
        }
    }

    @State private var spin = false

    @ViewBuilder
    private func detail(_ s: UpdateFlow.Step) -> some View {
        let mac = app.connection.pairedMacName ?? "the Mac"
        switch s {
        case .running(let p) where !p.message.isEmpty && p.phase != .downloading:
            Text(p.message).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        case .starting, .running(_):
            Text("MindWheel on \(mac) is getting the update.").foregroundStyle(.secondary).multilineTextAlignment(.center)
        case .restarting:
            Text("The phone reconnects by itself when MindWheel is back. Sessions that were working carry on when you send them a message.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        case .done:
            Text("Connected to \(mac) again.").foregroundStyle(.secondary)
        case .failed(_, let m):
            Text(m).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder
    private func buttons(_ s: UpdateFlow.Step) -> some View {
        switch s {
        case .done:
            Button { updates.close() } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
        case .failed:
            VStack(spacing: 10) {
                Button { updates.tryAgain() } label: { Text("Try again").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button { updates.close() } label: { Text("Close").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
        default:
            ProgressView().controlSize(.large)
        }
    }
}
