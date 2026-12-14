import AVFoundation
import MindWheelCore
import Speech

/// Apple's speech recognition on the microphone for as long as a meeting lasts, on the device when it can be. The
/// microphone stays open; each utterance gets its own recognition request, which ends after a short silence (or a
/// long monologue, before Apple's limit of about a minute) and becomes a line. Keeps going through phone calls, Siri
/// and new headsets, and with the screen locked while the audio session is active.
@MainActor
final class ContinuousListener {
    var onPartial: (String) -> Void = { _ in }
    var onLine: (String) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }

    private let recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private let feed = RequestFeed()
    private var task: SFSpeechRecognitionTask?
    private var splitter = UtteranceSplitter()
    private var ticker: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var generation = 0
    private var errorsInARow = 0
    private var told = false
    private var active = false
    private var observers: [NSObjectProtocol] = []

    init(locale: Locale) {
        recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer()
    }

    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition == true }

    /// Opens the microphone and starts listening. The audio session must be active first.
    func start() throws {
        guard !active else { return }
        guard let recognizer else { throw ListenError("Speech recognition isn't available for this language.") }
        if !recognizer.isAvailable && !recognizer.supportsOnDeviceRecognition {
            throw ListenError("Speech recognition isn't available right now.")
        }
        try startEngine()
        active = true
        errorsInARow = 0
        told = false
        observe()
        begin()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, self.active else { return }
                if self.splitter.isDue(at: Self.now) { self.commit() }
            }
        }
    }

    /// Stops listening; what was heard of the last utterance still becomes a line.
    func stop() {
        guard active else { return }
        active = false
        ticker?.cancel()
        retry?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        if let t = splitter.take() { onLine(t) }
        endTask()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw ListenError("No microphone is available.") }
        input.removeTap(onBus: 0)
        let feed = self.feed
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in feed.append(buffer) }
        engine.prepare()
        try engine.start()
    }

    private func begin() {
        guard active, let recognizer else { return }
        endTask()
        generation += 1
        let gen = generation
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        feed.set(req)
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor [weak self] in self?.recognized(gen, text: text, isFinal: isFinal, failed: failed) }
        }
    }

    private func recognized(_ gen: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard active, gen == generation else { return }
        if let text, !text.isEmpty {
            errorsInARow = 0
            splitter.heard(text, at: Self.now)
            onPartial(text)
        }
        if isFinal {
            commit()
        } else if failed {
            if !splitter.text.isEmpty { commit(); return }
            errorsInARow += 1
            endTask()
            if errorsInARow >= 6 && !told {
                told = true
                onProblem("Speech recognition keeps stopping. MindWheel keeps trying; you can still type notes.")
            }
            retry?.cancel()
            let wait = min(5, 0.3 * Double(errorsInARow))
            retry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.begin()
            }
        }
    }

    /// Ends the utterance as a line and listens for the next.
    private func commit() {
        if let t = splitter.take() { onLine(t) }
        begin()
    }

    private func endTask() {
        feed.set(nil)?.endAudio()
        task?.cancel()
        task = nil
    }

    private func observe() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let ended = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) == .ended
            MainActor.assumeIsolated { if ended { self?.resume() } else { self?.pause() } }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        })
    }

    private func pause() {
        guard active else { return }
        if let t = splitter.take() { onLine(t) }
        endTask()
    }

    /// After a call, Siri or a new headset: the microphone again, in whatever format it has now.
    private func resume() {
        guard active else { return }
        if let t = splitter.take() { onLine(t) }
        endTask()
        if engine.isRunning { engine.stop() }
        do {
            try AVAudioSession.sharedInstance().setActive(true, options: [])
            try startEngine()
            begin()
        } catch {
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                self?.resume()
            }
        }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

private struct ListenError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// The recognition request the microphone's buffers go to, swapped between utterances from the main thread while
/// the audio thread appends.
private final class RequestFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    /// Returns the request it replaced.
    @discardableResult
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock()
        defer { lock.unlock() }
        let old = request
        request = r
        return old
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let r = request
        lock.unlock()
        r?.append(buffer)
    }
}
