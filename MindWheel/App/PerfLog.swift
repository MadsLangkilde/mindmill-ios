import Foundation
import MindWheelCore

/// Debug timing from a tap (or a Back) to the first content of the screen it opened, written to `perf.log` in the
/// app's temporary folder. Nothing in release builds.
@MainActor
enum PerfLog {
    private static var opened: [String: Date] = [:]

    /// A screen starts to show (`what`, such as "sessions" or "chat s1").
    static func begin(_ what: String) {
        #if DEBUG
        opened[what] = Date()
        #endif
    }

    /// The name a screen is timed by, for the ones timed.
    static func name(_ r: Route?) -> String? {
        switch r {
        case .sessions?: return "sessions list"
        case .sessionChat?: return "chat"
        case .home?: return "home"
        default: return nil
        }
    }

    static func begin(_ r: Route?) {
        if let n = name(r) { begin(n) }
    }

    /// Its first content is on screen; `from` says where it came from (cache, memory, network).
    static func content(_ what: String, from: String) {
        #if DEBUG
        guard let t = opened.removeValue(forKey: what) else { return }
        let ms = Int(Date().timeIntervalSince(t) * 1000)
        write("\(what) first content in \(ms) ms (\(from))")
        #endif
    }

    static func write(_ line: String) {
        #if DEBUG
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("perf.log")
        let text = "[\(ISO8601DateFormatter().string(from: Date()))] \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
        #endif
    }
}
