import Foundation

/// A calendar day as the Mac writes it ("2026-11-23"), for paging through meetings a day at a time.
public struct MeetingDay: Equatable, Hashable, Sendable, Comparable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// "2026-11-23", or the start of "2026-11-23T09:30:00+01:00"; nil for anything else.
    public init?(_ s: String) {
        let parts = s.prefix(10).split(separator: "-")
        guard s.count >= 10, parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        let probe = MeetingDay(year: y, month: m, day: d)
        guard let date = Self.calendar.date(from: probe.components), Self.of(date, calendar: Self.calendar) == probe else { return nil }
        self = probe
    }

    public static func of(_ date: Date, calendar: Calendar = .current) -> MeetingDay {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return MeetingDay(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    public static func today(_ now: Date = Date(), calendar: Calendar = .current) -> MeetingDay { of(now, calendar: calendar) }

    public var string: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public func adding(_ days: Int) -> MeetingDay {
        let d = Self.calendar.date(byAdding: .day, value: days, to: date) ?? date
        return Self.of(d, calendar: Self.calendar)
    }

    /// Midday on that day, in the calendar the phone uses, so time zones never move it to the next or last day.
    public var date: Date {
        var c = components
        c.hour = 12
        return Self.calendar.date(from: c) ?? Date()
    }

    /// "Yesterday", "Today" or "Tomorrow" next to `today`; nil for any other day.
    public func relative(to today: MeetingDay) -> String? {
        switch self {
        case today: return "Today"
        case today.adding(-1): return "Yesterday"
        case today.adding(1): return "Tomorrow"
        default: return nil
        }
    }

    /// The day in full, as the phone writes dates ("Sunday, 23 November 2026").
    public func title(locale: Locale = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = Self.calendar
        f.dateStyle = .full
        f.timeStyle = .none
        return f.string(from: date)
    }

    public static func < (a: MeetingDay, b: MeetingDay) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    private var components: DateComponents { DateComponents(year: year, month: month, day: day) }

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }
}

/// How a meeting from `meetings.list` reads in the day's list.
public enum MeetingList {
    /// "14:00–14:30 · review · Agreed to ship Apple Pay first", leaving out what's missing.
    public static func subtitle(_ e: EntrySummary) -> String {
        let time = [e.field("start"), e.field("end")].compactMap { $0.map(CalendarEvent.clock) }.joined(separator: "–")
        return [time, e.field("status") ?? "", e.summary].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: " · ")
    }

    /// Calendar meetings still to come or running, for "Coming up".
    public static func comingUp(_ events: [CalendarEvent]) -> [CalendarEvent] {
        events.filter { $0.status != "filed" && $0.status != "cancelled" && $0.status != "review" }
    }

    /// "Sam, Kim" and, past six, "+3".
    public static func attendees(_ names: [String], max: Int = 6) -> String {
        let shown = names.prefix(max).joined(separator: ", ")
        return names.count > max ? "\(shown) +\(names.count - max)" : shown
    }
}

/// One line of a meeting's transcript.
public struct TranscriptLine: Equatable, Sendable, Hashable {
    public var time: String
    public var speaker: String
    public var text: String

    public init(time: String = "", speaker: String = "", text: String) {
        self.time = time
        self.speaker = speaker
        self.text = text
    }

    /// "Room: Let's ship it", or the text alone without a speaker.
    public var display: String { speaker.trimmingCharacters(in: .whitespaces).isEmpty ? text : "\(speaker): \(text)" }

    public static func parse(_ o: JSONObject) -> TranscriptLine {
        TranscriptLine(time: o.text("time") ?? "", speaker: o.string("speaker") ?? "", text: o.string("text") ?? "")
    }

    /// A transcript as plain strings or as `{speaker, text}` objects.
    public static func list(_ v: JSON?) -> [TranscriptLine] {
        (v?.array ?? []).compactMap { j -> TranscriptLine? in
            if let o = j.object { return parse(o) }
            if let s = j.text, !s.isEmpty { return TranscriptLine(text: s) }
            return nil
        }
        .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// The meeting open on the Mac, from `meeting.mac.status`.
public struct MacMeetingStatus: Equatable, Sendable {
    public var meeting: String
    public var title: String
    public var stage: String
    public var transcribing: Bool
    public var lines: Int?
    public var notes: String
    public var started: String?
    public var transcript: [TranscriptLine]
    public var proposals: JSON?

    /// nil when no meeting is open on the Mac (`{}`).
    public static func parse(_ o: JSONObject) -> MacMeetingStatus? {
        guard let id = o.text("meeting"), !id.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let proposals = o["proposals"].flatMap { $0.isNull ? nil : $0 }
        return MacMeetingStatus(meeting: id, title: o.string("title") ?? "Meeting", stage: o.string("stage") ?? "", transcribing: o.bool("transcribing") == true,
                                lines: o.int("lines"), notes: o.string("notes") ?? "", started: o.string("started"),
                                transcript: TranscriptLine.list(o["transcript"]), proposals: proposals)
    }

    public var isLive: Bool { stage == "live" }
    public var isReview: Bool { stage == "review" }

    /// The Mac is still getting ready, listening or writing: look again every few seconds.
    public var keepsPolling: Bool { ["live", "summarizing", "summarising", "prepare"].contains(stage) }

    public static func stageTitle(_ stage: String) -> String {
        switch stage {
        case "prepare": return "Getting ready"
        case "live": return "Live"
        case "summarizing", "summarising": return "Writing the summary"
        case "review": return "Ready to review"
        case "filed": return "Filed"
        default: return stage
        }
    }

    /// "Live · transcribing · 12 lines · started 14:02".
    public func summaryLine(timeZone: TimeZone = .current) -> String {
        var parts = [Self.stageTitle(stage)]
        if transcribing { parts.append("transcribing") } else if isLive { parts.append("not transcribing") }
        if let lines { parts.append("\(lines) lines") }
        if let s = started.flatMap({ Self.clock($0, timeZone: timeZone) }) { parts.append("started \(s)") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The last `n` lines, as the Mac's meeting window shows them.
    public func latest(_ n: Int = 8) -> [TranscriptLine] { Array(transcript.suffix(n)) }

    /// The end of the notes, where the newest are.
    public func notesTail(_ n: Int = 1500) -> String {
        let t = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > n ? String(t.suffix(n)) : t
    }

    /// "2026-11-23T13:02:00Z" → "14:02" in the phone's time zone.
    static func clock(_ iso: String, timeZone: TimeZone) -> String? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let d = f.date(from: iso) ?? plain.date(from: iso) else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let h = c.component(.hour, from: d), m = c.component(.minute, from: d)
        return String(format: "%02d:%02d", h, m)
    }
}

/// A meeting's notes, summary and transcript, from `meeting.get`, or the entry's text from `entry.get` when the Mac
/// has no such meeting.
public struct MeetingDetail: Equatable, Sendable {
    public var title: String?
    public var state: String
    public var summary: String
    public var notes: String
    public var transcript: [TranscriptLine]
    /// Set when it came from `entry.get`: the entry's Markdown.
    public var body: String?
    /// `prepare`, `live`, `summarizing`, `review` or `filed`; empty from older Macs.
    public var stage: String = ""
    /// The Mac's suggestions while the meeting waits for review.
    public var review: MeetingReview?

    public static func meeting(_ o: JSONObject) -> MeetingDetail {
        MeetingDetail(title: o.string("title"), state: o.string("state") ?? "", summary: o.string("summary") ?? "", notes: o.string("notes") ?? "",
                      transcript: TranscriptLine.list(o["transcript"]), body: nil, stage: o.string("stage") ?? "", review: MeetingReview.parse(o))
    }

    public static func entry(_ o: JSONObject) -> MeetingDetail {
        let title = o.string("title") ?? o.obj("frontmatter").string("title")
        return MeetingDetail(title: title, state: "", summary: "", notes: "", transcript: [], body: o.string("body") ?? "")
    }

    /// Whether to offer Edit notes for meeting `id`: the Mac has meeting notes, the id names its project, and the
    /// meeting is neither running nor waiting for its review.
    public func canEditNotes(id: String, notesSupported: Bool) -> Bool {
        notesSupported && body == nil && MeetingNote.scopeOf(id) != nil && !["live", "summarising"].contains(state)
            && !["prepare", "live", "summarizing", "review"].contains(stage)
    }

    /// Whether to try `entry.get` after `meeting.get` failed this way.
    public static func fallsBackToEntry(_ error: Error) -> Bool {
        guard let r = error as? RemoteError else { return false }
        return r.isUnknownMethod || r.code == ErrorCode.notFound
    }

    /// What to say above the notes while the meeting isn't done.
    public var stateNotice: String? {
        switch state {
        case "live": return "This meeting is live."
        case "summarising", "summarizing": return "The Mac is writing its suggestions. They show here to review when they're ready."
        default: return nil
        }
    }

    public var isEmpty: Bool {
        summary.isBlank && notes.isBlank && transcript.isEmpty && (body ?? "").isBlank && review == nil
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
