import Foundation

/// A kind of meeting the Mac reads from its title, with how many notes of it the current filter has.
public struct MeetingNoteKind: Equatable, Sendable, Hashable, Identifiable {
    public var key: String
    public var title: String
    public var count: Int
    public var id: String { key }

    public init(key: String, title: String, count: Int) {
        self.key = key
        self.title = title
        self.count = count
    }

    public static func parse(_ o: JSONObject) -> MeetingNoteKind? {
        guard let key = o.string("key").flatMap(nonBlank) else { return nil }
        return MeetingNoteKind(key: key, title: o.string("title").flatMap(nonBlank) ?? humanize(key), count: o.int("count") ?? 0)
    }
}

/// A meeting's summary and the notes taken during it (Markdown), from `meetings.notes`.
public struct MeetingNote: Equatable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var date: String
    public var start: String?
    public var scope: String
    public var kind: String
    public var kindTitle: String
    public var summary: String
    public var notes: String
    public var preview: String

    public init(id: String, title: String, date: String = "", start: String? = nil, scope: String = "", kind: String = "other",
                kindTitle: String = "Other", summary: String = "", notes: String = "", preview: String = "") {
        self.id = id
        self.title = title
        self.date = date
        self.start = start
        self.scope = scope
        self.kind = kind
        self.kindTitle = kindTitle
        self.summary = summary
        self.notes = notes
        self.preview = preview
    }

    public var day: MeetingDay? { MeetingDay(date) }

    /// "09:30" from a start that is a clock time or a full date and time.
    public var time: String? {
        guard let s = start, let r = s.range(of: "\\d{1,2}:\\d{2}", options: .regularExpression) else { return nil }
        return String(s[r])
    }

    public static func parse(_ o: JSONObject) -> MeetingNote? {
        guard let id = o.text("id").flatMap(nonBlank) else { return nil }
        let summary = (o.string("summary") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (o.string("notes") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = o.string("kind").flatMap(nonBlank) ?? "other"
        let preview = o.string("preview").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap(nonBlank)
        return MeetingNote(id: id, title: o.string("title").flatMap(nonBlank) ?? "Meeting", date: o.string("date") ?? "",
                           start: o.text("start").flatMap(nonBlank), scope: o.string("scope") ?? "", kind: kind,
                           kindTitle: o.string("kindTitle").flatMap(nonBlank) ?? humanize(kind), summary: summary, notes: notes,
                           preview: preview ?? previewOf(summary.isEmpty ? notes : summary))
    }

    /// The first lines of Markdown as plain text, joined with " · ".
    public static func previewOf(_ markdown: String) -> String {
        let lines = markdown.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "^(#+|[-*+]|\\d+\\.|- \\[[ xX]])\\s+", with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "") }
            .filter { !$0.isEmpty }
        return String(lines.prefix(3).joined(separator: " · ").prefix(240))
    }

    /// The project of an entry id such as `alpha/meetings/2026-12-07-stand-up`.
    public static func scopeOf(_ id: String) -> String? {
        guard let r = id.range(of: "/meetings/") else { return nil }
        return nonBlank(String(id[..<r.lowerBound]))
    }

    /// The day a meeting's id starts with, as the Mac names meeting files.
    public static func dateOf(_ id: String) -> String? {
        let last = id.split(separator: "/").last.map(String.init) ?? id
        guard let r = last.range(of: "^\\d{4}-\\d{2}-\\d{2}", options: .regularExpression) else { return nil }
        return String(last[r])
    }
}

/// A day or a run of days picked on a calendar, as on the Mac: the first tap picks a day, a tap on another day makes
/// the run from one to the other, and the next tap starts again.
public struct DayRange: Equatable, Sendable, Hashable {
    public var from: MeetingDay
    public var to: MeetingDay

    public init(from: MeetingDay, to: MeetingDay) {
        self.from = from
        self.to = to
    }

    public var isDay: Bool { from == to }

    public func contains(_ day: MeetingDay) -> Bool { day >= from && day <= to }

    /// "Mon 7 Dec" or "Mon 7 Dec – Fri 11 Dec"; the year only when it isn't this one.
    public func label(today: MeetingDay = .today(), locale: Locale = .current) -> String {
        isDay ? Self.dayLabel(from, today: today, locale: locale)
            : "\(Self.dayLabel(from, today: today, locale: locale)) – \(Self.dayLabel(to, today: today, locale: locale))"
    }

    public static func of(_ from: MeetingDay, _ to: MeetingDay? = nil) -> DayRange {
        let to = to ?? from
        return to < from ? DayRange(from: to, to: from) : DayRange(from: from, to: to)
    }

    public static func tapping(_ day: MeetingDay, _ current: DayRange?) -> DayRange {
        guard let c = current, c.isDay, c.from != day else { return of(day) }
        return of(c.from, day)
    }

    public static func dayLabel(_ day: MeetingDay, today: MeetingDay = .today(), locale: Locale = .current) -> String {
        MeetingDates.format(day, day.year == today.year ? "EEE d MMM" : "EEE d MMM yyyy", locale: locale)
    }
}

/// What to ask `meetings.notes` for. A nil `scope` is every project; a nil `kind` every kind.
public struct MeetingNotesFilter: Equatable, Sendable, Hashable {
    public var scope: String?
    public var kind: String?
    public var range: DayRange?
    public var query: String
    public var limit: Int

    public init(scope: String? = nil, kind: String? = nil, range: DayRange? = nil, query: String = "", limit: Int = 300) {
        self.scope = scope
        self.kind = kind
        self.range = range
        self.query = query
        self.limit = limit
    }

    public var narrowed: Bool { kind != nil || range != nil || !query.trimmingCharacters(in: .whitespaces).isEmpty }

    public func params() -> JSONObject {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return jsonOf(("scope", scope), ("kind", kind), ("from", range?.from.string), ("to", range?.to.string),
                      ("query", q.isEmpty ? nil : q), ("limit", limit))
    }
}

/// `meetings.notes`'s answer: the kinds with notes (with their counts), the notes newest first, and how many there are.
public struct MeetingNotesPage: Equatable, Sendable {
    public var kinds: [MeetingNoteKind]
    public var notes: [MeetingNote]
    public var total: Int

    public init(kinds: [MeetingNoteKind], notes: [MeetingNote], total: Int) {
        self.kinds = kinds
        self.notes = notes
        self.total = total
    }

    /// The notes by day, newest day first, keeping the Mac's order within a day.
    public func byDay() -> [(day: String, notes: [MeetingNote])] {
        var out: [(day: String, notes: [MeetingNote])] = []
        for n in notes {
            let d = String(n.date.prefix(10))
            if let i = out.firstIndex(where: { $0.day == d }) { out[i].notes.append(n) } else { out.append((d, [n])) }
        }
        return out
    }

    /// The kind chips: the Mac's, and the one picked even when the dates or the search left none of it, so it can
    /// still be unpicked.
    public func chips(_ selected: String?) -> [MeetingNoteKind] {
        guard let s = selected, !kinds.contains(where: { $0.key == s }) else { return kinds }
        return kinds + [MeetingNoteKind(key: s, title: humanize(s), count: 0)]
    }

    public static func parse(_ o: JSONObject) -> MeetingNotesPage {
        let notes = o.objects("notes").compactMap(MeetingNote.parse)
        return MeetingNotesPage(kinds: o.objects("kinds").compactMap(MeetingNoteKind.parse), notes: notes, total: o.int("total") ?? notes.count)
    }
}

public enum MeetingNotesApi {
    public typealias Call = (String, JSONObject) async throws -> JSONObject

    /// The notes for `filter`, or nil from a Mac older than meeting notes.
    public static func load(_ filter: MeetingNotesFilter, call: Call) async throws -> MeetingNotesPage? {
        do {
            return MeetingNotesPage.parse(try await call("meetings.notes", filter.params()))
        } catch let e as RemoteError where e.isUnknownMethod {
            return nil
        }
    }

    /// Whether the Mac has meeting notes, asking for as little as it can.
    public static func supported(call: Call) async throws -> Bool {
        try await load(MeetingNotesFilter(limit: 1), call: call) != nil
    }

    public struct Lookup: Equatable, Sendable {
        public var supported: Bool
        public var note: MeetingNote?
    }

    /// One meeting's notes by its id: looked for on its day in its project when the id or the caller says which, else by
    /// its title. `note` is nil for a meeting with nothing written yet.
    public static func find(id: String, title: String, date: String?, scope: String?, call: Call) async throws -> Lookup {
        let day = (date ?? MeetingNote.dateOf(id)).flatMap { MeetingDay(String($0.prefix(10))) }
        let filter = MeetingNotesFilter(scope: scope.flatMap(nonBlank) ?? MeetingNote.scopeOf(id), range: day.map { DayRange.of($0) },
                                        query: day == nil ? title : "")
        guard let page = try await load(filter, call: call) else { return Lookup(supported: false, note: nil) }
        return Lookup(supported: true, note: page.notes.first { $0.id == id })
    }

    /// `meeting.notes.save` with only the parts that changed; nil when nothing did.
    public static func saveParams(id: String, before: MeetingNote?, summary: String, notes: String) -> JSONObject? {
        let s = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let newSummary = s != (before?.summary ?? "") ? s : nil
        let newNotes = n != (before?.notes ?? "") ? n : nil
        if newSummary == nil && newNotes == nil { return nil }
        return jsonOf(("id", id), ("summary", newSummary), ("notes", newNotes))
    }

    /// Saves and gives back the note as the Mac now has it (nil when it sent none back).
    public static func save(_ params: JSONObject, call: Call) async throws -> MeetingNote? {
        try await call("meeting.notes.save", params).obj("note").flatMap(MeetingNote.parse)
    }
}

/// A month on a calendar.
public struct MeetingMonth: Equatable, Sendable, Hashable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static func of(_ day: MeetingDay) -> MeetingMonth { MeetingMonth(year: day.year, month: day.month) }

    public func adding(_ months: Int) -> MeetingMonth {
        let total = year * 12 + (month - 1) + months
        return MeetingMonth(year: total / 12, month: total % 12 + 1)
    }

    public var first: MeetingDay { MeetingDay(year: year, month: month, day: 1) }

    public var length: Int {
        let next = adding(1).first
        var d = first
        var n = 0
        while d < next { n += 1; d = d.adding(1) }
        return n
    }

    /// "December 2026".
    public func title(locale: Locale = .current) -> String {
        let s = MeetingDates.format(first, "LLLL yyyy", locale: locale)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

/// The weeks of a month for a calendar, starting on `firstWeekday` (1 Sunday … 7 Saturday); days outside it are nil.
public enum MonthGrid {
    public static func weeks(_ month: MeetingMonth, firstWeekday: Int) -> [[MeetingDay?]] {
        let lead = (MeetingDates.weekday(month.first) - firstWeekday + 7) % 7
        let cells: [MeetingDay?] = Array(repeating: nil, count: lead) + (0..<month.length).map { month.first.adding($0) }
        return stride(from: 0, to: cells.count, by: 7).map { i in
            let week = Array(cells[i..<min(i + 7, cells.count)])
            return week + Array(repeating: nil, count: 7 - week.count)
        }
    }

    /// The weekdays in order from `firstWeekday`, as 1 Sunday … 7 Saturday.
    public static func weekdays(firstWeekday: Int) -> [Int] { (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 } }
}

/// A heading for a day in a list: Today, Yesterday, or the day written out.
public func dayHeading(_ date: String, today: MeetingDay = .today(), locale: Locale = .current) -> String {
    guard let day = MeetingDay(String(date.prefix(10))) else { return date.trimmingCharacters(in: .whitespaces).isEmpty ? "No date" : date }
    if day == today { return "Today" }
    if day == today.adding(-1) { return "Yesterday" }
    return MeetingDates.format(day, day.year == today.year ? "EEEE d MMMM" : "EEEE d MMMM yyyy", locale: locale)
}

enum MeetingDates {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func format(_ day: MeetingDay, _ pattern: String, locale: Locale) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = calendar
        f.timeZone = .current
        f.dateFormat = pattern
        return f.string(from: day.date)
    }

    /// 1 Sunday … 7 Saturday.
    static func weekday(_ day: MeetingDay) -> Int { calendar.component(.weekday, from: day.date) }
}

private func nonBlank(_ s: String) -> String? { s.trimmingCharacters(in: .whitespaces).isEmpty ? nil : s }
