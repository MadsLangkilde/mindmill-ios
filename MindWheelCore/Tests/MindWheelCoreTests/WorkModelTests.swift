import XCTest
@testable import MindWheelCore

final class WorkModelTests: XCTestCase {
    func testPullRequestParsesTheMacsSnakeCase() {
        let pr = PullRequest.parse(parseJSONObject(#"""
        {"id": 812, "title": "Apple Pay", "repo": "shop-ios", "url": "https://example.com/pr/812", "draft": false,
         "source": "feature/pay", "target": "main", "merge_status": "conflicts", "auto_complete": true,
         "reviewers": [{"name": "Sam", "vote": 10, "required": true, "vote_name": "approved"}],
         "work_items": [4211, "4198"], "open_threads": 2, "threads_total": 3,
         "policies": [{"name": "CI", "kind": "Build", "status": "rejected", "blocking": true, "expired": false}],
         "blockers": ["It has merge conflicts", "The build failed"], "strategies": ["squash", "rebase"], "keep_branch": true,
         "description": "Adds it.",
         "threads": [{"id": 5, "status": "active", "file": "/Pay.swift", "line": 12,
                      "comments": [{"id": 1, "author": "Sam", "content": "Why?", "date": "2026-11-20"}]},
                     {"id": 6, "status": "fixed", "file": "", "comments": []}]}
        """#)!)
        XCTAssertEqual(pr.id, 812)
        XCTAssertEqual(pr.workItems, [4211, 4198])
        XCTAssertEqual(pr.openThreads, 2)
        XCTAssertTrue(pr.hasConflicts && pr.buildFailed && pr.autoComplete && pr.keepBranch)
        XCTAssertFalse(pr.canComplete)
        XCTAssertEqual(pr.reviewers.first?.voteName, "approved")
        XCTAssertEqual(pr.threads.map(\.place), ["/Pay.swift:12", nil])
        XCTAssertEqual(pr.threads.map(\.isOpen), [true, false])
        XCTAssertEqual(pr.threads[0].comments.first?.id, "1")
        XCTAssertEqual(PullRequest.threadStatusTitle("wontFix"), "Won't fix")
        XCTAssertEqual(PullRequest.strategyTitle("noFastForward"), "Merge (no fast-forward)")
    }

    func testGoalParsesAndDropsBlankProgress() {
        let g = Goal.parse(parseJSONObject(#"{"id": "run-10k", "title": "Run 10 km", "horizon": "Q1", "status": "paused", "lastProgress": " ", "openSuggestions": 2}"#)!)
        XCTAssertEqual(g.id, "run-10k")
        XCTAssertNil(g.lastProgress)
        XCTAssertEqual(g.openSuggestions, 2)
        XCTAssertEqual(Goal.statusTitle(g.status), "Paused")
    }
}
