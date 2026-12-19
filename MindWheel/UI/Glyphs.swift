import SwiftUI

/// MindWheel's own icon set (`Assets.xcassets/Glyphs`, made from the phone icon SVGs by `Scripts/glyphs/symgen.swift`):
/// custom symbols, so they scale with the font like SF Symbols. Each has an outline and a `-fill` variant (solid or
/// duotone), used for what is selected. The same set as the Android app's.
enum Glyph: String, CaseIterable, Sendable {
    case add, allActions = "all-actions", architecture, archive, ask, back, backlog, boardColumn = "board-column", bookmark
    case bug, check, chevronDown = "chevron-down", chevronLeft = "chevron-left", chevronRight = "chevron-right"
    case chevronUp = "chevron-up", close, connection, copy, decision, desktop, dragHandle = "drag-handle", edit, ellipsis
    case epic, eyeOff = "eye-off", eye, factory, facts, failed, feature, filter, followUps = "follow-ups", goals, home
    case idea, inbox, info, instances, knowledge, laneDone = "lane-done", laneInReview = "lane-in-review"
    case laneNeedsYou = "lane-needs-you", laneUpNext = "lane-up-next", laneWorking = "lane-working", link, lock, mac
    case meetingNotes = "meeting-notes", meetings, merged, mic, mindwheel, more, myWork = "my-work", needsYou = "needs-you"
    case network, newSession = "new-session", note, offline, openExternal = "open-external", outsideSessions = "outside-sessions"
    case pause, people, person, phone, pin, play, projects, pullRequest = "pull-request", qrScan = "qr-scan", question
    case refresh, refusal, reminders, research, restart, search, send, sessions, settings, share, skills, sparkle
    case statistics, stop, strategy, success, tags, task, test, thinking, today, trash, update, usage, voice, warning
    case workItem = "work-item", work, working

    /// The asset's name: the outline, or the filled (selected) variant.
    func asset(filled: Bool = false) -> String { "Glyphs/" + rawValue + (filled ? "-fill" : "") }

    /// The set's icon for an SF Symbol name the app used before; nil where the set has none (checkboxes, radio
    /// buttons, numbered circles and other one-offs stay the system's).
    static func replacing(_ symbol: String) -> (Glyph, filled: Bool)? {
        if let g = sf[symbol] { return (g, false) }
        if symbol.hasSuffix(".fill"), let g = sf[String(symbol.dropLast(5))] { return (g, true) }
        return nil
    }

    private static let sf: [String: Glyph] = [
        "house": .home, "bubble.left.and.text.bubble.right": .sessions, "bubble.left.and.bubble.right": .sessions,
        "bubble.left": .sessions, "text.bubble": .sessions, "books.vertical": .knowledge, "book.closed": .knowledge,
        "person.2": .people, "gearshape.2": .factory, "building.2": .factory, "hammer": .work, "square.grid.2x2": .work,
        "testtube.2": .test, "waveform": .voice, "waveform.circle": .voice, "speaker.wave.2": .voice, "mic": .mic,
        "laptopcomputer": .mac, "desktopcomputer": .desktop, "macwindow": .desktop, "iphone": .phone,
        "exclamationmark.bubble": .needsYou, "bell.badge": .reminders, "bell": .reminders, "antenna.radiowaves.left.and.right": .connection,
        "wifi": .connection, "wifi.exclamationmark": .offline, "icloud.slash": .offline, "chart.bar.xaxis": .statistics,
        "chart.bar": .statistics, "gauge.with.dots.needle.50percent": .usage, "calendar": .today, "calendar.upcoming": .today,
        "list.bullet.rectangle": .backlog, "list.bullet": .backlog, "person.crop.circle.badge.checkmark": .myWork,
        "lightbulb": .facts, "checklist": .followUps, "arrow.uturn.forward": .followUps, "flag": .goals, "terminal": .outsideSessions,
        "note.text": .meetingNotes, "sparkles": .sparkle, "sparkle": .sparkle, "wand.and.stars": .sparkle,
        "questionmark.bubble": .question, "questionmark.circle": .question, "hand.raised": .refusal,
        "arrow.right.square": .workItem, "arrow.triangle.merge": .merged, "arrow.triangle.pull": .pullRequest,
        "arrow.triangle.branch": .pullRequest, "xmark.circle": .failed, "exclamationmark.circle": .failed,
        "checkmark.circle": .success, "checkmark.seal": .decision, "checkmark.shield": .success,
        "exclamationmark.triangle": .warning, "exclamationmark.shield": .warning, "info.circle": .info,
        "arrow.down.circle": .update, "arrow.down.app": .update, "arrow.clockwise": .refresh, "hourglass": .thinking,
        "clock": .thinking, "folder": .projects, "folder.badge.gearshape": .projects, "folder.badge.plus": .projects,
        "folder.badge.questionmark": .projects, "square.stack.3d.up": .instances, "point.3.connected.trianglepath.dotted": .network,
        "person.2.wave.2": .network, "person": .person, "person.crop.circle": .person, "person.wave.2": .person, "tag": .tags,
        "puzzlepiece": .skills, "puzzlepiece.extension": .skills, "wrench.and.screwdriver": .skills, "bolt": .allActions,
        "lock": .lock, "doc.text": .note, "text.alignleft": .note, "tray": .inbox, "tray.full": .inbox, "binoculars": .research,
        "globe": .research, "safari": .openExternal, "bookmark": .bookmark, "building.columns": .architecture,
        "gearshape": .settings, "slider.horizontal.3": .filter, "line.3.horizontal.decrease.circle": .filter,
        "magnifyingglass": .search, "plus": .add, "plus.bubble": .newSession, "square.and.pencil": .newSession,
        "xmark": .close, "chevron.backward": .chevronLeft, "chevron.left": .chevronLeft, "chevron.right": .chevronRight,
        "chevron.down": .chevronDown, "chevron.up": .chevronUp, "checkmark": .check, "arrow.up.right.square": .openExternal,
        "arrow.up.right": .openExternal, "square.and.arrow.up": .share, "link": .link, "doc.on.doc": .copy,
        "square.on.square": .copy, "plus.square.on.square": .copy, "doc.on.clipboard": .copy, "trash": .trash,
        "archivebox": .archive, "tray.and.arrow.up": .archive, "pin": .pin, "ellipsis": .ellipsis, "ellipsis.circle": .ellipsis,
        "line.3.horizontal": .dragHandle, "arrow.up.circle": .send, "qrcode.viewfinder": .qrScan, "stop": .stop,
        "stop.circle": .stop, "pause": .pause, "play": .play, "eye": .eye, "eye.slash": .eyeOff, "ladybug": .bug,
        "checkmark.square": .task, "star": .feature, "arrow.uturn.backward": .back, "app.connected.to.app.below": .outsideSessions,
        "rectangle.on.rectangle.angled": .instances, "rectangle.3.group": .work, "sun.max": .today, "checkmark.message": .success,
        "hand.thumbsup": .success, "arrowshape.turn.up.left": .back, "arrow.right.doc.on.clipboard": .copy,
        "text.badge.plus": .add, "lock.open": .lock,
    ]
}

extension Image {
    init(glyph: Glyph, filled: Bool = false) {
        self = filled ? Image(glyph.asset(filled: true)).symbolRenderingMode(.hierarchical) : Image(glyph.asset())
    }

    /// An icon by name: one of the set's (`home`, `needs-you-fill`), the set's replacement for an SF Symbol the app
    /// used, or else that system symbol.
    init(icon name: String) {
        if name.hasSuffix("-fill"), let g = Glyph(rawValue: String(name.dropLast(5))) {
            self.init(glyph: g, filled: true)
        } else if let g = Glyph(rawValue: name) {
            self.init(glyph: g)
        } else if let (g, filled) = Glyph.replacing(name) {
            self.init(glyph: g, filled: filled)
        } else {
            self.init(systemName: name)
        }
    }

    /// An icon by name in its outline or filled variant.
    init(icon name: String, filled: Bool) {
        if filled, let g = Glyph(rawValue: name) ?? Glyph.replacing(name)?.0 {
            self.init(glyph: g, filled: true)
        } else {
            self.init(icon: name)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: LocalizedStringKey, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }

    init(_ title: LocalizedStringKey, glyph: Glyph) {
        self.init { Text(title) } icon: { Image(glyph: glyph) }
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, glyph: Glyph) {
        self.init { Text(title) } icon: { Image(glyph: glyph) }
    }
}
