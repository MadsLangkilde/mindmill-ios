import Foundation
import MindWheelCore
import Network
import Observation
import Speech
import UIKit

/// A message for the user, in the layout under the top bar; `route` is where `action` leads.
struct Notice: Equatable, Identifiable {
    var id = UUID()
    var text: String
    var action: String?
    var route: Route?
    var error = false
}

/// A yes-or-no the Mac asked before a risky action.
@MainActor
@Observable
final class ConfirmationBroker {
    struct Question: Identifiable {
        let id = UUID()
        let text: String
        fileprivate let answer: (Bool) -> Void
    }

    private(set) var pending: Question?

    func ask(_ text: String) async -> Bool {
        await withCheckedContinuation { c in
            var done = false
            pending = Question(text: text) { yes in
                guard !done else { return }
                done = true
                c.resume(returning: yes)
            }
        }
    }

    func answer(_ yes: Bool) {
        let q = pending
        pending = nil
        q?.answer(yes)
    }
}

/// Fans the Mac's events out to every screen that listens.
@MainActor
final class EventHub {
    private var listeners: [UUID: AsyncStream<(String, JSONObject)>.Continuation] = [:]

    func stream() -> AsyncStream<(String, JSONObject)> {
        let id = UUID()
        return AsyncStream { c in
            listeners[id] = c
            c.onTermination = { [weak self] _ in Task { @MainActor in self?.listeners[id] = nil } }
        }
    }

    func send(_ name: String, _ data: JSONObject) { listeners.values.forEach { $0.yield((name, data)) } }
}

@MainActor
@Observable
final class AppModel {
    let store: PairingStore
    let connection: RemoteConnection
    let confirmations = ConfirmationBroker()
    @ObservationIgnored let events = EventHub()
    @ObservationIgnored private(set) var actions: ActionRunner!
    /// Other people's MindWheels: joined before, nearby, and a connection to each (`GuestsSupport.swift`).
    @ObservationIgnored private(set) lazy var guests: Guests = makeGuests()
    @ObservationIgnored private(set) lazy var finder = MindWheelFinder(app: self)
    private(set) var voice: VoiceConversation!
    /// Live voice in a session or a new chat, and the Mac's voice settings (`LiveVoice.swift`).
    @ObservationIgnored private(set) lazy var live = LiveVoice(app: self)
    @ObservationIgnored private let phoneAudio = PhoneAudio()
    @ObservationIgnored private let monitor = NWPathMonitor()

    private(set) var settings: AppSettings
    /// What Home's Ask MindWheel card hands to the Ask MindWheel screen it opens: the words to send, or to talk.
    var askHandoff: AskHandoff?
    /// Bumps on `index.changed` and on reconnect: screens reload their lists.
    private(set) var refresh = 0
    private(set) var notice: Notice?
    /// What each place on screen loaded last, so going back to it shows that at once while it loads again.
    @ObservationIgnored let lastLoaded = LastLoaded()
    @ObservationIgnored private var boards: [String: FactoryBoardSource] = [:]
    private(set) var reviewCards: [JSONObject] = []
    private(set) var structure = AppStructure.default()
    /// The brain's usage limits as the Mac last reported them; nil from a Mac without `usage.get`.
    private(set) var usage: Usage?
    var assistantSession: String?
    /// Opened from a notice or notification: the root view moves there.
    var pendingRoute: Route?
    /// A pairing link opened from outside, for the pairing screen.
    var pendingInvite: String?
    /// The APNs device token, once iOS gives one; sent to each Mac with `push.register`.
    @ObservationIgnored var pushToken: String?
    var pushRegistered = false
    /// The delivery the user asked to install from a review card: it opens as soon as the Mac sends it.
    @ObservationIgnored var awaitingInstall: String?

    @ObservationIgnored private var catalog: (actions: [ActionInfo], areas: [String])?
    @ObservationIgnored private var wasConnected = false
    @ObservationIgnored private var lastActive: String?

    init() {
        store = PairingStore(secrets: KeychainStore(), plain: DefaultsStore())
        settings = store.loadSettings()
        connection = RemoteConnection(store: store)
        connection.helloExtras = jsonOf(("app", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"))
        actions = ActionRunner(call: { [unowned self] m, p in try await self.call(m, p) }, ask: { [unowned self] q in await self.confirmations.ask(q) })
        lastActive = connection.active?.fingerprint
        connection.rpc.onEvent { [weak self] name, data in self?.handle(name, data) }
        let device = PhoneKeylessDevice(audio: phoneAudio) { [weak self] in self?.settings.voiceIdentifier }
        device.turnPauseMs = { [weak self] in self?.settings.turnPauseMs ?? LiveChatMachine.pauseMs }
        voice = VoiceConversation(remote: RpcVoiceRemote(app: self), device: device, apiAudio: PhoneApiAudio(audio: phoneAudio))
        voice.speechLocale = { [weak self] mac in self?.speechLocale(mac: mac) ?? VoiceConfig.locale(for: mac) }
        connection.rpc.onFrame { [weak self] f in if f.kind == "voice" { self?.voice.onFrame(f) } }
        AudioSessionManager.shared.speaker = settings.speaker
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.connection.onNetworkChanged(available: ok) }
        }
        monitor.start(queue: DispatchQueue(label: "mindwheel.network"))
        connection.start()
        finder.shown()
        observeConnection()
        #if DEBUG
        debugLaunch()
        #endif
    }

    private func observeConnection() {
        withObservationTracking {
            _ = connection.state
            _ = connection.pairings
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.connectionChanged()
                self?.observeConnection()
            }
        }
    }

    private func connectionChanged() {
        let active = connection.active?.fingerprint
        if active != lastActive {
            lastActive = active
            forgetMacData()
        }
        let connected = connection.state.isConnected
        if connected && !wasConnected {
            catalog = nil
            refresh += 1
            if connection.active?.scope == nil, let s = connection.state.hello?.scope { setScope(s) }
            Task { await loadStructure() }
            Task { await loadReviewCards() }
            Task { await registerPush() }
            Task { await loadUsage() }
        }
        if !connected && wasConnected && voice.active { voice.end() }
        wasConnected = connected
    }

    /// What belonged to the Mac the phone just left: nothing of it may show for the next one.
    private func forgetMacData() {
        if voice?.active == true { voice.end() }
        catalog = nil
        assistantSession = nil
        reviewCards = []
        notice = nil
        lastLoaded.clear()
        boards = [:]
        structure = AppStructure.default()
        usage = nil
        refresh += 1
    }

    var mode: Mode { Mode.of(settings.mode) }

    /// The one language speech is recognised in: the phone's choice, else the Mac's (`mac`), else the phone's own
    /// language as far as the recogniser supports it. Never left to the recogniser to guess.
    func speechLocale(mac: String?) -> Locale {
        let supported = SFSpeechRecognizer.supportedLocales().map(\.identifier)
        return Locale(identifier: VoiceLocale.pick(phone: settings.voiceLanguage, mac: mac, preferred: Locale.preferredLanguages, supported: supported))
    }

    /// What the Mac can do that older ones couldn't (`MacFeature`).
    func hasFeature(_ f: String) -> Bool { connection.lastHello?.features.contains(f) ?? false }

    /// While a usage limit holds, nothing can be sent: the line to show above every message box.
    var sendLock: String? { usage?.lockLine() }

    func setMode(_ m: Mode) { updateSettings { $0.mode = m.rawValue } }

    var homeCards: DashboardConfig { DashboardConfig.parse(settings.homeCards) }

    func setHomeCards(_ c: DashboardConfig) { updateSettings { $0.homeCards = c.serialized } }

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        settings = s
        store.saveSettings(s)
    }

    /// The scope requests go to: the phone's own choice on this Mac while the Mac still has it, else the Mac's current one.
    var currentScope: String? {
        let hello = connection.lastHello
        return Scopes.resolve(chosen: connection.active?.scope, macCurrent: hello?.scope, scopes: hello?.scopes)
    }

    var scopes: [Scope] { connection.lastHello?.scopes ?? [] }

    var currentScopeTitle: String {
        guard let id = currentScope else { return "No project" }
        return scopes.first { $0.id == id }.map(Scopes.label) ?? id
    }

    /// Makes `id` the phone's scope on this Mac; with `alsoOnMac`, the Mac's current one too (`project.select`).
    func setScope(_ id: String, alsoOnMac: Bool = false) {
        connection.setScope(id)
        refresh += 1
        Task { await loadStructure() }
        if alsoOnMac {
            Task {
                await runAndReport("project.select", jsonOf(("scope", id)))
                try? await connection.refreshState()
            }
        }
    }

    func switchMac(_ fingerprint: String) { connection.switchTo(fingerprint) }
    func removeMac(_ fingerprint: String) { connection.remove(fingerprint) }

    var deviceName: String { UIDevice.current.name }

    // MARK: Messages

    func show(_ text: String, action: String? = nil, route: Route? = nil, error: Bool = false) {
        notice = Notice(text: text, action: action, route: route, error: error)
    }

    func dismissNotice() { notice = nil }

    /// Something the user asked for didn't work: said under the top bar until dismissed or the next one.
    func problem(_ text: String, action: String? = nil, route: Route? = nil) {
        notice = Notice(text: text, action: action, route: route, error: true)
    }

    /// Says nothing for work cancelled because its screen closed.
    func problem(_ error: Error) {
        if !error.isCancellation { problem(error.userMessage) }
    }

    /// A message that wasn't sent: a usage limit says so in the layout (and the limit is asked for again), anything
    /// else as "Not sent: …". Nothing for a send cancelled because its screen closed.
    func notSent(_ error: Error) {
        if error.isCancellation { return }
        if let r = error as? RemoteError, r.code == "limited" {
            show(r.userMessage, error: true)
            Task { await loadUsage() }
        } else {
            problem("Not sent: \(error.userMessage)")
        }
    }

    /// The session transcripts open on the phone, shared by every screen that shows one and by live chat.
    var chats: SessionChats { SessionChats.shared }

    func bumpRefresh() { refresh += 1 }

    /// A factory's board, the same for every screen that shows it: one opened again, or come back to, shows what was
    /// loaded last at once and loads again behind it.
    func board(_ factory: String) -> FactoryBoardSource {
        if let b = boards[factory] { return b }
        let b = FactoryBoardSource(id: factory)
        boards[factory] = b
        return b
    }

    /// Whether this Mac makes tasks without a session (`work.create`, `factory.queue`).
    var quickWork: Bool { QuickWork.available(connection.lastHello?.features ?? []) }

    /// What this Mac can do that older ones couldn't (`hello` `features`).
    var features: Set<String> { connection.lastHello?.features ?? [] }

    // MARK: Calls

    /// A request to the Mac that waits a little for the connection when it is between tries, then fails with a
    /// sentence the user can act on instead of hanging.
    func call(_ method: String, _ params: JSONObject = JSONObject(), timeout: TimeInterval = 30) async throws -> JSONObject {
        if !connection.rpc.isOpen {
            let ok = await connection.awaitConnected(timeout: 8)
            if !ok {
                let name = connection.pairedMacName ?? "the Mac"
                throw RemoteError(ErrorCode.offline, "Can't reach \(name) right now. Check the connection and try again.")
            }
        }
        do {
            return try await connection.rpc.call(method, params, timeout: timeout)
        } catch let e as RemoteError where e.code == ErrorCode.timeout {
            connection.checkResponsive()
            throw e
        }
    }

    func runAction(_ name: String, _ params: JSONObject = JSONObject()) async throws -> ActionOutcome {
        try await actions.run(name, params)
    }

    /// Runs an action; when it fails, says why under the top bar.
    @discardableResult
    func runAndReport(_ name: String, _ params: JSONObject = JSONObject()) async -> ActionOutcome? {
        do {
            let o = try await actions.run(name, params)
            if o.status == .failed { problem(o.speech.isEmpty ? "That didn't work." : o.speech) }
            return o
        } catch {
            problem(error)
            return nil
        }
    }

    /// `actions.list`, kept until the connection changes.
    func actionCatalog(force: Bool = false) async throws -> (actions: [ActionInfo], areas: [String]) {
        if !force, let catalog { return catalog }
        let r = try await call("actions.list")
        let c = (ActionInfo.list(r), ActionInfo.areaOrder(r))
        catalog = c
        return c
    }

    func loadStructure() async {
        let kb = Set(connection.lastHello?.sections ?? [])
        let parsed = (try? await call("app.structure", jsonOf(("scope", currentScope)))).flatMap(AppStructure.parse)
        structure = (parsed ?? AppStructure.default(kbSections: kb)).forPhone(kbSections: kb)
    }

    func loadReviewCards() async {
        guard let r = try? await call("review.list", jsonOf(("scope", currentScope))) else { return }
        reviewCards = r.objects("cards")
    }

    func loadUsage() async {
        guard let r = try? await call("usage.get") else { return }
        usage = Usage.parse(r)
    }

    func dropReviewCard(_ id: String) { reviewCards.removeAll { $0.text("id") == id } }

    private func handle(_ name: String, _ data: JSONObject) {
        switch name {
        case "index.changed":
            refresh += 1
            Task { await loadStructure() }
        case "usage.changed":
            usage = Usage.parse(data)
        case "projects.changed":
            Task {
                try? await connection.refreshState()
                refresh += 1
                await loadStructure()
            }
        case "review.card":
            let id = data.text("id")
            reviewCards = [data] + reviewCards.filter { $0.text("id") != id }
            show("Ready for review: \(data.string("title") ?? "a change")", action: "Review", route: .test)
            notifyIfInBackground(title: "Ready for review", body: data.string("title") ?? "A change", route: "test")
        case "test.delivery":
            if let d = Delivery.parse(data), !d.isForThisPhone { break }
            if let d = Delivery.parse(data), d.id == awaitingInstall {
                awaitingInstall = nil
                switch d.action {
                case .installLink(let u), .testFlight(let u): UIApplication.shared.open(u)
                default: break
                }
            }
            notifyIfInBackground(title: "New build to test", body: data.string("title") ?? "", route: "test")
            if let d = Delivery.parse(data), TestBuilds.shared.arrived(self, d) { break }
            show("New \(data.string("kind") == "preview" ? "preview" : "build") to test: \(data.string("title") ?? "")", action: "Open Test", route: .test)
        case "test.removed":
            if let id = data.text("id") { TestBuilds.shared.removed(id) }
        case "factory.changed" where data.int("questions").map({ $0 > 0 }) ?? false:
            notifyIfInBackground(title: "A factory needs you", body: "It has a question.", route: "factories")
        default:
            if name.hasPrefix("voice.") { voice.onEvent(name, data) }
        }
        events.send(name, data)
    }

    /// Starts talking, after asking for the microphone and speech recognition the first time.
    func startVoice() async {
        if LiveMeetingRecorder.shared.state.isLive || LiveMeetingRecorder.shared.state.starting {
            voice.notice = "A meeting is recording on this phone: it has the microphone. Stop it first."
            return
        }
        guard await SpeechListener.authorize() else {
            voice.notice = "MindWheel needs the microphone and speech recognition to talk. Allow them in Settings."
            return
        }
        await voice.begin(scope: currentScope, keylessOnly: settings.keylessOnly)
    }

    func onForeground() {
        connection.onForeground()
        if connection.state.isConnected {
            Task { await loadStructure() }
        }
    }
}

enum AskHandoff: Equatable {
    case text(String)
    case voice
}
