import Foundation

/// Keeps the phone's own playback out of what the voice API hears. While a reply plays, and for an echo tail after
/// it, the microphone goes out as silence of the same length, so the API neither hears itself nor stops for a clink or
/// a cough. When the user clearly talks over the reply, the last `preRollMs` of real audio goes out first, so the
/// start of what they said isn't lost, and real audio follows; the API's own detector then hears speech and stops. A
/// run that turns out not to be speech closes again after `closeAfterQuietMs` without any.
///
/// `played` and `cleared` come from the player's side, `process` from the microphone's thread.
public final class PlaybackGate: @unchecked Sendable {
    public static let bytesPerMs = 48
    /// Speech over the reply: this loud at least, held this long with only syllable-sized dips.
    public static let minDb = -36.0
    public static let marginDb = 18.0
    public static let holdMs = 320.0
    public static let gapMs = 80.0

    private let clock: () -> Int64
    private let frameMs: Int
    private let tailMs: Int64
    private let clearedTailMs: Int64
    private let preRollMs: Int
    private let closeAfterQuietMs: Int64
    private let lock = NSLock()
    private var vad: EnergyVad
    private var preRoll: [[Int16]] = []
    private var playingUntil = Int64.min
    private var quietAt = Int64.min
    private var gating = false
    private var open = false
    private var lastSpeech = Int64.min

    public init(clock: @escaping () -> Int64 = { Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000) }, frameMs: Int = 40,
                tailMs: Int64 = 400, clearedTailMs: Int64 = 150, preRollMs: Int = 400, closeAfterQuietMs: Int64 = 1_200) {
        self.clock = clock
        self.frameMs = frameMs
        self.tailMs = tailMs
        self.clearedTailMs = clearedTailMs
        self.preRollMs = preRollMs
        self.closeAfterQuietMs = closeAfterQuietMs
        vad = EnergyVad(frameMs: Double(frameMs), holdMs: Self.holdMs, marginDb: Self.marginDb, minDb: Self.minDb, warmupMs: 0, gapMs: Self.gapMs)
    }

    /// Audio of `bytes` (24 kHz 16-bit mono) was queued to play.
    public func played(bytes: Int) {
        lock.lock(); defer { lock.unlock() }
        let now = clock()
        playingUntil = max(now, playingUntil) + Int64(bytes / Self.bytesPerMs)
        quietAt = playingUntil + tailMs
    }

    /// Playback was cut off: what's left of it in the air dies out within `clearedTailMs`.
    public func cleared() {
        lock.lock(); defer { lock.unlock() }
        let now = clock()
        playingUntil = now
        quietAt = min(quietAt, now + clearedTailMs)
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        playingUntil = .min
        quietAt = .min
        endGating()
        vad.reset()
    }

    /// One microphone frame in; the frames to send out, in order.
    public func process(_ frame: [Int16]) -> [[Int16]] {
        lock.lock(); defer { lock.unlock() }
        let now = clock()
        let playing = now < quietAt
        if playing && !gating {
            gating = true
            vad.reset()
        }
        let speech = vad.feed(db: EnergyVad.levelDb(frame))
        if !playing {
            if gating { endGating() }
            return [frame]
        }
        if speech { lastSpeech = now }
        if open {
            if lastSpeech != .min && now - lastSpeech < closeAfterQuietMs { return [frame] }
            open = false
            vad.reset()
        }
        preRoll.append(frame)
        while preRoll.count > max(1, preRollMs / frameMs) { preRoll.removeFirst() }
        if speech {
            open = true
            defer { preRoll.removeAll() }
            return preRoll
        }
        return [[Int16](repeating: 0, count: frame.count)]
    }

    private func endGating() {
        gating = false
        open = false
        preRoll.removeAll()
    }
}
