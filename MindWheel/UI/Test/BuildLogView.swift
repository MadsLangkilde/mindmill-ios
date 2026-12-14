import MindWheelCore
import SwiftUI

/// What building and testing a delivery printed (`test.log`): the first error on top, then the log, monospaced and
/// selectable, starting at its end. While it still builds it follows the output every 3 seconds, and stays at the end
/// when it was there. Long lines scroll sideways inside the log, never the screen.
struct BuildLogView: View {
    @Environment(AppModel.self) private var app
    let delivery: String
    let title: String
    @State private var log: BuildLog?
    @State private var error: String?
    @State private var loading = false
    @State private var atEnd = true

    private var building: Bool { TestBuilds.shared.list.items.contains { $0.id == delivery && $0.isBuilding } }
    private var live: Bool { log?.live == true || (log == nil && building) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if loading && log == nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Getting the build log from \(app.connection.pairedMacName ?? "the Mac")…").font(.subheadline)
                    ProgressView().progressViewStyle(.linear)
                }
            } else if log?.live == true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Still building: this follows what it prints.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error {
                VStack(alignment: .leading, spacing: 6) {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.needsYou)
                    Button("Try again") { Task { await load() } }.buttonStyle(.bordered)
                }
                .font(.subheadline)
            }
            if let first = log?.firstError {
                VStack(alignment: .leading, spacing: 4) {
                    Text("First error").font(.caption.weight(.semibold))
                    Text(verbatim: first).font(.subheadline.monospaced()).textSelection(.enabled)
                }
                .foregroundStyle(Brand.needsYou)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.needsYou.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }
            if let log {
                if log.log.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ListEmptyState(text: log.live ? "Nothing printed yet." : "The build printed nothing.", systemImage: "text.alignleft")
                } else {
                    output(log.log)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: delivery) { await load() }
        .task(id: live) {
            guard live else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { break }
                await load()
            }
        }
    }

    private func output(_ text: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                        .padding(12)
                    Color.clear.frame(height: 1).id("end")
                        .onAppear { atEnd = true }
                        .onDisappear { atEnd = false }
                }
            }
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 10))
            .onAppear { proxy.scrollTo("end", anchor: .bottomLeading) }
            .onChange(of: text) { if atEnd { proxy.scrollTo("end", anchor: .bottomLeading) } }
        }
        .padding(.bottom, 8)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            log = BuildLog.parse(try await app.call("test.log", jsonOf(("delivery", delivery)), timeout: 60))
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.userMessage
        }
    }
}
