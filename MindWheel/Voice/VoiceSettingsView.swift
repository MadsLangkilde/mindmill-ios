import MindWheelCore
import SwiftUI

/// Voice settings: which voice the next conversation uses, the phone's own voice options, and the Mac's voice API keys
/// (`voice.providers`), which stay on the Mac.
struct VoiceSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Section {
                VoiceEngineLine()
                Toggle("Always use the phone's own voice", isOn: Binding(get: { app.settings.keylessOnly }, set: { v in app.updateSettings { $0.keylessOnly = v } }))
                Toggle("Loudspeaker when nothing is connected", isOn: Binding(get: { app.settings.speaker }, set: { v in
                    app.updateSettings { $0.speaker = v }
                    AudioSessionManager.shared.speaker = v
                }))
                NavigationLink("Speaking voice") { VoicePickerView() }
            }
            Section {
                Picker("Language", selection: Binding(get: { app.settings.voiceLanguage }, set: { v in app.updateSettings { $0.voiceLanguage = v } })) {
                    ForEach(VoiceLocale.choices, id: \.id) { c in Text(c.title).tag(c.id) }
                }
                let pause = app.settings.turnPauseMs
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wait before sending: \(String(format: "%.1f", Double(pause) / 1000)) s")
                    Slider(value: Binding(get: { Double(pause) }, set: { v in app.updateSettings { $0.turnPauseMs = Int((v / 250).rounded() * 250) } }),
                           in: Double(LiveChatMachine.pauseRange.lowerBound)...Double(LiveChatMachine.pauseRange.upperBound), step: 250)
                        .accessibilityLabel("Wait before sending")
                }
            } header: {
                Text("Listening")
            } footer: {
                Text("MindWheel listens in this language only (Auto: the phone's language), so Danish is never heard as German. "
                     + "In live voice what you say goes once you have been quiet this long; a pause to think mid-sentence doesn't send it.")
            }
            VoiceApiSection()
        }
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Which voice the next conversation uses: the Mac's voice API, or the phone's own (from `voice.config` /
/// `voice.changed`).
struct VoiceEngineLine: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let live = app.live
        Group {
            if let label = live.engineLabel { Text("Voice: \(label)").fixedSize(horizontal: false, vertical: true) }
        }
        .task { if live.config == nil { _ = try? await live.fetchConfig() } }
    }
}

/// Test voice key: asks the Mac to check the voice API key it holds (`voice.test`); the key never comes to the phone.
struct VoiceKeyTest: View {
    @Environment(AppModel.self) private var app
    @State private var testing = false
    @State private var missing = false
    @State private var result: KeyCheck?

    var body: some View {
        if !missing {
            VStack(alignment: .leading, spacing: 6) {
                Button(testing ? "Testing…" : "Test voice key") { test() }
                    .buttonStyle(.bordered)
                    .disabled(testing)
                if let result { KeyCheckBox(check: result) }
            }
        }
    }

    private func test() {
        testing = true
        result = nil
        Task {
            defer { testing = false }
            do {
                let r = try await app.call("voice.test")
                let ok = r.bool("ok") == true
                result = KeyCheck(ok: ok, message: r.string("message") ?? (ok ? "The voice key works." : "The voice key doesn't work."))
            } catch let e as RemoteError where e.isMissingOnMac {
                missing = true
            } catch {
                result = KeyCheck(ok: false, message: error.userMessage)
            }
        }
    }
}

/// The Mac's voice API (`voice.providers`): which providers it holds a key for and which one voice goes through, with
/// a key typed here sent once (`voice.key.set`) and never kept. A Mac older than that gets one line and the key test.
struct VoiceApiSection: View {
    @Environment(AppModel.self) private var app
    @State private var state: Load<VoiceProviders> = .loading
    @State private var busy: String?
    @State private var results: [String: KeyCheck] = [:]
    @State private var problem: String?
    @State private var showLater = false
    @State private var removing: VoiceProvider?

    private var api: VoiceApi {
        let app = app
        return VoiceApi { m, p in try await app.call(m, p) }
    }

    var body: some View {
        Group {
            if let ps = state.value, !ps.supported {
                Section {
                    Text("Update MindWheel on the Mac to add and pick its voice API keys from here.").font(.subheadline).foregroundStyle(.secondary)
                    VoiceKeyTest()
                }
            } else {
                Section {
                    switch state {
                    case .loading:
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Asking the Mac about its voice APIs…").foregroundStyle(.secondary) }
                    case .failed(let m):
                        ErrorRetry(message: m) { Task { await load() } }
                    case .loaded(let ps):
                        if let problem {
                            LiveNotice(text: problem) { self.problem = nil }
                        }
                        if ps.providers.isEmpty { ListEmptyState(text: "The Mac lists no voice APIs.", systemImage: "waveform") }
                        ForEach(ps.available) { panel($0, ps) }
                        if !ps.later.isEmpty {
                            DisclosureGroup(showLater ? "Fewer providers" : "More providers", isExpanded: $showLater) {
                                Text("Listed for later: MindWheel can't talk through these yet.").font(.footnote).foregroundStyle(.secondary)
                                ForEach(ps.later) { panel($0, ps) }
                            }
                        }
                        if ps.inUse != nil {
                            Button("Use the phone's own voice") { change(nil) { try await api.use(provider: nil); return nil } }
                                .disabled(busy != nil)
                        }
                    }
                } header: {
                    Text("Voice API on the Mac")
                } footer: {
                    Text("The Mac keeps the keys. A key you type here goes to the Mac once; the phone never keeps it.")
                }
            }
        }
        .task(id: "\(app.refresh)#\(app.live.config?.json.encoded ?? "")") { await load() }
        .confirmationDialog("Remove the \(removing?.name ?? "") key?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let p = removing {
                    change(p.id) {
                        try await api.removeKey(provider: p.id)
                        return KeyCheck(ok: true, message: "The Mac removed its \(p.name) key.")
                    }
                }
                removing = nil
            }
        } message: {
            if let p = removing {
                Text("The Mac deletes the \(p.name) key it keeps. If voice goes through \(p.name) now, it goes back to the phone's own voice.")
            }
        }
    }

    private func panel(_ p: VoiceProvider, _ ps: VoiceProviders) -> some View {
        ProviderPanel(
            provider: p, inUse: ps.isInUse(p), enabled: busy == nil, working: busy == p.id, result: results[p.id],
            save: { key in change(p.id) { try await api.saveKey(provider: p.id, key: key) } },
            use: { change(p.id) { try await api.use(provider: p.id); return nil } },
            test: { change(p.id) { try await api.test(provider: p.id) } },
            remove: { removing = p },
            model: { m in change(p.id) { try await api.use(provider: p.id, model: m); return nil } },
            voice: { v in change(p.id) { try await api.use(provider: p.id, voice: v); return nil } }
        )
    }

    private func load() async {
        do {
            state = .loaded(try await api.providers())
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error.userMessage) } else { problem = error.userMessage }
        }
    }

    private func change(_ provider: String?, _ work: @escaping @MainActor () async throws -> KeyCheck?) {
        busy = provider ?? ""
        problem = nil
        if let provider { results[provider] = nil }
        Task {
            do {
                if let r = try await work(), let provider { results[provider] = r }
            } catch {
                if let provider { results[provider] = KeyCheck(ok: false, message: error.userMessage) } else { problem = error.userMessage }
            }
            _ = try? await app.live.fetchConfig()
            await load()
            busy = nil
        }
    }
}

/// One voice API: whether the Mac holds a key and uses it; opened, its key, model and voice, and what to do with them.
struct ProviderPanel: View {
    let provider: VoiceProvider
    let inUse: Bool
    let enabled: Bool
    let working: Bool
    let result: KeyCheck?
    let save: (String) -> Void
    let use: () -> Void
    let test: () -> Void
    let remove: () -> Void
    let model: (String) -> Void
    let voice: (String) -> Void
    @State private var open = false

    var body: some View {
        let p = provider
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 10) {
                if inUse && !p.models.isEmpty {
                    Picker("Model", selection: Binding(get: { p.model ?? "" }, set: { m in if m != p.model && enabled { model(m) } })) {
                        ForEach(p.models, id: \.self) { Text($0).tag($0) }
                    }
                }
                if inUse && !p.voices.isEmpty {
                    Picker("Voice", selection: Binding(get: { p.voice ?? "" }, set: { v in if v != p.voice && enabled { voice(v) } })) {
                        ForEach(p.voices, id: \.self) { Text($0).tag($0) }
                    }
                }
                VoiceKeyField(label: p.hasKey ? "New \(p.name) key" : "\(p.name) key", enabled: enabled, send: save) {
                    if let page = p.keyPage, let url = URL(string: page) { Link("Get a key", destination: url) }
                }
                if p.hasKey {
                    ButtonRow {
                        if p.available && !inUse { Button("Use", action: use).buttonStyle(.borderedProminent) }
                        Button("Test key", action: test)
                        Button("Remove", role: .destructive, action: remove).buttonStyle(.borderless)
                    }
                    .disabled(!enabled)
                }
                if working { ProgressView().progressViewStyle(.linear) }
                if let result { KeyCheckBox(check: result) }
            }
            .padding(.vertical, 4)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.name)
                FlowLayout {
                    if inUse { StatusChip(text: "In use", status: .done) }
                    else if p.hasKey { StatusChip(text: "Key on the Mac", status: .idle) }
                    else { StatusChip(text: "No key", status: .idle) }
                }
                if inUse, !([p.model, p.voice].compactMap { $0 }).isEmpty {
                    Text([p.model, p.voice].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A voice API key to send to the Mac: hidden as it's typed, with no suggestions, autofill or autocorrection, and held
/// only in memory until `send` takes it; the field empties at once.
struct VoiceKeyField<Actions: View>: View {
    let label: String
    let enabled: Bool
    let send: (String) -> Void
    @ViewBuilder var actions: Actions
    @State private var key = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SecureField(label, text: $key)
                .textContentType(nil)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
                .submitLabel(.send)
                .onSubmit { if enabled { sendKey() } }
                .disabled(!enabled)
            ButtonRow {
                Button("Save on the Mac") { sendKey() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!enabled || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                actions
            }
        }
        .onDisappear { key = "" }
    }

    private func sendKey() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        key = ""
        guard !k.isEmpty else { return }
        send(k)
    }
}

/// How a key check went, in the Mac's words.
struct KeyCheckBox: View {
    let check: KeyCheck

    var body: some View {
        let color = check.ok ? Brand.done : Brand.needsYou
        Label(check.message, systemImage: check.ok ? "checkmark.circle" : "exclamationmark.circle")
            .font(.subheadline)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}
