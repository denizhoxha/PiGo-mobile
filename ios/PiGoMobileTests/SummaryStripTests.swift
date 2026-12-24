import XCTest
@testable import PiGoMobile

/// Issue #15: the summary strip's "N needs you" chip counted every unread
/// session — a finished turn is a *review* item, not a blocked-on-you one — and
/// a resolved ask kept the chip lit until the session was viewed.
@MainActor
final class SummaryStripTests: XCTestCase {
    private func makeStore() -> DashboardStore {
        DashboardStore(profile: ServerProfile(id: "sha256:x", label: "phone", urls: ["https://h.example"],
                                              pinnedPublicKey: "", pairedAt: .now, lastURL: nil))
    }

    private func snapshot(_ store: DashboardStore, _ sessions: [[String: JSONValue]]) {
        store.handle(["type": "sessions_snapshot",
                      "sessions": .array(sessions.map { .object($0) })])
    }

    private func session(_ id: String, _ extra: [String: JSONValue] = [:]) -> [String: JSONValue] {
        var o: [String: JSONValue] = ["id": .string(id), "cwd": "/w", "status": "idle"]
        for (k, v) in extra { o[k] = v }
        return o
    }

    /// The reported bug: an idle session whose turn finished is "to review",
    /// never "needs you".
    func testFinishedTurnIsToReviewNotNeedsYou() {
        let store = makeStore()
        snapshot(store, [session("s1", ["unread": true, "unreadReason": "turn_end"])])
        XCTAssertEqual(store.needsYouCount, 0, "a finished turn is not blocked on the user")
        XCTAssertEqual(store.reviewCount, 1)
    }

    /// A session blocked on a question counts once, as needs-you — not also as review.
    func testBlockedSessionIsNeedsYouNotReview() {
        let store = makeStore()
        snapshot(store, [session("s1", ["currentTool": "ask_user", "unread": true, "unreadReason": "input"])])
        XCTAssertEqual(store.needsYouCount, 1)
        XCTAssertEqual(store.reviewCount, 0)
    }

    /// The secondary bug: the ask was answered (everywhere else), the server
    /// cleared `currentTool`, but `unread`/`unreadReason` stay until the session
    /// is viewed. The chip must not stay lit on the resolved ask.
    func testResolvedAskStopsCountingAsNeedsYou() {
        let store = makeStore()
        // The ask arrived while the user was away: unread, reason "input".
        snapshot(store, [session("s1", ["currentTool": "ask_user", "unread": true, "unreadReason": "input"])])
        store.handle(["type": "prompt_request", "sessionId": "s1", "promptId": "p1",
                      "prompt": ["question": "Which version?", "type": "select", "options": ["1.4.0", "1.3.2"]]])
        XCTAssertEqual(store.needsYouCount, 1)
        // Answered from the web dashboard: the prompt is dismissed and the tool
        // cleared; `unread` only clears when the session is viewed.
        store.handle(["type": "prompt_dismiss", "sessionId": "s1", "promptId": "p1"])
        store.handle(["type": "session_updated", "sessionId": "s1", "updates": ["currentTool": .null]])
        XCTAssertEqual(store.needsYouCount, 0, "issue #15: a resolved ask must not keep the chip lit")
        XCTAssertEqual(store.reviewCount, 1, "until viewed, it is a review item")
    }

    /// `currentTool` can linger after the session ended; an ended session never
    /// needs you (upstream `isChatRoutedAskUser`).
    func testEndedSessionWithLingeringAskToolIsNotNeedsYou() {
        let store = makeStore()
        snapshot(store, [session("s1", ["status": "ended", "currentTool": "ask_user",
                                        "unread": true, "unreadReason": "input"])])
        XCTAssertEqual(store.needsYouCount, 0)
        XCTAssertEqual(store.reviewCount, 1)
    }

    /// A file-access permission is a genuine blocked-on-you ask (it never sets
    /// `currentTool`), counted like any other question.
    func testFileAccessPermissionCountsAsNeedsYou() {
        let store = makeStore()
        snapshot(store, [session("s1", ["awaitingFileAccess": true, "unread": true, "unreadReason": "input"])])
        XCTAssertEqual(store.needsYouCount, 1)
        XCTAssertEqual(store.reviewCount, 0)
    }

    /// Review on #19: the row rings on a pending prompt even when `currentTool`
    /// wasn't folded to `ask_user` (a real tool was in flight), so the chip must
    /// ring too — one predicate (`isBlocked`) for both.
    func testPendingPromptRingsTheChipWithoutCurrentTool() {
        let store = makeStore()
        snapshot(store, [session("s1", ["currentTool": "bash"])])
        store.handle(["type": "prompt_request", "sessionId": "s1", "promptId": "p1",
                      "prompt": ["question": "Allow the deploy?", "type": "confirm"]])
        XCTAssertEqual(store.needsYouCount, 1)
        XCTAssertEqual(store.reviewCount, 0)
        XCTAssertTrue(store.folders(showEnded: true, search: "").first?.needsYou == true)
    }

    /// Review on #19: unlike `unreadReason == "input"`, the server re-derives
    /// `awaitingFileAccess` the moment the permission settles (prompt_dismiss →
    /// syncAwaitingFileAccess → session_updated), so it must not linger either.
    func testAwaitingFileAccessClearsWhenThePermissionIsSettled() {
        let store = makeStore()
        snapshot(store, [session("s1", ["awaitingFileAccess": true, "unread": true, "unreadReason": "input"])])
        store.handle(["type": "prompt_request", "sessionId": "s1", "promptId": "p1",
                      "prompt": ["question": "Allow read of src/secrets?", "type": "confirm"]])
        XCTAssertEqual(store.needsYouCount, 1)
        store.handle(["type": "prompt_dismiss", "sessionId": "s1", "promptId": "p1"])
        store.handle(["type": "session_updated", "sessionId": "s1", "updates": ["awaitingFileAccess": false]])
        XCTAssertEqual(store.needsYouCount, 0, "a settled permission must not keep the chip lit")
        XCTAssertEqual(store.reviewCount, 1, "until viewed, it is a review item")
    }

    /// `.active` is an inert resting state upstream (like `idle`), not working:
    /// an active session carrying a stale unread bit is a review item.
    func testActiveUnreadSessionIsAReviewItem() {
        let store = makeStore()
        snapshot(store, [session("s1", ["status": "active", "unread": true, "unreadReason": "turn_end"])])
        XCTAssertEqual(store.needsYouCount, 0)
        XCTAssertEqual(store.reviewCount, 1)
    }

    /// Hidden/archived sessions are not rendered in the list; counting one would
    /// advertise an unreachable target (upstream rollup rule).
    func testHiddenAndArchivedSessionsAreExcluded() {
        let store = makeStore()
        snapshot(store, [session("s1", ["hidden": true, "unread": true, "unreadReason": "turn_end"]),
                         session("s2", ["archived": true, "unread": true, "unreadReason": "turn_end"]),
                         session("s3", ["hidden": true, "currentTool": "ask_user"])])
        XCTAssertEqual(store.needsYouCount, 0)
        XCTAssertEqual(store.reviewCount, 0)
    }

    /// A working session is neither blocked nor settled: nothing to review yet.
    func testWorkingSessionsAreInNeitherCount() {
        let store = makeStore()
        snapshot(store, [session("s1", ["status": "streaming", "unread": true, "unreadReason": "turn_end"]),
                         session("s2", ["status": "active", "resuming": true, "unread": true,
                                        "unreadReason": "turn_end"])])
        XCTAssertEqual(store.needsYouCount, 0)
        XCTAssertEqual(store.reviewCount, 0)
    }

    /// Viewing a session clears its unread bit server-side: the review count
    /// follows (this is what "opening it cleared the chip" was).
    func testViewingAClearsItsReviewItem() {
        let store = makeStore()
        snapshot(store, [session("s1", ["unread": true, "unreadReason": "turn_end"]),
                         session("s2", ["unread": true, "unreadReason": "crash"])])
        XCTAssertEqual(store.reviewCount, 2)
        store.handle(["type": "session_updated", "sessionId": "s1", "updates": ["unread": false]])
        XCTAssertEqual(store.reviewCount, 1)
    }

    /// `needsInput` itself: the raw predicate behind both counts.
    func testNeedsInputPredicate() {
        func blocked(_ extra: [String: JSONValue]) -> Bool {
            SessionInfo(json: .object(session("s", extra)))!.needsInput
        }
        XCTAssertTrue(blocked(["currentTool": "ask_user"]))
        XCTAssertTrue(blocked(["awaitingFileAccess": true]))
        XCTAssertFalse(blocked(["status": "ended", "currentTool": "ask_user"]))
        // The stale-unread case from issue #15.
        XCTAssertFalse(blocked(["unread": true, "unreadReason": "input"]))
        XCTAssertFalse(blocked(["unread": true, "unreadReason": "turn_end"]))
    }
}
