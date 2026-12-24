import XCTest
@testable import PiGoMobile

/// Issue #16: every session on one git branch rendered the branch as its title, so
/// parallel sessions were indistinguishable in the list, the chat header and search.
@MainActor
final class SessionTitleTests: XCTestCase {
    private func session(_ json: [String: JSONValue]) -> SessionInfo {
        guard let s = SessionInfo(json: .object(json)) else { XCTFail("session did not decode"); return SessionInfo(json: ["id": "x"])! }
        return s
    }

    private let started = Date().addingTimeInterval(-180)   // 3 min ago
    /// The branch from the bug report, as a wire value and as the string it holds.
    private static let branchValue: JSONValue = .string("fix/remove-composer-done")
    private var branch: JSONValue { Self.branchValue }
    private var branchName: String { "fix/remove-composer-done" }

    func testGitBranchIsNeverTheTitle() {
        let s = session([
            "id": "a", "cwd": "/w/pi-agent-dashboard-ios", "status": "idle",
            "gitBranch": branch, "startedAt": .number(started.timeIntervalSince1970 * 1000),
        ])
        XCTAssertNotEqual(s.displayTitle, branchName)
        XCTAssertNotEqual(s.displayTitle, s.folderName, "the folder header already shows the folder name")
        XCTAssertTrue(s.displayTitle.hasPrefix("Started "), "got \(s.displayTitle)")
    }

    func testTwoSessionsOnTheSameBranchGetDifferentTitles() {
        let older = Date().addingTimeInterval(-5400)        // 90 min ago
        let a = session(["id": "a", "cwd": "/w/repo", "status": "idle", "gitBranch": branch,
                         "startedAt": .number(started.timeIntervalSince1970 * 1000)])
        let b = session(["id": "b", "cwd": "/w/repo", "status": "idle", "gitBranch": branch,
                         "startedAt": .number(older.timeIntervalSince1970 * 1000)])
        XCTAssertEqual(a.gitBranch, b.gitBranch)
        XCTAssertEqual(a.gitBranch, branchName)
        XCTAssertNotEqual(a.displayTitle, b.displayTitle, "same branch must not produce the same title")
    }

    func testServerNameStillWins() {
        let s = session(["id": "a", "cwd": "/w/repo", "status": "idle", "name": "Add dark mode",
                         "gitBranch": branch, "firstMessage": "please add dark mode"])
        XCTAssertEqual(s.displayTitle, "Add dark mode")
    }

    func testFirstMessageIsUsedWhenThereIsNoName() {
        let s = session(["id": "a", "cwd": "/w/repo", "status": "idle", "firstMessage": "Find and fix the failing test",
                         "gitBranch": branch])
        XCTAssertEqual(s.displayTitle, "Find and fix the failing test")
    }

    func testFirstMessageSnippetIsOneLineAndEndsOnAWordBoundary() {
        let long = (1...40).map { "word\($0)" }.joined(separator: " ") + " and then some more trailing text"
        let s = session(["id": "a", "cwd": "/w/repo", "status": "idle",
                         "firstMessage": .string(long), "gitBranch": branch])
        let title = s.displayTitle
        XCTAssertLessThanOrEqual(title.count, 81, "snippet plus ellipsis")
        XCTAssertFalse(title.contains("\n"))
        XCTAssertTrue(title.hasSuffix("…"))
        XCTAssertFalse(title.hasSuffix("word"), "must not cut mid-word: \(title)")

        let multiline = session(["id": "b", "cwd": "/w/repo", "status": "idle",
                                 "firstMessage": .string("  fix   the\n\nlogin  test  "), "gitBranch": branch])
        XCTAssertEqual(multiline.displayTitle, "fix the login test", "whitespace must be collapsed")
    }

    func testStartTitleUnits() {
        func title(_ secondsAgo: Double) -> String {
            session(["id": "a", "cwd": "/w/repo", "status": "idle",
                     "startedAt": .number(Date().addingTimeInterval(-secondsAgo).timeIntervalSince1970 * 1000)]).startedTitle
        }
        XCTAssertEqual(title(10), "Started just now")
        XCTAssertEqual(title(200), "Started 3 min ago")
        // Not exactly 7200s: the timestamp round-trips through *1000/1000, and a
        // reconstructed start a few microseconds late truncates to 7199s —
        // right at the hour boundary that flipped this to "1 hr ago" on a run.
        XCTAssertEqual(title(7_260), "Started 2 hr ago")
        XCTAssertEqual(title(90_000), "Started yesterday")
        XCTAssertEqual(title(260_000), "Started 3 days ago")
    }

    func testStartTitleIsTheRealStartEvenWhenActivityIsRecent() {
        let s = session(["id": "a", "cwd": "/w/repo", "status": "idle", "gitBranch": branch,
                         "startedAt": .number(Date().addingTimeInterval(-260_000).timeIntervalSince1970 * 1000),
                         "lastActivityAt": .number(Date().addingTimeInterval(-120).timeIntervalSince1970 * 1000)])
        XCTAssertEqual(s.displayTitle, "Started 3 days ago",
                       "the title says *started*: recent last-activity must not relabel it (badgeDate is the badge's job)")
    }

    func testSessionWithNoTimestampFallsBackToTheFolder() {
        let s = session(["id": "a", "cwd": "/w/repo", "status": "ended", "gitBranch": branch])
        XCTAssertEqual(s.displayTitle, "repo")
    }

    func testSearchFindsAnUnnamedSessionByItsStartTitle() {
        let store = DashboardStore(profile: ServerProfile(id: "x", label: "p", urls: [], pinnedPublicKey: "",
                                                          pairedAt: .now, lastURL: nil))
        store.handle(["type": "sessions_snapshot", "sessions": [
            ["id": "a", "cwd": "/w/repo", "status": "idle", "gitBranch": branch,
             "startedAt": .number(started.timeIntervalSince1970 * 1000)],
        ]])
        let byTitle = store.folders(showEnded: true, search: "started 3 min", keeping: nil)
        XCTAssertEqual(byTitle.flatMap(\.sessions).map(\.id), ["a"])
        let byBranch = store.folders(showEnded: true, search: branchName, keeping: nil)
        XCTAssertTrue(byBranch.isEmpty, "the branch is no longer part of any title")
    }
}
