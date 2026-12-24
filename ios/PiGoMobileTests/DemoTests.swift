import XCTest
@testable import PiGoMobile

@MainActor
final class DemoTests: XCTestCase {
    func testDemoSeedsSessionsTranscriptAndQuestionWithoutAServer() {
        let store = DashboardStore(profile: .demo)
        XCTAssertTrue(store.isDemo)
        store.start()
        XCTAssertEqual(store.connection, .connected)
        XCTAssertEqual(store.sessions.count, 4)
        XCTAssertEqual(store.pendingPrompts("demo-release-notes").count, 1)
        // The demo shows both attention states (issue #15): one session blocked
        // on a question, one finished turn waiting to be reviewed.
        XCTAssertEqual(store.needsYouCount, 1)
        XCTAssertEqual(store.reviewCount, 1)
        let rows = ChatRow.build(from: store.transcript("demo-dark-mode").timeline, showThinking: true, showTools: true)
        XCTAssertTrue(rows.contains { if case .activity = $0 { return true }; return false })
        XCTAssertEqual(ServerProfile.demo.displayName, "Demo")
    }

    func testAnsweringTheDemoQuestionClearsIt() {
        let store = DashboardStore(profile: .demo)
        store.start()
        let q = store.pendingPrompts("demo-release-notes")[0]
        store.answer(q, answer: "1.4.0 (unreleased)")
        XCTAssertTrue(store.pendingPrompts("demo-release-notes").isEmpty)
        // The demo plays the server's part: dismiss + cleared tool → no longer
        // blocked on the user.
        XCTAssertEqual(store.needsYouCount, 0)
        guard case .assistant(let m)? = store.transcript("demo-release-notes").items.last else { return XCTFail() }
        XCTAssertTrue(m.text.contains("1.4.0"))
    }

    /// Like the real server, opening a session clears its unread bit — the
    /// "to review" chip follows (issue #15).
    func testOpeningADemoSessionClearsItsUnreadBit() {
        let store = DashboardStore(profile: .demo)
        store.start()
        XCTAssertEqual(store.reviewCount, 1)
        store.open(sessionId: "demo-dark-mode")
        XCTAssertEqual(store.reviewCount, 0)
    }
}
