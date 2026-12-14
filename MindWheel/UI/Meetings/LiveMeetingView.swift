import MindWheelCore
import SwiftUI

/// Record a meeting on this phone: it listens to the room, sends each line to the Mac, and keeps going with the
/// screen locked. Stop, and the Mac writes the notes and a summary.
struct LiveMeetingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @Environment(\.replaceScreen) private var replace
    @State private var title = ""
    @State private var note = ""
    private var recorder: LiveMeetingRecorder { .shared }

    var body: some View {
        let s = recorder.state
        ScrollViewReader { proxy in
            List {
                if s.isLive {
                    recording(s)
                    transcript(s)
                    if !s.notes.isEmpty {
                        Section("Your notes") {
                            ForEach(Array(s.notes.enumerated()), id: \.offset) { _, n in Text("• \(n)") }
                        }
                    }
                } else {
                    startSection(s)
                }
            }
            .onChange(of: s.lines.count) { _, n in
                guard n > 0 else { return }
                withAnimation { proxy.scrollTo("line\(n - 1)", anchor: .bottom) }
            }
        }
        .navigationTitle("Record on this phone")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: s.finished) {
            guard let id = s.finished else { return }
            let t = s.title
            recorder.clearFinished()
            replace(.meetingDetail(id: id, title: t.isEmpty ? "Meeting" : t))
        }
    }

    private func startSection(_ s: LiveMeetingState) -> some View {
        Section {
            Text("The phone listens to the room and sends each line to the Mac, which writes the notes and a summary.")
            TextField("Title (optional)", text: $title)
                .submitLabel(.go)
                .onSubmit(start)
            Button(action: start) {
                Text(s.starting ? "Starting…" : "Start recording").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(s.starting)
        } footer: {
            Text("It keeps recording with the screen locked.")
        }
    }

    private func recording(_ s: LiveMeetingState) -> some View {
        Section {
            Label(s.recordingText, systemImage: "record.circle")
                .foregroundStyle(Brand.needsYou)
            if let waiting = recorder.outbox.waitingText {
                Label(waiting, systemImage: "icloud.slash").font(.subheadline).foregroundStyle(.secondary)
            }
            Button {
                Task { await recorder.stop() }
            } label: {
                Text(s.stopping ? "Stopping…" : "Stop and summarise").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(s.stopping)
            TextField("Type a note", text: $note, axis: .vertical)
                .lineLimit(1...5)
            Button("Add note") {
                recorder.note(note)
                note = ""
            }
            .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || s.stopping)
        }
    }

    private func transcript(_ s: LiveMeetingState) -> some View {
        Section("Transcript") {
            if s.lines.isEmpty && s.partial.isEmpty {
                ListEmptyState(text: "Listening… lines appear as people speak.", systemImage: "waveform")
            }
            ForEach(Array(s.lines.enumerated()), id: \.offset) { i, l in Text(l).id("line\(i)") }
            if !s.partial.isEmpty {
                Text(s.partial).foregroundStyle(.secondary)
            }
        }
    }

    private func start() {
        guard !recorder.state.starting else { return }
        let t = title
        Task {
            await recorder.start(app: app, title: t, locale: Locale.current)
            if recorder.state.isLive { title = "" }
        }
    }
}
