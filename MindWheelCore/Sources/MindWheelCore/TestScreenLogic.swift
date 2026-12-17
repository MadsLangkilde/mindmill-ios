import Foundation

/// Test's Build stays locked until the Mac has said what can be built (`test.sources`) and how its builds are
/// (`test.status`) on this visit; what was cached shows meanwhile, marked as being checked. A spinner only shows if
/// the answer takes longer than a moment.
public enum BuildLock {
    public static let waitingText = "Looking up the branches and sessions you can build…"
    public static let checkingText = "Checking…"
    public static let spinnerDelayMs = 1_000

    public static func locked(sourcesFresh: Bool, statusFresh: Bool) -> Bool { !(sourcesFresh && statusFresh) }
}

/// The line above Build that says exactly what will be built: "Builds: MindWheel from the latest main", or from a
/// session's version on its branch.
public enum BuildTargetLine {
    public static func text(target: String, picked: BuildSource?, sources: TestSources?) -> String {
        "Builds: \(target) from \(from(picked: picked, sources: sources))"
    }

    public static func from(picked: BuildSource?, sources: TestSources?) -> String {
        if let id = TestSources.sessionToBuild(picked, sources), let s = sources?.find(id) ?? picked {
            return "session “\(s.title)”" + (s.branch.map { " on branch \($0)" } ?? "")
        }
        if let title = sources?.localTitle?.trimmingCharacters(in: .whitespaces), !title.isEmpty {
            return title.prefix(1).lowercased() + title.dropFirst()
        }
        if sources?.localLatest == true { return "the latest \(sources?.localBranch ?? "main")" }
        return "the project's own copy" + (sources?.localBranch.map { " on \($0)" } ?? "")
    }
}

/// A target's builds besides the one its card shows: newest first, folded under "Older builds · n".
public enum OlderBuilds {
    public static func title(_ count: Int) -> String { "Older builds · \(count)" }

    public static func of(target: String, deliveries: [Delivery], shown: String?) -> [Delivery] {
        deliveries.filter { $0.target == target && $0.id != shown }
            .sorted { ($0.created ?? 0, $0.number ?? 0) > ($1.created ?? 0, $1.number ?? 0) }
    }

    /// What "Delete older builds" removes: everything but builds still building (stop those first).
    public static func deletable(_ builds: [Delivery]) -> [Delivery] { builds.filter { !$0.isBuilding } }
}
