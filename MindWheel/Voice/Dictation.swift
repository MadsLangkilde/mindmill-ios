import AVFoundation
import Speech
import SwiftUI

/// Speech to text for a text field: one utterance at a time, recognised on the phone.
@MainActor
@Observable
final class Dictation {
    private(set) var listening = false
    private(set) var partial = ""
    @ObservationIgnored private var recognizer: SpeechListener?

    func start(locale: Locale, heard: @escaping (String) -> Void, problem: @escaping (String) -> Void) async {
        guard !listening else { return }
        guard await SpeechListener.authorize() else {
            problem("MindWheel needs the microphone and speech recognition for dictation. Allow them in Settings.")
            return
        }
        let l = SpeechListener(locale: locale)
        recognizer = l
        listening = true
        partial = ""
        do {
            try AudioSessionManager.shared.activate(for: .dictation)
            try l.start(partial: { [weak self] t in self?.partial = t }, final: { [weak self] t in
                if !t.isEmpty { heard(t) }
                self?.stop()
            }, failed: { [weak self] m in
                problem(m)
                self?.stop()
            })
        } catch {
            problem("Couldn't start listening: \(error.localizedDescription)")
            stop()
        }
    }

    func stop() {
        guard listening else { return }
        listening = false
        partial = ""
        recognizer?.stop()
        recognizer = nil
        AudioSessionManager.shared.deactivate(for: .dictation)
    }
}

/// Apple's speech recognition on the microphone, on the device when it can be. One utterance at a time: it reports
/// what it hears as it goes, and the final text after a short silence.
@MainActor
final class SpeechListener {
    private let recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?
    private var latest = ""
    private var finished = false
    var silenceAfter: TimeInterval = 1.2
    /// Called with the input level of each buffer (0…1), for barge-in.
    var level: ((Float) -> Void)?

    init(locale: Locale) {
        recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer()
    }

    static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard speech == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition == true }

    func start(partial: @escaping (String) -> Void, final: @escaping (String) -> Void, failed: @escaping (String) -> Void) throws {
        guard let recognizer, recognizer.isAvailable else {
            failed("Speech recognition isn't available right now.")
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        finished = false
        latest = ""
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            req.append(buffer)
            let lvl = SpeechListener.rms(buffer)
            Task { @MainActor [weak self] in self?.level?(lvl) }
        }
        engine.prepare()
        try engine.start()
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            Task { @MainActor [weak self] in
                guard let self, !self.finished else { return }
                if let text {
                    self.latest = text
                    partial(text)
                    self.armSilence(final)
                }
                if isFinal {
                    self.finish(final)
                } else if error != nil {
                    if self.latest.isEmpty { self.finished = true; self.stop(); failed("I didn't catch that.") } else { self.finish(final) }
                }
            }
        }
    }

    private func armSilence(_ final: @escaping (String) -> Void) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((self?.silenceAfter ?? 1.2) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finish(final)
        }
    }

    private func finish(_ final: @escaping (String) -> Void) {
        guard !finished else { return }
        finished = true
        let text = latest
        stop()
        final(text)
    }

    func stop() {
        silence?.cancel()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }

    nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        return min(1, sqrt(sum / Float(n)) * 8)
    }
}
