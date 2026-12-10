import AVFoundation

/// One place that sets up the audio session for whoever needs the microphone: dictation, a voice conversation or a
/// meeting recorded on the phone. Play-and-record in voice-chat mode, so headsets, Bluetooth (hands-free and A2DP)
/// and the car's audio (CarPlay) work, with echo cancellation for barge-in.
@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    enum User: Hashable { case dictation, voice, meeting }

    private var users: Set<User> = []
    /// Speak through the loudspeaker when nothing else is connected (otherwise the earpiece).
    var speaker = true
    var onInterruption: ((Bool) -> Void)?
    var onRouteChange: ((String) -> Void)?
    private var observers: [NSObjectProtocol] = []

    private init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) == .began
            MainActor.assumeIsolated { self?.onInterruption?(began) }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onRouteChange?(AudioSessionManager.routeName) }
        })
    }

    func activate(for user: User) throws {
        let s = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.allowBluetoothHFP, .allowBluetoothA2DP, .allowAirPlay]
        if speaker { options.insert(.defaultToSpeaker) }
        if user == .meeting { options.insert(.mixWithOthers) }
        let mode: AVAudioSession.Mode = user == .meeting ? .measurement : .voiceChat
        try s.setCategory(.playAndRecord, mode: mode, options: options)
        try s.setActive(true, options: [])
        users.insert(user)
    }

    func deactivate(for user: User) {
        users.remove(user)
        guard users.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Where sound goes now ("AirPods Pro", "Car", "Speaker").
    static var routeName: String {
        let out = AVAudioSession.sharedInstance().currentRoute.outputs.first
        switch out?.portType {
        case .carAudio?: return "Car (\(out?.portName ?? "CarPlay"))"
        case .builtInSpeaker?: return "Speaker"
        case .builtInReceiver?: return "Earpiece"
        case let t?: return out?.portName ?? t.rawValue
        default: return "None"
        }
    }

    static var inCar: Bool { AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio } }
}
