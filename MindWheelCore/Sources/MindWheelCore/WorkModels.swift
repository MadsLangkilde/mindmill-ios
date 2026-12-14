import Foundation

/// A pull request as `prs.list` and `pr.get` give it (snake case, as `kb pr list --json`).
public struct PullRequest: Equatable, Sendable, Identifiable, Hashable {
    public struct Reviewer: Equatable, Sendable, Hashable {
        public var name: String
        public var vote: Int
        public var required: Bool
        public var voteName: String
    }

    public struct Policy: Equatable, Sendable, Hashable {
        public var name: String
        public var kind: String
        public var status: String
        public var blocking: Bool
        public var expired: Bool
    }

    public struct Comment: Equatable, Sendable, Hashable, Identifiable {
        public var id: String
        public var author: String
        public var content: String
        public var date: String
    }

    public struct Thread: Equatable, Sendable, Hashable, Identifiable {
        public var id: Int
        public var status: String
        public var file: String
        public var line: Int?
        public var comments: [Comment]

        public var isOpen: Bool { status == "active" || status == "pending" }
        /// Where the comment is ("Sources/App.swift:12"), or nil for a general comment.
        public var place: String? {
            guard !file.isEmpty else { return nil }
            return line.map { "\(file):\($0)" } ?? file
        }
    }

    public var id: Int
    public var title: String
    public var repo: String
    public var scope: String
    public var url: String
    public var draft: Bool
    public var author: String
    public var source: String
    public var target: String
    public var mergeStatus: String
    public var autoComplete: Bool
    public var reviewers: [Reviewer]
    public var workItems: [Int]
    public var openThreads: Int
    public var threadsTotal: Int
    public var policies: [Policy]
    public var blockers: [String]
    public var strategies: [String]
    public var keepBranch: Bool
    public var description: String?
    public var threads: [Thread]
    /// For recently closed ones: completed or abandoned.
    public var status: String

    public var canComplete: Bool { blockers.isEmpty }
    public var hasConflicts: Bool { mergeStatus == "conflicts" }
    public var buildFailed: Bool { policies.contains { $0.kind == "Build" && $0.status == "rejected" } }
    public var hasBuild: Bool { policies.contains { $0.kind == "Build" } }

    public static func parse(_ o: JSONObject) -> PullRequest {
        PullRequest(
            id: o.int("id") ?? 0, title: o.string("title") ?? "", repo: o.string("repo") ?? "", scope: o.string("scope") ?? "",
            url: o.string("url") ?? "", draft: o.bool("draft") == true, author: o.string("author") ?? "",
            source: o.string("source") ?? "", target: o.string("target") ?? "", mergeStatus: o.string("merge_status") ?? "",
            autoComplete: o.bool("auto_complete") == true,
            reviewers: o.objects("reviewers").map {
                Reviewer(name: $0.string("name") ?? "", vote: $0.int("vote") ?? 0, required: $0.bool("required") == true,
                         voteName: $0.string("vote_name") ?? "no vote")
            },
            workItems: (o["work_items"]?.array ?? []).compactMap { v in
                if case .number(let n) = v { return Int(n) }
                return v.text.flatMap { Int($0) }
            },
            openThreads: o.int("open_threads") ?? o.int("openThreads") ?? 0,
            threadsTotal: o.int("threads_total") ?? 0,
            policies: o.objects("policies").map {
                Policy(name: $0.string("name") ?? "", kind: $0.string("kind") ?? "", status: $0.string("status") ?? "",
                       blocking: $0.bool("blocking") == true, expired: $0.bool("expired") == true)
            },
            blockers: o.strings("blockers"), strategies: o.strings("strategies"), keepBranch: o.bool("keep_branch") == true,
            description: o.string("description"),
            threads: o.objects("threads").map { t in
                Thread(id: t.int("id") ?? 0, status: t.string("status") ?? "active", file: t.string("file") ?? "", line: t.int("line"),
                       comments: t.objects("comments").map {
                           Comment(id: $0.text("id") ?? UUID().uuidString, author: $0.string("author") ?? "", content: $0.string("content") ?? "",
                                   date: $0.string("date") ?? "")
                       })
            },
            status: o.string("status") ?? ""
        )
    }

    public static let votes = [("approve", "Approve"), ("approve-with-suggestions", "Approve with suggestions"),
                               ("wait-for-author", "Wait for author"), ("reject", "Reject"), ("reset", "Reset my vote")]

    public static let threadStatuses = [("active", "Active"), ("fixed", "Fixed"), ("wontFix", "Won't fix"), ("closed", "Closed")]

    public static let commentModes = [("withMe", "Go through them with me"), ("simpleOnly", "Handle simple ones, ask me the rest"),
                                      ("all", "Handle all without asking")]

    public static func threadStatusTitle(_ s: String) -> String {
        switch s {
        case "active": return "Active"
        case "pending": return "Pending"
        case "fixed": return "Fixed"
        case "wontFix": return "Won't fix"
        case "closed": return "Closed"
        case "byDesign": return "By design"
        default: return humanize(s)
        }
    }

    public static func strategyTitle(_ s: String) -> String {
        switch s {
        case "squash": return "Squash commit"
        case "noFastForward": return "Merge (no fast-forward)"
        case "rebase": return "Rebase and fast-forward"
        case "rebaseMerge": return "Semi-linear merge"
        default: return humanize(s)
        }
    }
}

/// A goal as `goals.list` gives it.
public struct Goal: Equatable, Sendable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var horizon: String
    public var status: String
    public var lastProgress: String?
    public var openSuggestions: Int

    public static func parse(_ o: JSONObject) -> Goal {
        Goal(id: o.text("id") ?? "", title: o.string("title") ?? "", horizon: o.string("horizon") ?? "", status: o.string("status") ?? "active",
             lastProgress: o.string("lastProgress").flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 },
             openSuggestions: o.int("openSuggestions") ?? 0)
    }

    public static let statuses = [("active", "Active"), ("paused", "Paused"), ("achieved", "Achieved"), ("dropped", "Dropped")]

    public static func statusTitle(_ s: String) -> String { statuses.first { $0.0 == s }?.1 ?? humanize(s) }
}
