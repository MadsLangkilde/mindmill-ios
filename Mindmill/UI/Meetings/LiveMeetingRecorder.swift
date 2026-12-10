import Foundation
import MindmillCore
import Observation

/// A meeting recorded from the phone: the room's speech goes line by line to `meeting.line` (speaker Room), typed
/// notes to `meeting.note`. It outlives the screen, so the user can look elsewhere in the app (or lock the phone)
/// while it records.
@MainActor
@Observable
final class LiveMeetingRecorder {
    static let shared = LiveMeetingRecorder()

    private(set) var state = LiveMeetingState()
    private(set) var outbox = MeetingOutbox()
    @ObservationIgnored private var listener: ContinuousListener?
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var language = ""
    @ObservationIgnored private var pumping = false

    private init() {}

    func start(app: AppModel, title: String, locale: Locale) async {
        if app.voice.active || app.voice.starting {
            app.done("End the voice conversation first: both need the microphone.", error: true)
            return
        }
        guard state.start(title: title) else { return }
        self.app = app
        guard await SpeechListener.authorize() else {
            state.startFailed("Mindmill needs the microphone and speech recognition to record a meeting. Allow them in Settings.")
            tell()
            return
        }
        language = locale.identifier(.bcp47)
        do {
            let r = try await app.call("meeting.start", jsonOf(("scope", app.currentScope), ("title", state.title.isEmpty ? nil : state.title)))
            guard let id = r.text("meeting"), !id.isEmpty else { throw RemoteError(ErrorCode.failed, "The Mac didn't start a meeting.") }
            outbox = MeetingOutbox()
            state.started(id)
        } catch {
            state.startFailed(error.userMessage)
            tell()
            return
        }
        listen(locale: locale)
    }

    func note(_ text: String) {
        guard let t = state.addNote(text) else { return }
        outbox.add(.note, t)
        pump()
    }

    /// Stops recording, sends what's still waiting, and asks the Mac for the summary.
    func stop() async {
        guard let id = state.stop() else { return }
        listener?.stop()
        listener = nil
        AudioSessionManager.shared.deactivate(for: .meeting)
        await flush(within: 10)
        do {
            _ = try await call("meeting.stop", jsonOf(("meeting", id)))
            state.stopped()
        } catch {
            state.stopFailed(error.userMessage)
            tell()
            listen(locale: Locale(identifier: language))
        }
    }

    func clearFinished() { state.clearFinished() }

    private func listen(locale: Locale) {
        let l = ContinuousListener(locale: locale)
        l.onPartial = { [weak self] t in self?.state.heardPartial(t) }
        l.onLine = { [weak self] t in self?.heard(t) }
        l.onProblem = { [weak self] m in
            self?.state.problem(m)
            self?.tell()
        }
        do {
            try AudioSessionManager.shared.activate(for: .meeting)
            try l.start()
            listener = l
        } catch {
            AudioSessionManager.shared.deactivate(for: .meeting)
            state.problem("Couldn't start listening: \(error.localizedDescription) You can still type notes.")
            tell()
        }
    }

    private func heard(_ text: String) {
        guard let t = state.heardLine(text) else { return }
        outbox.add(.line, t)
        pump()
    }

    private func pump() {
        guard !pumping, let id = state.meeting else { return }
        pumping = true
        Task {
            defer { pumping = false }
            while let item = outbox.next() {
                do {
                    switch item.kind {
                    case .line:
                        _ = try await call("meeting.line", jsonOf(("meeting", id), ("text", item.text), ("speaker", "Room"), ("language", language)))
                    case .note:
                        _ = try await call("meeting.note", jsonOf(("meeting", id), ("text", item.text)))
                    }
                    outbox.sent(item.id)
                } catch let e as RemoteError where e.code == ErrorCode.badParams || e.code == ErrorCode.notFound {
                    outbox.drop(item.id)
                    state.problem(e.userMessage)
                    tell()
                } catch {
                    let wait = outbox.failed(item.id)
                    if outbox.shouldTell {
                        state.problem("\(error.userMessage) What's heard waits on the phone and goes when the Mac can be reached.")
                        tell()
                    }
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                }
            }
        }
    }

    private func flush(within seconds: TimeInterval) async {
        let end = Date().addingTimeInterval(seconds)
        pump()
        while !outbox.isEmpty, Date() < end {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func call(_ method: String, _ params: JSONObject) async throws -> JSONObject {
        guard let app else { throw RemoteError(ErrorCode.offline, offlineMessage) }
        return try await app.call(method, params, timeout: 20)
    }

    /// Messages go to the app's notice bar, which shows wherever the user is.
    private func tell() {
        guard let n = state.notice else { return }
        app?.show(n, error: true)
        state.dismissNotice()
    }
}
