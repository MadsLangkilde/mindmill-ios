import CryptoKit
import Foundation

/// One JSON text frame of the remote protocol (docs/remote-api.md in the kb repo, Messages).
public enum RemoteMessage: Equatable, Sendable {
    case request(id: String, method: String, params: JSONObject)
    case response(id: String, result: JSON)
    case failure(id: String, code: String, message: String)
    case event(name: String, data: JSONObject)

    public var encoded: String {
        switch self {
        case let .request(id, method, params):
            return jsonOf(("id", id), ("method", method), ("params", params)).encoded
        case let .response(id, result):
            return jsonOf(("id", id), ("result", result)).encoded
        case let .failure(id, code, message):
            return jsonOf(("id", id), ("error", jsonOf(("code", code), ("message", message)))).encoded
        case let .event(name, data):
            return jsonOf(("event", name), ("data", data)).encoded
        }
    }

    public static func decode(_ text: String) -> RemoteMessage? {
        guard let o = parseJSONObject(text) else { return nil }
        if let e = o.string("event") { return .event(name: e, data: o.obj("data") ?? JSONObject()) }
        guard let id = o.text("id") else { return nil }
        if let m = o.string("method") { return .request(id: id, method: m, params: o.obj("params") ?? JSONObject()) }
        if let e = o.obj("error") { return .failure(id: id, code: e.string("code") ?? "error", message: e.string("message") ?? "") }
        return .response(id: id, result: o["result"] ?? .null)
    }
}

public enum ErrorCode {
    public static let unauthorized = "unauthorized"
    public static let badCode = "bad_code"
    public static let badParams = "bad_params"
    public static let notFound = "not_found"
    public static let unknownMethod = "unknown_method"
    public static let failed = "failed"
    public static let timeout = "timeout"
    public static let offline = "offline"
    /// The connection closed after the request went out: the Mac may have taken it. Never sent again by itself.
    public static let interrupted = "interrupted"
    /// A feature the Mac (or other host) can't provide, such as TestFlight delivery on Windows.
    public static let unavailable = "unavailable"
}

public let offlineMessage = "Can't reach the Mac right now."

public struct RemoteError: Error, Equatable, LocalizedError {
    public let code: String
    public let message: String

    public init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    public var isUnknownMethod: Bool { code == ErrorCode.unknownMethod }
    public var isUnauthorized: Bool { code == ErrorCode.unauthorized }
    public var isOffline: Bool { code == ErrorCode.offline || code == ErrorCode.timeout || code == ErrorCode.interrupted }
    /// It went out and may have arrived: look before sending it again.
    public var mayHaveArrived: Bool { code == ErrorCode.interrupted || code == ErrorCode.timeout }

    public var errorDescription: String? { userMessage }

    /// A sentence for the user about what went wrong.
    public var userMessage: String {
        switch code {
        case ErrorCode.unknownMethod: return "The Mac's MindWheel doesn't know this yet. Update MindWheel on the Mac."
        case ErrorCode.offline: return message.isEmpty ? offlineMessage : message
        case ErrorCode.interrupted: return message.isEmpty ? "The connection to the Mac closed before it answered." : message
        case ErrorCode.timeout: return "The Mac didn't answer in time. Try again."
        case ErrorCode.unavailable: return message.isEmpty ? "The computer MindWheel runs on can't do this." : message
        default: return message.isEmpty ? "The Mac said no (\(code))." : message
        }
    }
}

public extension Error {
    var userMessage: String {
        if let r = self as? RemoteError { return r.userMessage }
        let m = (self as? LocalizedError)?.errorDescription ?? localizedDescription
        return m.isEmpty ? "Something went wrong." : m
    }

    /// Work stopped because what asked for it went away (a screen closed): nothing to tell the user.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let u = self as? URLError { return u.code == .cancelled }
        let ns = self as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }
}

/// A binary frame: a 4-byte big-endian header length, a JSON header, then the payload. Carries audio, screenshots
/// and file chunks.
public struct BinaryFrame: Equatable, Sendable {
    public var header: JSONObject
    public var payload: Data

    public init(header: JSONObject, payload: Data) {
        self.header = header
        self.payload = payload
    }

    public var kind: String? { header.string("kind") }
    public var seq: Int { header.int("seq") ?? 0 }
    public var format: String? { header.string("format") }
    public var isLast: Bool { header.bool("last") == true }

    public static let maxHeader = 64 * 1024

    public func encode() -> Data {
        let h = Data(header.encoded.utf8)
        var len = UInt32(h.count).bigEndian
        var out = Data(bytes: &len, count: 4)
        out.append(h)
        out.append(payload)
        return out
    }

    public static func decode(_ data: Data) -> BinaryFrame? {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return nil }
        let len = Int(bytes[0]) << 24 | Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
        guard len > 0, len <= maxHeader, 4 + len <= bytes.count,
              let header = JSON.parse(Data(bytes[4..<4 + len]))?.object else { return nil }
        return BinaryFrame(header: header, payload: Data(bytes[(4 + len)...]))
    }

    public static func voice(conversation: String, seq: Int, pcm16k: Data) -> BinaryFrame {
        BinaryFrame(header: jsonOf(("kind", "voice"), ("conversation", conversation), ("format", "pcm16k"), ("seq", seq)), payload: pcm16k)
    }
}

/// What the Mac's pairing QR code holds: `kb://pair?v=1&hosts=…&port=…&fp=…&code=…&name=…`.
public struct PairingInvite: Equatable, Sendable {
    public var hosts: [String]
    public var port: Int
    public var fingerprint: String
    public var code: String
    public var name: String
    public var version: Int

    public init(hosts: [String], port: Int, fingerprint: String, code: String, name: String, version: Int = 1) {
        self.hosts = hosts
        self.port = port
        self.fingerprint = fingerprint
        self.code = code
        self.name = name
        self.version = version
    }

    public static func parse(_ raw: String) -> PairingInvite? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "kb://pair"
        guard text.lowercased().hasPrefix(prefix) else { return nil }
        var rest = String(text.dropFirst(prefix.count))
        if rest.hasPrefix("/") { rest.removeFirst() }
        guard rest.hasPrefix("?") else { return nil }
        let query = rest.dropFirst().split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        var q: [String: String] = [:]
        for part in query.split(separator: "&") where !part.isEmpty {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let k = decode(String(kv[0]))
            q[k] = kv.count > 1 ? decode(String(kv[1])) : ""
        }
        let hosts = (q["hosts"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let port = q["port"].flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), (1...65535).contains(port),
              let fp = q["fp"].flatMap(normalizeFingerprint), !hosts.isEmpty else { return nil }
        let name = q["name"].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? "MindWheel"
        return PairingInvite(hosts: hosts, port: port, fingerprint: fp, code: (q["code"] ?? "").filter(\.isNumber),
                             name: name, version: q["v"].flatMap { Int($0) } ?? 1)
    }

    public static func normalizeFingerprint(_ raw: String) -> String? {
        let hex = raw.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: " ", with: "").lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return hex
    }

    private static func decode(_ s: String) -> String {
        s.removingPercentEncoding ?? s
    }
}

/// The pin: SHA-256 of the certificate's DER bytes, lower-case hex.
public enum CertificatePin {
    public static func sha256Hex(_ der: Data) -> String {
        SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time comparison of the leaf certificate's fingerprint with the pinned one.
    public static func accepts(leafDER: Data, pin: String) -> Bool {
        guard let want = PairingInvite.normalizeFingerprint(pin) else { return false }
        let got = Array(sha256Hex(leafDER).utf8)
        let w = Array(want.utf8)
        guard got.count == w.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<got.count { diff |= got[i] ^ w[i] }
        return diff == 0
    }
}
