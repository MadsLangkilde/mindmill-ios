import Foundation

/// One voice API the Mac knows, from `voice.providers`. `hasKey` only says whether the Mac holds a key: the key itself
/// never comes to the phone. `available` ones work end to end; the others are listed for later.
public struct VoiceProvider: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var available: Bool
    public var hasKey: Bool
    public var keyPage: String?
    public var models: [String]
    public var model: String?
    public var voices: [String]
    public var voice: String?

    public init(id: String, name: String, available: Bool, hasKey: Bool, keyPage: String? = nil, models: [String] = [], model: String? = nil,
                voices: [String] = [], voice: String? = nil) {
        self.id = id
        self.name = name
        self.available = available
        self.hasKey = hasKey
        self.keyPage = keyPage
        self.models = models
        self.model = model
        self.voices = voices
        self.voice = voice
    }

    public static func parse(_ o: JSONObject) -> VoiceProvider? {
        guard let id = o.text("id"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        func nonBlank(_ s: String?) -> String? { s.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        let page = o.string("keyPage").flatMap { $0.hasPrefix("https://") || $0.hasPrefix("http://") ? $0 : nil }
        return VoiceProvider(id: id, name: nonBlank(o.string("name")) ?? id, available: o.bool("available") == true,
                             hasKey: o.bool("hasKey") == true, keyPage: page, models: o.strings("models"), model: nonBlank(o.string("model")),
                             voices: o.strings("voices"), voice: nonBlank(o.string("voice")))
    }
}

/// What `voice.providers` answers; `supported` is false for a Mac older than it.
public struct VoiceProviders: Equatable, Sendable {
    public var providers: [VoiceProvider]
    public var active: String?
    public var engine: VoiceEngine
    public var supported: Bool

    public init(providers: [VoiceProvider], active: String? = nil, engine: VoiceEngine = .keyless, supported: Bool = true) {
        self.providers = providers
        self.active = active
        self.engine = engine
        self.supported = supported
    }

    public var available: [VoiceProvider] { providers.filter(\.available) }
    public var later: [VoiceProvider] { providers.filter { !$0.available } }

    /// The provider voice goes through now; nil while the phone's own voice is used.
    public var inUse: VoiceProvider? { engine == .api ? providers.first { $0.id == active } : nil }

    public func isInUse(_ p: VoiceProvider) -> Bool { inUse?.id == p.id }

    public static let missing = VoiceProviders(providers: [], supported: false)

    public static func parse(_ o: JSONObject) -> VoiceProviders {
        VoiceProviders(providers: o.objects("providers").compactMap(VoiceProvider.parse),
                       active: o.string("active").flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 },
                       engine: VoiceEngine(rawValue: o.string("engine") ?? "") ?? .keyless)
    }
}

/// How a key check went (`voice.test`, `voice.key.set`), in a sentence from the Mac.
public struct KeyCheck: Equatable, Sendable {
    public var ok: Bool
    public var message: String

    public init(ok: Bool, message: String) {
        self.ok = ok
        self.message = message
    }
}

/// The Mac's voice API settings, changed from the phone. A key the user types goes out once in `saveKey` and is kept
/// nowhere here: the Mac keeps it in its Keychain and never sends it back.
public struct VoiceApi: Sendable {
    public typealias Call = @Sendable (_ method: String, _ params: JSONObject) async throws -> JSONObject
    private let call: Call

    public init(call: @escaping Call) {
        self.call = call
    }

    /// `voice.providers`, or `VoiceProviders.missing` from a Mac older than it.
    public func providers() async throws -> VoiceProviders {
        do {
            return VoiceProviders.parse(try await call("voice.providers", JSONObject()))
        } catch let e as RemoteError where e.isMissingOnMac {
            return .missing
        }
    }

    /// `voice.key.set`: the Mac keeps `key`, checks it, and voice goes through `provider` from now on.
    public func saveKey(provider: String, key: String) async throws -> KeyCheck {
        let r = try await call("voice.key.set", jsonOf(("provider", provider), ("key", key.trimmingCharacters(in: .whitespacesAndNewlines)), ("use", true)))
        let ok = r.bool("ok") == true
        let saved = r.bool("saved") != false
        return KeyCheck(ok: ok, message: r.string("message") ?? (!saved ? "The Mac didn't keep the key."
            : ok ? "The Mac keeps the key, and it works." : "The Mac keeps the key, but it doesn't work."))
    }

    @discardableResult
    public func removeKey(provider: String) async throws -> Bool {
        try await call("voice.key.remove", jsonOf(("provider", provider))).bool("removed") != false
    }

    /// `voice.use`: `provider` nil goes back to the phone's own voice; `model` and `voice` change only what they name.
    @discardableResult
    public func use(provider: String?, model: String? = nil, voice: String? = nil) async throws -> VoiceConfig {
        VoiceConfig.parse(try await call("voice.use", jsonOf(("provider", provider), ("model", model), ("voice", voice))))
    }

    public func test(provider: String) async throws -> KeyCheck {
        let r = try await call("voice.test", jsonOf(("provider", provider)))
        let ok = r.bool("ok") == true
        return KeyCheck(ok: ok, message: r.string("message") ?? (ok ? "The key works." : "The key doesn't work."))
    }
}
