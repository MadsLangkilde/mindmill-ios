import MindWheelCore
import Observation
import SwiftUI

/// Live voice in a session or a new chat: through the Mac's voice API (`app.voice` with `session` or `newSession`)
/// when the Mac has one, so the voice model talks and the session works; otherwise the phone's own live chat
/// (`chat`). Also keeps the Mac's voice settings as last heard (`voice.config`, `voice.changed`) for showing which
/// voice the next conversation uses.
@MainActor
@Observable
final class LiveVoice {
    enum Kind { case api, phone }

    let chat: LiveChat
    /// The Mac's voice settings as last heard; nil until asked.
    private(set) var config: VoiceConfig?

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let audio = PhoneAudio()
    @ObservationIgnored private var started: ((String) -> Void)?
    @ObservationIgnored private var newScope: String?
    @ObservationIgnored private var lastMac: String?
    @ObservationIgnored private var wasConnected = false

    init(app: AppModel) {
        self.app = app
        let device = PhoneKeylessDevice(audio: audio) { [weak app] in app?.settings.voiceIdentifier }
        device.turnPauseMs = { [weak app] in app?.settings.turnPauseMs ?? LiveChatMachine.pauseMs }
        chat = LiveChat(call: { [unowned app] m, p in try await app.call(m, p) }, device: device)
        chat.turnPauseMs = { [weak app] in app?.settings.turnPauseMs ?? LiveChatMachine.pauseMs }
        chat.speechLocale = { [weak app] mac in app?.speechLocale(mac: mac) ?? VoiceConfig.locale(for: mac) }
        lastMac = app.connection.active?.fingerprint
        wasConnected = app.connection.state.isConnected
        app.voice.onSessionFallback = { [weak self] id, why in
            guard let self else { return }
            self.chat.startInSession(id)
            self.app.problem(why)
        }
        app.voice.onNewSessionFallback = { [weak self] spec, why in
            guard let self else { return }
            self.chat.startNew(spec, scope: self.newScope, started: self.handOver(self.started))
            self.app.problem(why)
        }
        chat.onDelivery = { id, text, state in SessionChats.shared.model(id).adopt(text, state: state) }
        app.voice.onUserSaid = { id, text in SessionChats.shared.model(id).adopt(text, state: .sent) }
        app.voice.onSessionStarted = { [weak self] id in
            self?.started?(id)
            self?.started = nil
        }
        Task { [weak self] in
            guard let stream = self?.app.events.stream() else { return }
            for await (name, data) in stream {
                guard let self else { return }
                self.handle(name, data)
            }
        }
        observeConnection()
    }

    /// Which live voice runs for `target`, if one does.
    func here(_ target: LiveChatTarget) -> Kind? {
        let v = app.voice!
        let voiceOn = v.active || v.starting
        switch target {
        case .session(let id):
            if voiceOn && v.session == id { return .api }
            if chat.active && chat.session == id { return .phone }
        case .newSession:
            if voiceOn && v.newSession != nil && v.session == nil { return .api }
            if chat.active && chat.fromNew { return .phone }
        }
        return nil
    }

    /// Why live voice can't start now, if it can't.
    var refusal: String? {
        if LiveMeetingRecorder.shared.state.isLive || LiveMeetingRecorder.shared.state.starting {
            return "A meeting is recording on the phone. Stop it first: both need the microphone."
        }
        if app.voice.active && app.voice.session == nil && app.voice.newSession == nil {
            return "End the voice conversation first: both need the microphone."
        }
        return nil
    }

    /// Talks live in `target`: through the Mac's voice API when it has one and the phone isn't set to its own voice;
    /// otherwise, or when that doesn't start, with the phone's own speech. `started` gets a new session's id.
    func start(_ target: LiveChatTarget, started: @escaping (String) -> Void = { _ in }) {
        if let r = refusal {
            app.problem(r)
            return
        }
        end()
        Task {
            guard await SpeechListener.authorize() else {
                app.problem("MindWheel needs the microphone and speech recognition to talk live. Allow them in Settings.")
                return
            }
            let c = (try? await fetchConfig()) ?? config
            if c?.engine == .api && !app.settings.keylessOnly {
                switch target {
                case .session(let id):
                    await app.voice.begin(scope: app.currentScope, keylessOnly: false, session: id)
                case .newSession(let params):
                    self.started = started
                    newScope = params.string("scope")
                    await app.voice.begin(scope: newScope, keylessOnly: false, newSession: NewSessionSpec.parse(params))
                }
                if app.voice.active { return }
                self.started = nil
                if let n = app.voice.notice { app.problem("The voice API didn't start, so the phone's own voice is used: \(n)") }
                app.voice.dismissNotice()
            }
            switch target {
            case .session(let id):
                chat.startInSession(id)
            case .newSession(let params):
                newScope = params.string("scope")
                chat.startNew(NewSessionSpec.parse(params), scope: newScope, started: handOver(started))
            }
        }
    }

    /// Ends live voice, whichever kind runs.
    func end() {
        if app.voice.session != nil || app.voice.newSession != nil { app.voice.end() }
        started = nil
        chat.end()
    }

    @discardableResult
    func fetchConfig() async throws -> VoiceConfig {
        let c = VoiceConfig.parse(try await app.call("voice.config"))
        config = c
        return c
    }

    /// Which voice the next conversation uses.
    var engineLabel: String? { config?.engineLabel(keylessOnly: app.settings.keylessOnly) }

    private func handOver(_ started: ((String) -> Void)?) -> (String) -> Void {
        { [weak self] id in
            started?(id)
            self?.chat.handedOver()
        }
    }

    private func handle(_ name: String, _ data: JSONObject) {
        switch name {
        case "session.changed":
            chat.onSessionChanged(data.text("id"))
        case "voice.changed":
            let c = VoiceConfig.parse(data)
            config = c
            app.voice.configChanged(c)
        default:
            break
        }
    }

    private func observeConnection() {
        withObservationTracking {
            _ = app.connection.state
            _ = app.connection.pairings
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.connectionChanged()
                self?.observeConnection()
            }
        }
    }

    private func connectionChanged() {
        let mac = app.connection.active?.fingerprint
        let connected = app.connection.state.isConnected
        if mac != lastMac {
            lastMac = mac
            config = nil
            end()
        } else if wasConnected && !connected {
            end()
        }
        if connected && !wasConnected { Task { try? await fetchConfig() } }
        wasConnected = connected
    }
}
