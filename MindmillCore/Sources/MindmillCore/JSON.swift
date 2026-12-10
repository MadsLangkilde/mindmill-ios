import Foundation

/// A JSON value that keeps the order of object keys as the Mac sent them: action schemas, forms and data views show
/// fields in that order.
public enum JSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object(JSONObject)
}

/// A JSON object with its keys in order.
public struct JSONObject: Hashable, Sendable, Sequence {
    public private(set) var keys: [String] = []
    private var values: [String: JSON] = [:]

    public init() {}

    public init(_ pairs: [(String, JSON)]) {
        for (k, v) in pairs { self[k] = v }
    }

    public subscript(key: String) -> JSON? {
        get { values[key] }
        set {
            if let newValue {
                if values[key] == nil { keys.append(key) }
                values[key] = newValue
            } else if values.removeValue(forKey: key) != nil {
                keys.removeAll { $0 == key }
            }
        }
    }

    public var isEmpty: Bool { keys.isEmpty }
    public var count: Int { keys.count }

    public func makeIterator() -> AnyIterator<(key: String, value: JSON)> {
        var i = 0
        return AnyIterator {
            guard i < keys.count else { return nil }
            defer { i += 1 }
            return (keys[i], values[keys[i]]!)
        }
    }

    public static func == (a: JSONObject, b: JSONObject) -> Bool { a.values == b.values }
    public func hash(into h: inout Hasher) { h.combine(values) }
}

/// Builds params the way the Android client's `jsonOf` does: `nil` values are left out.
public func jsonOf(_ pairs: (String, JSONConvertible?)...) -> JSONObject {
    var o = JSONObject()
    for (k, v) in pairs { if let v { o[k] = v.json } }
    return o
}

public protocol JSONConvertible { var json: JSON { get } }
extension String: JSONConvertible { public var json: JSON { .string(self) } }
extension Int: JSONConvertible { public var json: JSON { .number(Double(self)) } }
extension Double: JSONConvertible { public var json: JSON { .number(self) } }
extension Bool: JSONConvertible { public var json: JSON { .bool(self) } }
extension JSON: JSONConvertible { public var json: JSON { self } }
extension JSONObject: JSONConvertible { public var json: JSON { .object(self) } }
extension Array: JSONConvertible where Element: JSONConvertible { public var json: JSON { .array(map(\.json)) } }

// MARK: Reading

public extension JSON {
    var object: JSONObject? { if case .object(let o) = self { return o }; return nil }
    var array: [JSON]? { if case .array(let a) = self { return a }; return nil }
    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// A scalar as text: strings as they are, numbers without a needless ".0", booleans as true/false.
    var text: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return JSON.format(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    static func format(_ n: Double) -> String {
        if n.rounded() == n, abs(n) < 1e15 { return String(Int64(n)) }
        return String(n)
    }
}

public extension JSONObject {
    func string(_ k: String) -> String? { self[k]?.stringValue }
    func text(_ k: String) -> String? { self[k]?.text }
    func int(_ k: String) -> Int? {
        switch self[k] {
        case .number(let n): return n.isFinite ? Int(n) : nil
        case .string(let s): return Int(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }
    func double(_ k: String) -> Double? {
        switch self[k] {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    func bool(_ k: String) -> Bool? {
        switch self[k] {
        case .bool(let b): return b
        case .string(let s): return s == "true" ? true : s == "false" ? false : nil
        default: return nil
        }
    }
    func obj(_ k: String) -> JSONObject? { self[k]?.object }
    func objects(_ k: String) -> [JSONObject] { self[k]?.array?.compactMap(\.object) ?? [] }
    func strings(_ k: String) -> [String] {
        switch self[k] {
        case .array(let a): return a.compactMap(\.text)
        case .string(let s): return s.isEmpty ? [] : [s]
        default: return []
        }
    }
}

public extension Optional where Wrapped == JSONObject {
    func string(_ k: String) -> String? { self?.string(k) }
    func text(_ k: String) -> String? { self?.text(k) }
    func int(_ k: String) -> Int? { self?.int(k) }
    func bool(_ k: String) -> Bool? { self?.bool(k) }
    func obj(_ k: String) -> JSONObject? { self?.obj(k) }
    func objects(_ k: String) -> [JSONObject] { self?.objects(k) ?? [] }
    func strings(_ k: String) -> [String] { self?.strings(k) ?? [] }
}

// MARK: Encoding

public extension JSON {
    var encoded: String {
        var out = ""
        write(to: &out)
        return out
    }

    private func write(to out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n.isFinite ? JSON.format(n) : "null"
        case .string(let s): JSON.quote(s, into: &out)
        case .array(let a):
            out += "["
            for (i, v) in a.enumerated() {
                if i > 0 { out += "," }
                v.write(to: &out)
            }
            out += "]"
        case .object(let o):
            out += "{"
            for (i, kv) in o.enumerated() {
                if i > 0 { out += "," }
                JSON.quote(kv.key, into: &out)
                out += ":"
                kv.value.write(to: &out)
            }
            out += "}"
        }
    }

    private static func quote(_ s: String, into out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }
}

public extension JSONObject {
    var encoded: String { JSON.object(self).encoded }
}

// MARK: Parsing

public extension JSON {
    static func parse(_ text: String) -> JSON? {
        var p = JSONParser(Array(text.utf8))
        guard let v = p.value() else { return nil }
        p.skipSpace()
        return p.atEnd ? v : nil
    }

    static func parse(_ data: Data) -> JSON? {
        var p = JSONParser(Array(data))
        guard let v = p.value() else { return nil }
        p.skipSpace()
        return p.atEnd ? v : nil
    }
}

public func parseJSONObject(_ text: String) -> JSONObject? { JSON.parse(text)?.object }

private struct JSONParser {
    let b: [UInt8]
    var i = 0
    var depth = 0

    init(_ bytes: [UInt8]) { b = bytes }

    var atEnd: Bool { i >= b.count }

    mutating func skipSpace() {
        while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 }
    }

    mutating func value() -> JSON? {
        skipSpace()
        guard i < b.count else { return nil }
        switch b[i] {
        case UInt8(ascii: "{"): return objectValue()
        case UInt8(ascii: "["): return arrayValue()
        case UInt8(ascii: "\""): return string().map(JSON.string)
        case UInt8(ascii: "t"): return literal("true", .bool(true))
        case UInt8(ascii: "f"): return literal("false", .bool(false))
        case UInt8(ascii: "n"): return literal("null", .null)
        default: return number()
        }
    }

    mutating func literal(_ word: String, _ v: JSON) -> JSON? {
        let w = Array(word.utf8)
        guard i + w.count <= b.count, Array(b[i..<i + w.count]) == w else { return nil }
        i += w.count
        return v
    }

    mutating func number() -> JSON? {
        let start = i
        while i < b.count, let c = Optional(b[i]),
              (c >= 0x30 && c <= 0x39) || c == UInt8(ascii: "-") || c == UInt8(ascii: "+") || c == UInt8(ascii: ".") || c == UInt8(ascii: "e") || c == UInt8(ascii: "E") {
            i += 1
        }
        guard i > start, let s = String(bytes: b[start..<i], encoding: .utf8), let d = Double(s) else { return nil }
        return .number(d)
    }

    mutating func string() -> String? {
        guard b[i] == UInt8(ascii: "\"") else { return nil }
        i += 1
        var bytes: [UInt8] = []
        while i < b.count {
            let c = b[i]
            if c == UInt8(ascii: "\"") {
                i += 1
                return String(decoding: bytes, as: UTF8.self)
            }
            if c == UInt8(ascii: "\\") {
                i += 1
                guard i < b.count else { return nil }
                let e = b[i]
                i += 1
                switch e {
                case UInt8(ascii: "n"): bytes.append(0x0A)
                case UInt8(ascii: "r"): bytes.append(0x0D)
                case UInt8(ascii: "t"): bytes.append(0x09)
                case UInt8(ascii: "b"): bytes.append(0x08)
                case UInt8(ascii: "f"): bytes.append(0x0C)
                case UInt8(ascii: "u"):
                    guard var code = hex4() else { return nil }
                    if (0xD800...0xDBFF).contains(code), i + 1 < b.count, b[i] == UInt8(ascii: "\\"), b[i + 1] == UInt8(ascii: "u") {
                        i += 2
                        guard let low = hex4() else { return nil }
                        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                    }
                    let scalar = Unicode.Scalar(code) ?? "\u{FFFD}"
                    bytes.append(contentsOf: Array(String(Character(scalar)).utf8))
                default: bytes.append(e)
                }
                continue
            }
            bytes.append(c)
            i += 1
        }
        return nil
    }

    mutating func hex4() -> UInt32? {
        guard i + 4 <= b.count, let s = String(bytes: b[i..<i + 4], encoding: .ascii), let v = UInt32(s, radix: 16) else { return nil }
        i += 4
        return v
    }

    mutating func arrayValue() -> JSON? {
        depth += 1
        defer { depth -= 1 }
        guard depth < 200 else { return nil }
        i += 1
        var out: [JSON] = []
        skipSpace()
        if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .array(out) }
        while true {
            guard let v = value() else { return nil }
            out.append(v)
            skipSpace()
            guard i < b.count else { return nil }
            if b[i] == UInt8(ascii: ",") { i += 1; continue }
            if b[i] == UInt8(ascii: "]") { i += 1; return .array(out) }
            return nil
        }
    }

    mutating func objectValue() -> JSON? {
        depth += 1
        defer { depth -= 1 }
        guard depth < 200 else { return nil }
        i += 1
        var out = JSONObject()
        skipSpace()
        if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(out) }
        while true {
            skipSpace()
            guard i < b.count, let k = string() else { return nil }
            skipSpace()
            guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }
            i += 1
            guard let v = value() else { return nil }
            out[k] = v
            skipSpace()
            guard i < b.count else { return nil }
            if b[i] == UInt8(ascii: ",") { i += 1; continue }
            if b[i] == UInt8(ascii: "}") { i += 1; return .object(out) }
            return nil
        }
    }
}
