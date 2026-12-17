import Foundation

/// The one language speech is recognised in. Recognisers that guess the language turn Danish into German or
/// Swedish, so the phone always names it: the phone's own voice setting when it has one, else the Mac's
/// (`voice.config` `language`), else the first of the phone's preferred languages the recogniser supports.
public enum VoiceLocale {
    public static let auto = "auto"

    /// The phone's language picker: Auto (the phone's language), then the languages people pick most.
    public static let choices: [(id: String, title: String)] = [
        (auto, "Auto (phone language)"), ("da-DK", "Dansk"), ("en-US", "English (US)"), ("en-GB", "English (UK)"),
        ("de-DE", "Deutsch"), ("sv-SE", "Svenska"), ("nb-NO", "Norsk"), ("fr-FR", "Français"), ("es-ES", "Español"),
        ("nl-NL", "Nederlands"),
    ]

    public static func title(_ id: String) -> String { choices.first { $0.id == id }?.title ?? id }

    /// The locale identifier (`da-DK`) to recognise in. `phone` and `mac` are `auto` or a tag; `preferred` the
    /// phone's preferred languages in order; `supported` what the recogniser can do.
    public static func pick(phone: String?, mac: String?, preferred: [String], supported: [String]) -> String {
        let wanted = [phone, mac].compactMap { $0 }.first { !$0.isEmpty && $0 != auto }
        if let wanted { return match(wanted, preferred: preferred, supported: supported) ?? tag(wanted) }
        for p in preferred { if let m = match(p, preferred: preferred, supported: supported) { return m } }
        if supported.map(tag).contains("en-US") { return "en-US" }
        return supported.first.map(tag) ?? "en-US"
    }

    /// The supported locale for `wanted`: the same one, else the same language in a region the phone prefers, else
    /// in the language's own region (`da` → `da-DK`), else the first there is.
    static func match(_ wanted: String, preferred: [String], supported: [String]) -> String? {
        let all = supported.map(tag)
        let w = tag(wanted)
        if let exact = all.first(where: { $0.lowercased() == w.lowercased() }) { return exact }
        let lang = language(w)
        let same = all.filter { language($0) == lang }
        guard !same.isEmpty else { return nil }
        let regions = preferred.map(tag).compactMap(region)
        if let r = regions.first(where: { r in same.contains { region($0) == r } }), let m = same.first(where: { region($0) == r }) { return m }
        let home = homeRegions[lang] ?? lang.uppercased()
        if let m = same.first(where: { region($0) == home }) { return m }
        return same.sorted().first
    }

    static let homeRegions = ["da": "DK", "en": "US", "sv": "SE", "nb": "NO", "no": "NO", "ja": "JP", "ko": "KR", "zh": "CN",
                              "el": "GR", "cs": "CZ", "uk": "UA", "he": "IL", "hi": "IN", "vi": "VN"]

    /// `da_DK` → `da-DK`.
    public static func tag(_ s: String) -> String { s.replacingOccurrences(of: "_", with: "-") }

    static func language(_ tag: String) -> String { String(tag.split(separator: "-").first ?? "").lowercased() }

    static func region(_ tag: String) -> String? {
        let parts = tag.split(separator: "-")
        guard let last = parts.dropFirst().last, last.count == 2 else { return nil }
        return String(last).uppercased()
    }
}
