import Foundation

/// Which follow-ups `followups.list` gives: on the user, waiting on others, or every open one.
public enum FollowupFilter: String, CaseIterable, Sendable {
    case mine, waiting, all

    public static func of(_ s: String) -> FollowupFilter { FollowupFilter(rawValue: s) ?? .mine }

    public var title: String {
        switch self {
        case .mine: return "On me"
        case .waiting: return "Waiting on others"
        case .all: return "All open"
        }
    }

    public var emptyText: String { self == .waiting ? "Nothing is waiting on others." : "No open follow-ups." }
}

public enum Followups {
    public enum Due: Equatable, Sendable { case overdue, today, later }

    /// "Owner: Sam · Waiting on: Kim · Due 2026-11-30 · question".
    public static func meta(_ e: EntrySummary) -> String {
        [e.field("owner").map { "Owner: \($0)" }, e.field("waiting_on").map { "Waiting on: \($0)" },
         e.field("due").map { "Due \($0)" }, e.field("kind")].compactMap { $0 }.joined(separator: " · ")
    }

    /// Whether a `YYYY-MM-DD` due date has passed, is today, or is later; nil without a date.
    public static func due(_ e: EntrySummary, today: String) -> Due? {
        guard let d = e.field("due"), d.count >= 10 else { return nil }
        let day = String(d.prefix(10))
        if day < today { return .overdue }
        return day == today ? .today : .later
    }

    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(_ day: String, calendar: Calendar = .current) -> Date? {
        let p = day.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// `entry.save` params for the follow-up details the user changed (owner, waiting on, due, tags); nil when
    /// nothing changed. An emptied field is removed.
    public static func detailChanges(_ e: EntrySummary, owner: String, waitingOn: String, due: String, tags: [String]) -> JSONObject? {
        var fm = JSONObject()
        for (k, v) in [("owner", owner), ("waiting_on", waitingOn), ("due", due)] {
            let new = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if new != (e.field(k) ?? "") { fm[k] = .string(new) }
        }
        let clean = Tags.clean(tags)
        if clean != e.tags { fm["tags"] = .array(clean.map(JSON.string)) }
        return fm.isEmpty ? nil : jsonOf(("id", e.id), ("frontmatter", fm))
    }

    static let stopWords: Set<String> = ["a", "an", "the", "to", "of", "for", "and", "or", "in", "on", "at", "with", "about",
                                         "is", "be", "if", "it", "we", "i", "our", "my", "re", "om", "og", "at", "til", "med"]

    static func words(_ s: String) -> Set<String> {
        let lowered = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        let parts = lowered.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(parts.filter { !stopWords.contains($0) }.map { $0.count > 4 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 })
    }

    /// How alike two follow-ups' titles are, 0…1 (shared words over all words).
    public static func similarity(_ a: EntrySummary, _ b: EntrySummary) -> Double {
        let wa = words(a.title), wb = words(b.title)
        let all = wa.union(wb)
        guard !all.isEmpty else { return 0 }
        return Double(wa.intersection(wb).count) / Double(all.count)
    }

    /// The follow-ups `e` could merge into, the most alike first.
    public static func mergeTargets(for e: EntrySummary, in all: [EntrySummary]) -> [(entry: EntrySummary, score: Double)] {
        all.filter { $0.id != e.id }
            .map { ($0, similarity(e, $0)) }
            .enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }
            .map(\.element)
    }

    public struct Pair: Equatable, Sendable, Identifiable {
        public var a: EntrySummary
        public var b: EntrySummary
        public var score: Double
        public var id: String { a.id + "|" + b.id }
    }

    /// Pairs whose titles say much the same, the most alike first; each follow-up in at most one pair.
    public static func likelyDuplicates(_ all: [EntrySummary], threshold: Double = 0.6) -> [Pair] {
        var pairs: [Pair] = []
        for i in all.indices {
            for j in all.indices where j > i {
                let s = similarity(all[i], all[j])
                if s >= threshold { pairs.append(Pair(a: all[i], b: all[j], score: s)) }
            }
        }
        pairs.sort { $0.score > $1.score }
        var used = Set<String>()
        return pairs.filter { p in
            guard !used.contains(p.a.id), !used.contains(p.b.id) else { return false }
            used.insert(p.a.id)
            used.insert(p.b.id)
            return true
        }
    }
}
