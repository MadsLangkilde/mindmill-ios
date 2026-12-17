import Foundation

/// The phone's own places: what a tab can hold besides the Mac's sections. The ids are stable and shared with the
/// Android app.
public enum PhoneTab: String, CaseIterable, Sendable, Hashable {
    case home, sessions, knowledge, meetings, factories, work, test, voice, more

    public var title: String {
        switch self {
        case .home: return "Home"
        case .sessions: return "Sessions"
        case .knowledge: return "Knowledge"
        case .meetings: return "Meetings"
        case .factories: return "Factories"
        case .work: return "Work"
        case .test: return "Test"
        case .voice: return "Voice"
        case .more: return "More"
        }
    }

    public var symbol: String {
        switch self {
        case .home: return "house"
        case .sessions: return "bubble.left.and.text.bubble.right"
        case .knowledge: return "books.vertical"
        case .meetings: return "person.2"
        case .factories: return "gearshape.2"
        case .work: return "hammer"
        case .test: return "testtube.2"
        case .voice: return "waveform"
        case .more: return "ellipsis"
        }
    }

    public var about: String {
        switch self {
        case .home: return "The mode's dashboard"
        case .sessions: return "The mode's sessions, those that need you first"
        case .knowledge: return "Facts, decisions, follow-ups, ideas and references"
        case .meetings: return "Upcoming meetings and their notes"
        case .factories: return "The software factories and what waits in them"
        case .work: return "My work, pull requests, backlog and testing"
        case .test: return "Builds to install and test"
        case .voice: return "Talk to MindWheel, hands free"
        case .more: return "Everything else"
        }
    }

    /// The places a mode lists in More when they aren't tabs: its own world. Voice is shared, so it is in More's
    /// shared part instead.
    public static func owned(by mode: Mode) -> [PhoneTab] {
        mode == .plan ? [.sessions, .knowledge, .meetings] : [.sessions, .factories, .work, .test]
    }

    /// The places that can fill a tab slot, in the order Customise lists them (Home and More are fixed).
    public static let pickable: [PhoneTab] = [.sessions, .knowledge, .meetings, .factories, .work, .test, .voice]
}

/// One place a tab or a More row can hold: one of the phone's own, or a section of the Mac's sidebar.
public enum PhonePlace: Hashable, Sendable, Identifiable {
    case phone(PhoneTab)
    case section(NavSection)

    /// Stable: the phone tab's id, or `section:<id>` for a Mac section.
    public var id: String {
        switch self {
        case .phone(let t): return t.rawValue
        case .section(let s): return PhonePlace.sectionPrefix + s.id
        }
    }

    public var title: String {
        switch self {
        case .phone(let t): return t.title
        case .section(let s): return s.title
        }
    }

    public var symbol: String {
        switch self {
        case .phone(let t): return t.symbol
        case .section(let s): return sectionSymbol(s)
        }
    }

    /// A label that fits a tab: a long title takes its longest word that fits.
    public var tabTitle: String {
        let t = title
        if t.count <= 10 { return t }
        if case .section(let s) = self, s.id == "pullRequests" || s.id == "prs" { return "PRs" }
        if let w = t.split(separator: " ").max(by: { $0.count < $1.count }), w.count <= 10 { return String(w) }
        return t
    }

    public var phoneTab: PhoneTab? { if case .phone(let t) = self { return t } else { return nil } }

    static let sectionPrefix = "section:"

    /// The screen at the root of the place in `mode`.
    public func root(mode: Mode, kbSections: Set<String> = []) -> Route {
        switch self {
        case .phone(let t): return PhonePlace.root(t, mode: mode)
        case .section(let s): return s.route(mode: mode, kbSections: kbSections)
        }
    }

    public static func root(_ t: PhoneTab, mode: Mode) -> Route {
        switch t {
        case .home: return .home
        case .sessions: return .sessions(space: mode.rawValue, filter: nil)
        case .knowledge: return .knowledge
        case .meetings: return .meetings
        case .factories: return .factories
        case .work: return .work
        case .test: return .test
        case .voice: return .voice
        case .more: return .more
        }
    }

    /// The place `id` names among `sections`; nil when it names nothing there.
    public static func of(_ id: String, sections: [NavSection]) -> PhonePlace? {
        if let t = PhoneTab(rawValue: id) { return .phone(t) }
        guard id.hasPrefix(sectionPrefix) else { return nil }
        let sid = String(id.dropFirst(sectionPrefix.count))
        return sections.first { $0.id == sid }.map(PhonePlace.section)
    }
}

/// How the tabs of each mode are laid out: Home, three places the user picks, More.
public enum TabLayout {
    public static let slots = 3

    public static func defaults(_ mode: Mode) -> [String] {
        mode == .plan ? ["sessions", "knowledge", "meetings"] : ["sessions", "factories", "work"]
    }

    /// The phone tabs that hold a Mac section, best first: a section a tab holds isn't listed in More.
    public static func holders(ofSection id: String, mode: Mode) -> [PhoneTab] {
        switch id {
        case "home": return [.home]
        case "sessions": return [.sessions]
        case "meetings", "meetingNotes": return [.meetings]
        case "factories": return [.factories]
        case "testing", "test": return [.test, .work]
        case "backlog", "pullRequests", "prs": return [.work]
        case "overview", "myWork": return mode == .build ? [.work] : []
        case "facts", "decisions", "followups", "ideas", "references": return [.knowledge]
        case "voice": return [.voice]
        default: return []
        }
    }

    /// Sections the phone shows elsewhere: Projects is in More's shared part, More is the tab itself.
    static let notInMore: Set<String> = ["home", "more", "project", "projects"]

    /// Every place that can fill a slot in `mode`: the phone's own, then the Mac's sections that no phone place holds.
    public static func pickable(_ mode: Mode, sections: [NavSection]) -> [PhonePlace] {
        PhoneTab.pickable.map(PhonePlace.phone)
            + sections.filter { !notInMore.contains($0.id) && holders(ofSection: $0.id, mode: mode).isEmpty }.map(PhonePlace.section)
    }

    /// The user's three slots, made valid: places that exist, each once, topped up from the defaults.
    public static func slots(_ saved: [String]?, mode: Mode, sections: [NavSection]) -> [PhonePlace] {
        let valid = Set(pickable(mode, sections: sections).map(\.id))
        var ids: [String] = []
        for id in (saved ?? []) + defaults(mode) + PhoneTab.pickable.map(\.rawValue) where valid.contains(id) && !ids.contains(id) {
            ids.append(id)
            if ids.count == slots { break }
        }
        return ids.compactMap { PhonePlace.of($0, sections: sections) }
    }

    /// The whole bar: Home, the slots, More.
    public static func bar(_ saved: [String]?, mode: Mode, sections: [NavSection]) -> [PhonePlace] {
        [.phone(.home)] + slots(saved, mode: mode, sections: sections) + [.phone(.more)]
    }

    public static func serialize(_ ids: [String]) -> String { ids.joined(separator: ",") }

    public static func parse(_ s: String?) -> [String]? {
        guard let s, !s.isEmpty else { return nil }
        return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Which tab of `bar` holds a section; nil when none does, so it is listed in More.
    public static func holder(ofSection id: String, mode: Mode, bar: [PhonePlace]) -> String? {
        if let direct = bar.first(where: { if case .section(let s) = $0 { return s.id == id }; return false }) { return direct.id }
        let tabs = Set(bar.compactMap(\.phoneTab))
        return holders(ofSection: id, mode: mode).first(where: tabs.contains)?.rawValue
    }

    /// More's own part: the mode's sections no tab holds, in the Mac's order, then the mode's own places that aren't
    /// tabs. Test counts as held while Work is a tab, since Work shows testing.
    public static func more(_ mode: Mode, sections: [NavSection], bar: [PhonePlace]) -> [PhonePlace] {
        let tabs = Set(bar.compactMap(\.phoneTab))
        var out: [PhonePlace] = []
        var covered = Set<PhoneTab>()
        for s in sections where !notInMore.contains(s.id) && holder(ofSection: s.id, mode: mode, bar: bar) == nil {
            if let t = holders(ofSection: s.id, mode: mode).first {
                if covered.insert(t).inserted { out.append(.phone(t)) }
            } else {
                out.append(.section(s))
            }
        }
        for t in PhoneTab.owned(by: mode) where !tabs.contains(t) && !covered.contains(t) {
            if t == .test && tabs.contains(.work) { continue }
            out.append(.phone(t))
        }
        return out
    }
}

/// The counts on the tabs and on Plan | Build: only things that wait for the user, never plain totals.
public enum TabBadges {
    /// What waits in a section, counted the way its screen lists it. The Mac's other counts are totals, so they get
    /// none. `extras["inbox"]` is the Inbox screen's own list size.
    public static func waiting(_ s: NavSection, mode: Mode, extras: [String: Int] = [:]) -> Int {
        switch s.id {
        case "sessions", "factories": return s.needsYou
        case "overview", "myWork": return mode == .build ? s.needsYou : 0
        case "inbox": return mode == .plan ? extras["inbox"] ?? 0 : 0
        default: return 0
        }
    }

    /// Counts of the phone's own that no section carries, and the tab that shows them.
    static let extraHolders: [String: PhoneTab] = ["factsToApprove": .knowledge]

    /// Each tab's count in `bar` (by place id); what no tab holds goes on More.
    public static func badges(_ mode: Mode, sections: [NavSection], bar: [PhonePlace], extras: [String: Int] = [:]) -> [String: Int] {
        var out: [String: Int] = [:]
        var seen = Set<String>()
        for s in sections where seen.insert(s.id).inserted {
            let n = waiting(s, mode: mode, extras: extras)
            guard n > 0 else { continue }
            out[TabLayout.holder(ofSection: s.id, mode: mode, bar: bar) ?? PhoneTab.more.rawValue, default: 0] += n
        }
        let tabs = Set(bar.compactMap(\.phoneTab))
        for (key, tab) in extraHolders {
            guard let n = extras[key], n > 0 else { continue }
            out[tabs.contains(tab) ? tab.rawValue : PhoneTab.more.rawValue, default: 0] += n
        }
        return out
    }

    /// Everything that waits in `mode`: shown on its segment of Plan | Build while the user is in the other one.
    public static func modeTotal(_ mode: Mode, sections: [NavSection], extras: [String: Int] = [:]) -> Int {
        var seen = Set<String>()
        let fromSections = sections.filter { seen.insert($0.id).inserted }.reduce(0) { $0 + waiting($1, mode: mode, extras: extras) }
        return fromSections + extraHolders.keys.reduce(0) { $0 + (extras[$1] ?? 0) }
    }

    /// The badge on the other mode's segment; nothing on the mode the user is in.
    public static func otherMode(current: Mode, structure: AppStructure, extras: [Mode: [String: Int]] = [:]) -> [Mode: Int] {
        var out: [Mode: Int] = [:]
        for m in Mode.allCases where m != current {
            let n = modeTotal(m, sections: structure.sections(m), extras: extras[m] ?? [:])
            if n > 0 { out[m] = n }
        }
        return out
    }

    /// A badge's text: the count, or 99+.
    public static func text(_ n: Int) -> String { n > 99 ? "99+" : "\(n)" }
}

/// Where a screen opened from a notification or a link belongs: its mode, its tab, and the screens on top.
public struct DeepTarget: Equatable, Sendable {
    public var mode: Mode
    public var tab: String
    public var path: [Route]

    public init(mode: Mode, tab: String, path: [Route]) {
        self.mode = mode
        self.tab = tab
        self.path = path
    }
}

public enum DeepLink {
    /// The mode and phone place a screen belongs to; nil mode keeps the current one, nil place opens it from More.
    static func home(_ r: Route, current: Mode) -> (Mode, PhoneTab?) {
        switch r {
        case .home: return (current, .home)
        case .sessions(let space, _), .newSession(let space, _, _, _): return (Mode.of(space), .sessions)
        case .sessionChat, .outsideSession: return (current, .sessions)
        case .factories, .factoriesOnly, .factoryBoard, .factoryItem, .factoryEditor, .factorySharing, .newTask: return (.build, .factories)
        case .test, .buildLog: return (.build, .test)
        case .work, .myWork, .pullRequests, .pullRequest, .backlog, .workItem: return (.build, .work)
        case .knowledge, .entry, .facts, .factsToApprove, .followups, .factGraph, .quiz, .newEntry, .tags, .people, .discussions:
            return (.plan, .knowledge)
        case .meetings, .meetingDetail, .meetingNotes, .meetingNote, .macMeeting, .liveMeeting: return (.plan, .meetings)
        case .voice: return (current, .voice)
        default: return (current, nil)
        }
    }

    /// Where `r` opens, given each mode's bar (place ids): the right mode and tab first, then the screen on top unless
    /// it is that tab's root. A place that isn't a tab opens from More.
    public static func target(_ r: Route, current: Mode, bars: [Mode: [String]]) -> DeepTarget {
        let (mode, place) = home(r, current: current)
        let bar = bars[mode] ?? []
        var tab: PhoneTab? = place.flatMap { bar.contains($0.rawValue) ? $0 : nil }
        if tab == nil, place == .test, bar.contains(PhoneTab.work.rawValue) { tab = .work }
        guard let tab else { return DeepTarget(mode: mode, tab: PhoneTab.more.rawValue, path: r == .more ? [] : [r]) }
        return DeepTarget(mode: mode, tab: tab.rawValue, path: r == PhonePlace.root(tab, mode: mode) ? [] : [r])
    }
}
