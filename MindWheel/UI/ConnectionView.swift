import AVFoundation
import MindWheelCore
import SwiftUI

/// Your Macs (connected, switch, remove, pair another), and the phone's own options.
struct ConnectionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var removing: StoredPairing?

    var body: some View {
        Form {
            Section("Macs") {
                ForEach(app.connection.pairings.macs) { m in
                    let active = app.connection.pairings.isActive(m)
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.macName).font(.body.weight(.medium))
                            Text(active ? status : "Paired").font(.caption).foregroundStyle(active && app.connection.state.isConnected ? Brand.done : .secondary)
                            if active, case let .connected(_, host, hello) = app.connection.state {
                                Text("\(host) · MindWheel \(hello.version) · \(hello.brain)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !active { Button("Switch") { app.switchMac(m.fingerprint) }.buttonStyle(.bordered) }
                    }
                    .swipeActions { Button("Remove", role: .destructive) { removing = m } }
                    .contextMenu { Button("Remove", role: .destructive) { removing = m } }
                }
                Button { navigate(.pairMac) } label: { Label("Pair another Mac", systemImage: "plus") }
                if !app.connection.state.isConnected {
                    Button("Retry now") { app.connection.retryNow() }
                }
            }
            MacMindWheelSection()
            Section {
                Toggle("Switch the Mac's project too", isOn: Binding(get: { app.settings.alsoSwitchMac }, set: { v in app.updateSettings { $0.alsoSwitchMac = v } }))
            } footer: {
                Text("Picking a project on the phone also makes it current on the Mac.")
            }
            LinksSettingSection()
            Section("Home") {
                Button { navigate(.customiseHome) } label: { Label("Customise Home", systemImage: "slider.horizontal.3") }
            }
            Section("Voice") {
                Toggle("Keyless only (never the API engine)", isOn: Binding(get: { app.settings.keylessOnly }, set: { v in app.updateSettings { $0.keylessOnly = v } }))
                Toggle("Loudspeaker when nothing is connected", isOn: Binding(get: { app.settings.speaker }, set: { v in app.updateSettings { $0.speaker = v } }))
                NavigationLink("Speaking voice") { VoicePickerView() }
                Button { navigate(.voiceSettings) } label: { Label("Voice API on the Mac", systemImage: "key") }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Remove \(removing?.macName ?? "this Mac")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let m = removing { app.removeMac(m.fingerprint) }; removing = nil }
        } message: {
            Text("The phone forgets it. To use it again, pair again.")
        }
    }

    private var status: String {
        switch app.connection.state {
        case .connected: return "Connected"
        case .connecting: return "Connecting…"
        case .reconnecting: return "Reconnecting…"
        case .unreachable: return "Can't reach it"
        case .macClosed(_, _, _, true): return "MindWheel doesn't answer"
        case .macClosed: return "MindWheel is closed there"
        case .unauthorized: return "Needs pairing again"
        case .notPaired: return "Not paired"
        }
    }
}

/// The voices the keyless engine can speak with, enhanced and premium ones first.
struct VoicePickerView: View {
    @Environment(AppModel.self) private var app
    private let synth = AVSpeechSynthesizer()

    var body: some View {
        let voices = VoiceCatalog.voices()
        List {
            Section {
                Button { app.updateSettings { $0.voiceIdentifier = nil } } label: {
                    HStack { Text("Automatic").foregroundStyle(.primary); Spacer(); if app.settings.voiceIdentifier == nil { Image(systemName: "checkmark") } }
                }
            } footer: {
                Text("Better voices: Settings → Accessibility → Spoken Content → Voices, then download an Enhanced or Premium voice.")
            }
            ForEach(VoiceCatalog.grouped(voices), id: \.language) { g in
                Section(g.title) {
                    ForEach(g.voices, id: \.identifier) { v in
                        Button {
                            app.updateSettings { $0.voiceIdentifier = v.identifier }
                            synth.stopSpeaking(at: .immediate)
                            let u = AVSpeechUtterance(string: "Hello, this is MindWheel.")
                            u.voice = v
                            synth.speak(u)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(v.name).foregroundStyle(.primary)
                                    Text(VoiceCatalog.qualityTitle(v.quality)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if app.settings.voiceIdentifier == v.identifier { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Speaking voice")
    }
}

enum VoiceCatalog {
    static func voices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") || $0.language.hasPrefix("da") }
    }

    static func grouped(_ voices: [AVSpeechSynthesisVoice]) -> [(language: String, title: String, voices: [AVSpeechSynthesisVoice])] {
        let langs = Array(Set(voices.map(\.language))).sorted { a, b in
            if a.hasPrefix("da") != b.hasPrefix("da") { return a.hasPrefix("da") }
            return a < b
        }
        return langs.map { l in
            (l, Locale.current.localizedString(forIdentifier: l) ?? l,
             voices.filter { $0.language == l }.sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) })
        }
    }

    static func qualityTitle(_ q: AVSpeechSynthesisVoiceQuality) -> String {
        switch q {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Default"
        }
    }
}
