import XCTest
import UIKit

/// Drives the real app (demo mode, no server) through a streaming reply and checks what a
/// person would see at each moment. Run by `ios/ops/05-release.sh` on iPhone and iPad.
final class StreamingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiOpen", "demo-dark-mode"]
        app.launch()
    }

    private func texts(containing s: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s))
    }

    private var composer: XCUIElement { app.textViews["composer"] }

    private func send(_ message: String) {
        let field = composer
        XCTAssertTrue(field.waitForExistence(timeout: 10), "composer")
        field.tap()
        field.typeText(message)
        app.buttons["send"].tap()
    }

    /// The reply thinks, reads a file, thinks again and answers. At no moment may a thought be
    /// on screen twice (the bug from 1.0.4/1.0.5), and the finished turn must read: question,
    /// Worked card, answer.
    func testStreamingReplyShowsEachThoughtOnceAndEndsWithTheAnswer() {
        send("Tell me about this project")
        let firstThought = "The user wants"
        let secondThought = "nothing really runs"
        XCTAssertTrue(texts(containing: firstThought).firstMatch.waitForExistence(timeout: 10), "first thought streams")
        XCTAssertEqual(texts(containing: firstThought).count, 1, "thought shown twice while streaming")

        // Sample the screen while it streams.
        let deadline = Date().addingTimeInterval(15)
        var sawWorked = false
        while Date() < deadline {
            XCTAssertLessThanOrEqual(texts(containing: firstThought).count, 1, "first thought duplicated")
            XCTAssertLessThanOrEqual(texts(containing: secondThought).count, 1, "second thought duplicated")
            XCTAssertLessThanOrEqual(app.staticTexts.matching(identifier: "chat-thinking").count, 1,
                                     "'Thinking…' shown twice")
            if app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Worked' OR label BEGINSWITH 'Working'")).count > 0 {
                sawWorked = true
            }
            if texts(containing: "so nothing really ran").count > 0, app.buttons["send"].exists,
               app.staticTexts["Tell me about this project"].exists, !app.buttons["Stop"].exists { break }
            usleep(150_000)
        }
        XCTAssertTrue(sawWorked, "the read step was grouped into a Worked card")
        XCTAssertTrue(texts(containing: "so nothing really ran").firstMatch.waitForExistence(timeout: 10), "answer shown")
        XCTAssertEqual(texts(containing: "so nothing really ran").count, 1, "answer shown once")
        XCTAssertLessThanOrEqual(texts(containing: firstThought).count, 1)
        XCTAssertLessThanOrEqual(texts(containing: secondThought).count, 1)
        XCTAssertTrue(composer.exists, "composer still there")
    }

    /// View options: the preview follows the switches.
    func testViewOptionsPreviewFollowsReasoningSwitch() {
        app.buttons["More"].firstMatch.tap()
        app.buttons["View options…"].tap()
        let preview = app.otherElements["Preview of the chat with these options"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let thought = preview.buttons.matching(identifier: "thought-toggle")
        XCTAssertGreaterThan(thought.count, 0, "demo shows reasoning (folded) in the preview")
        let toggle = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Reasoning blocks'")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertEqual(thought.count, 0, "turning reasoning off hides it in the preview")
    }

    /// Send: the WHOLE message goes, the field clears and keeps focus for the next one.
    /// (Hardware Return is covered by ComposerTextViewTests: XCUITest can't send hardware keys.)
    func testSendSendsWholeMessageClearsAndKeepsFocus() {
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Ship the whole sentence please")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Ship the whole sentence please"].waitForExistence(timeout: 5),
                      "the full message was sent")
        XCTAssertEqual((composer.value as? String) ?? "", "", "field cleared after sending")
        XCTAssertTrue(composer.hasKeyboardFocusValue, "field keeps focus")
        composer.typeText("next")
        XCTAssertEqual(composer.value as? String, "next", "typing continues without tapping the field")
    }

    /// Issue #5: focus can be given up without dragging the keyboard away — tapping the
    /// transcript releases the composer. (The keyboard's Done accessory was removed by
    /// issue #14; the headless simulator never shows a keyboard anyway.)
    func testTappingTheTranscriptReleasesComposerFocus() {
        send("Ship the whole sentence please")
        let bubble = app.staticTexts["Ship the whole sentence please"].firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 5), "the sent message is in the transcript")
        XCTAssertTrue(composer.hasKeyboardFocusValue, "focus is kept after sending")
        bubble.tap()
        let deadline = Date().addingTimeInterval(3)
        while composer.hasKeyboardFocusValue, Date() < deadline { usleep(100_000) }
        XCTAssertFalse(composer.hasKeyboardFocusValue, "tapping the transcript gives up focus")
    }

    /// A long thought streams in a box of fixed height (the chat doesn't keep moving), folds by
    /// itself when done, and the finished turn leaves the answer on screen (no blank view).
    func testLiveThoughtIsCappedFoldsWhenDoneAndAnswerStaysOnScreen() {
        send("Tell me about this project")
        let body = app.descendants(matching: .any)["thought-body"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10), "live thought is shown while it streams")
        var tallest: CGFloat = 0
        let deadline = Date().addingTimeInterval(25)
        let answer = texts(containing: "so nothing really ran").firstMatch
        while Date() < deadline, !(answer.exists && !app.buttons["Stop"].exists) {
            // One atomic read: the thought may fold between "exists" and "frame".
            if let snap = try? body.snapshot() { tallest = max(tallest, snap.frame.height) }
            usleep(120_000)
        }
        XCTAssertGreaterThan(tallest, 40, "the thought was visible")
        XCTAssertLessThanOrEqual(tallest, 140, "the live thought box keeps its height (was \(tallest))")
        sleep(1)
        XCTAssertFalse(app.descendants(matching: .any)["thought-body"].exists, "the thought folded when it was complete")
        XCTAssertTrue(answer.exists, "answer shown")
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.intersects(answer.frame) && answer.isHittable, "the answer is on screen, not scrolled away")

        // Opening a finished thought by hand shows it, and it stays open.
        let toggles = app.buttons.matching(identifier: "thought-toggle")
        toggles.element(boundBy: toggles.count - 1).tap()
        XCTAssertTrue(app.descendants(matching: .any)["thought-body"].waitForExistence(timeout: 2))
    }

    /// Thoughts of finished turns start folded.
    func testFinishedThoughtsStartFolded() {
        XCTAssertTrue(app.buttons["thought-toggle"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["thought-body"].exists)
    }

    /// Issue #7: the toggle works while the thought streams — tapping "Thinking…" folds the
    /// live box, tapping again opens it (the tap was a no-op until the thought finished). The
    /// release-notes session holds a thought that streams and never finishes, so every step
    /// here is deterministic; the hand choice also sticks while the thought keeps streaming.
    func testThinkingHeaderTogglesWhileTheThoughtStreams() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiOpen", "demo-release-notes"]
        app.launch()

        let toggle = app.buttons["thought-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "the live thought shows its header")
        let body = app.descendants(matching: .any)["thought-body"].firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 5), "a streaming thought is open")

        toggle.tap()
        XCTAssertTrue(body.waitForNonExistence(timeout: 3), "tapping the header folds the streaming thought (issue #7)")
        toggle.tap()
        XCTAssertTrue(body.waitForExistence(timeout: 3), "tapping again opens it again")
        sleep(1)
        XCTAssertTrue(body.exists, "the hand choice sticks while the thought streams")
    }

    /// Issue #7 at the pace of the issue itself: a fresh reply streams a growing thought, and
    /// the header tap folds it and opens it again mid-stream — the box grows while it streams,
    /// which is what made the tap miss in manual reproduction. Quarter speed gives a wide window.
    func testThinkingHeaderCollapsesAGrowingThoughtMidStream() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiOpen", "demo-dark-mode", "-PiDemoStreamRate", "4"]
        app.launch()

        let composer = app.textViews["composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "composer")
        composer.tap()
        composer.typeText("Tell me about this project")
        app.buttons["send"].tap()

        // The session already holds a finished "Thought"; the live one is still labelled
        // "Thinking…". It streams for ~10 s at quarter speed — a wide window for the tap.
        let toggle = app.buttons.matching(identifier: "thought-toggle")
            .matching(NSPredicate(format: "label CONTAINS 'Thinking'")).firstMatch
        let body = app.descendants(matching: .any)["thought-body"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 15), "the live thought header shows")
        XCTAssertTrue(body.waitForExistence(timeout: 5), "the live thought is open while it streams")

        toggle.tap()
        XCTAssertTrue(body.waitForNonExistence(timeout: 3), "tapping the header folds the streaming thought (issue #7)")
        toggle.tap()
        XCTAssertTrue(body.waitForExistence(timeout: 3), "tapping again opens it again")
    }

    /// Issue #6: scrolling up while the reply streams must move the transcript and keep it
    /// there — the streaming deltas must not yank the view back to the bottom. The view stays
    /// put until the scroll-to-latest arrow asks for the bottom again. The reply streams at a
    /// quarter speed (-PiDemoStreamRate) so the swipe lands well inside the turn: every
    /// automation call costs seconds, which is why the issue could not be reproduced at pace.
    func testScrollingUpMidStreamStaysPutUntilUserAsksForTheBottom() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiOpen", "demo-dark-mode", "-PiDemoStreamRate", "4"]
        app.launch()

        let composer = app.textViews["composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "composer")
        composer.tap()
        composer.typeText("Tell me about this project")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The user wants'"))
            .firstMatch.waitForExistence(timeout: 20), "the reply is streaming")

        // Swipe the transcript toward the older content (finger moves down).
        let transcript = app.scrollViews["transcript"]
        XCTAssertTrue(transcript.waitForExistence(timeout: 5), "transcript scroll view")
        transcript.swipeDown()
        let latest = app.buttons["Scroll to latest"]
        XCTAssertTrue(latest.waitForExistence(timeout: 5),
                      "swiping away mid-turn releases the bottom anchor (issue #6)")

        // Let the whole turn finish at stream pace; the view must not snap back to the bottom.
        XCTAssertTrue(app.buttons["Stop"].waitForNonExistence(timeout: 90),
                      "the turn ended (the Stop button went away)")
        XCTAssertTrue(latest.exists, "the view stayed where the user left it while the turn streamed")

        // The arrow gives the bottom back. The answer is checked only once the view is back at
        // the bottom: while the view stays put mid-turn, the answer can rest outside the lazy
        // stack's materialized window — rendered, but absent from the accessibility tree, where
        // XCUITest cannot see it. (An immediate `.exists` here passed or failed with the
        // keyboard accessory's incidental 44pt of layout, not with the app's behaviour — #14.)
        latest.tap()
        XCTAssertTrue(latest.waitForNonExistence(timeout: 8), "following the latest resumes")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'so nothing really ran'"))
            .firstMatch.waitForExistence(timeout: 5), "the answer is shown once at the bottom")
    }


    /// The token pill under the title sits on a solid band: conversation text scrolled beneath
    /// it is covered, never drawn through it (seen in the 1.0.6 store screenshots). Once the
    /// chat is bottom-anchored (issue #4) rows resting under the band are normal, and
    /// `isHittable` can't tell "hidden behind the opaque band" from "drawn on top of it" — so
    /// the check is pixel based: in the band row, faint deviations are the pill itself (its
    /// stroke and grey text) and strong ones are conversation content (a navy user bubble, dark
    /// assistant ink) — a glyph of a row showing through the band deviates strongly outside the
    /// pill's span.
    ///
    /// The "token-capsule" element reports the whole band row (the identifier sits on the pill,
    /// but SwiftUI reports the framed wrapper's extent), and on iPad the session sidebar floats
    /// over the band's left end, where its rows are legitimate pixels — so the scan covers the
    /// band beside the sidebar. A fitted transcript leaves blank space behind the band, so the
    /// test first sends one turn: once the transcript overflows, the bottom-anchored chat rests
    /// rows under the band at rest and no gesture is needed.
    func testTokenStripCoversTextScrolledUnderIt() {
        // A transcript that fits the viewport leaves blank space behind the band, where a
        // transparent band shows nothing to cover; one extra turn makes the transcript overflow,
        // so rows rest under the band at rest (the chat is bottom-anchored, issue #4).
        send("Summarise what this project is about in a few sentences.")
        let thinking = app.staticTexts["chat-thinking"].firstMatch
        let working = app.staticTexts["chat-working"].firstMatch
        XCTAssertTrue(thinking.waitForExistence(timeout: 10) || working.waitForExistence(timeout: 1),
                      "the sent prompt starts a turn")
        XCTAssertTrue(thinking.waitForNonExistence(timeout: 40), "the turn stops thinking")
        XCTAssertTrue(working.waitForNonExistence(timeout: 10), "the turn ends")
        sleep(1)
        let capsule = app.descendants(matching: .any)["token-capsule"].firstMatch
        XCTAssertTrue(capsule.waitForExistence(timeout: 10), "the token pill shows up")
        sleep(1)
        let cap = capsule.frame
        XCTAssertGreaterThan(cap.height, 10, "the token strip has a pill")
        // On iPad the sidebar overlay covers the band's left end; only clamp when it is a
        // full-height column that leaves the band's right end visible (never on iPhone, where
        // the list sits behind the navigation stack at full-window size).
        var scan = cap.insetBy(dx: 4, dy: 2)
        let sidebar = app.descendants(matching: .any)["sessions-sidebar"].firstMatch
        if sidebar.exists, sidebar.frame.minX <= cap.minX + 1, sidebar.frame.maxY >= cap.maxY,
           sidebar.frame.maxX < cap.maxX - 100 {
            scan.origin.x = sidebar.frame.maxX + 4
            scan.size.width = cap.maxX - 4 - scan.origin.x
        }
        XCTAssertGreaterThan(scan.width, 150, "the band beside the sidebar is wide enough to check")
        guard let png = XCUIScreen.main.screenshot().image.pngData(),
              let src = CGImageSourceCreateWithData(png as CFData, nil),
              let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            XCTFail("could not take and decode a simulator screenshot")
            return
        }
        let scale = Double(full.width) / Double(app.windows.firstMatch.frame.width)
        guard scale > 1 else { XCTFail("screenshot is not hi-res: \(full.width)px wide"); return }
        let rect = CGRect(x: scan.minX * scale, y: scan.minY * scale,
                          width: scan.width * scale, height: scan.height * scale)
        guard let crop = full.cropping(to: rect) else { XCTFail("could not crop the band"); return }
        let cw = crop.width, ch = crop.height
        let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: cw, height: ch))
        guard let ctx, let buf = ctx.data?.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * ch) else {
            XCTFail("could not read screenshot pixels")
            return
        }
        // Per row the first columns are plain band; each pixel is compared with its own row's
        // edge pixel, so a flipped buffer can't fake a pass.
        var faint = [Bool](repeating: false, count: cw)
        var strong = [Bool](repeating: false, count: cw)
        for row in 0 ..< ch {
            let edge = row * ctx.bytesPerRow + 8 * 4
            let ref = (Double(buf[edge]), Double(buf[edge + 1]), Double(buf[edge + 2]))
            for x in 0 ..< cw {
                let i = row * ctx.bytesPerRow + x * 4
                let d = max(abs(Double(buf[i]) - ref.0), abs(Double(buf[i + 1]) - ref.1),
                            abs(Double(buf[i + 2]) - ref.2)) / 255
                if d > 0.08 { faint[x] = true }
                if d > 0.5 { strong[x] = true }
            }
        }
        guard let first = faint.firstIndex(of: true), let last = faint.lastIndex(of: true),
              last - first > 40 else {
            XCTFail("the pill was not found in the band row")
            return
        }
        // Strong deviations outside the pill's span (plus anti-aliasing slack) are conversation
        // text showing through the band.
        var offenders = 0
        for x in 0 ..< cw where strong[x] && (x < first - 4 || x > last + 4) {
            offenders += 1
            if offenders > 3 { break }
        }
        XCTAssertEqual(offenders, 0,
                       "\(offenders) conversation pixels beside the token pill — text shows through the band")
    }



    /// "Remove from sidebar" really removes a folder that still has live sessions, and
    /// Filter ▸ Hidden folders brings it back.
    func testRemoveFolderFromSidebarAndShowItAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiResetHidden"]
        app.launch()
        let header = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'api-server'")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        let actions = app.buttons.matching(identifier: "Folder actions")
        actions.element(boundBy: actions.count - 1).tap()   // api-server is the last folder
        app.buttons["Remove from sidebar"].tap()
        XCTAssertTrue(header.waitForNonExistence(timeout: 3), "folder removed although it has a live session")

        app.buttons["Filter"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hidden folders'")).firstMatch.tap()
        app.buttons["api-server"].tap()
        XCTAssertTrue(header.waitForExistence(timeout: 3), "folder shown again")
    }


    /// "New session here" goes straight to the session page, which shows the start-up and then
    /// becomes the session — no second tap.
    func testNewSessionHereOpensTheSessionPageAtOnce() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiResetHidden", "-PiDemoSpawnDelay", "9000"]
        app.launch()
        let actions = app.buttons.matching(identifier: "Folder actions")
        XCTAssertTrue(actions.firstMatch.waitForExistence(timeout: 10))
        actions.element(boundBy: actions.count - 1).tap()
        app.buttons["New session here"].tap()
        let starting = app.descendants(matching: .any)["starting-page"].firstMatch
        XCTAssertTrue(starting.waitForExistence(timeout: 4), "the session page opens right away, showing start-up")
        XCTAssertFalse(app.buttons["Folder actions"].isHittable, "we left the list")
        XCTAssertTrue(app.staticTexts["Ready for your first task"].waitForExistence(timeout: 15),
                      "it becomes the session by itself")
        XCTAssertTrue(app.textViews["composer"].exists)
        app.buttons["Explain what this project does"].tap()
        XCTAssertEqual(app.textViews["composer"].value as? String, "Explain what this project does")
    }


    /// A start the dashboard gave up on: the page says why and offers recovery.
    func testFailedStartShowsWhyAndOffersMoreTime() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiResetHidden", "-PiDemoSpawnDelay", "1500", "-PiDemoSpawnFail"]
        app.launch()
        let actions = app.buttons.matching(identifier: "Folder actions")
        XCTAssertTrue(actions.firstMatch.waitForExistence(timeout: 10))
        actions.element(boundBy: actions.count - 1).tap()
        app.buttons["New session here"].tap()
        XCTAssertTrue(app.staticTexts["Couldn't start the session"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["retry-more-time"].exists, "offers more time when the dashboard waited 30 s")
        XCTAssertTrue(app.buttons["Try again"].exists)
        XCTAssertTrue(app.buttons["Back"].isHittable, "no toast covering the page")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'pi started in'")).count, 1,
                       "the reason is shown once")
    }

    private func newSessionInLastFolder(_ app: XCUIApplication) {
        let actions = app.buttons.matching(identifier: "Folder actions")
        XCTAssertTrue(actions.firstMatch.waitForExistence(timeout: 10))
        actions.element(boundBy: actions.count - 1).tap()
        app.buttons["New session here"].tap()
    }

    /// A project with a setup script you haven't allowed: the app shows the script, runs it
    /// once allowed (with its output live), then starts the session by itself.
    func testNewSessionAsksToRunTheProjectSetupThenStarts() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiResetHidden", "-PiDemoSetup", "approve"]
        app.launch()
        newSessionInLastFolder(app)
        XCTAssertTrue(app.buttons["setup-allow"].waitForExistence(timeout: 6), "asks before running the script")
        XCTAssertTrue(app.staticTexts["setup-command"].label.contains("pnpm install"), "shows what it will run")
        XCTAssertTrue(app.buttons["setup-skip"].exists)
        app.buttons["setup-allow"].tap()
        let output = app.staticTexts["setup-output"]
        XCTAssertTrue(output.waitForExistence(timeout: 6), "shows the setup's output while it runs")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Setting up'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Ready for your first task"].waitForExistence(timeout: 20),
                      "the session starts by itself after the setup")
    }

    /// A setup that fails says why and still lets you start the session.
    func testFailedProjectSetupShowsWhyAndCanStartAnyway() {
        let app = XCUIApplication()
        app.launchArguments = ["-PiDemo", "-PiResetHidden", "-PiDemoSetup", "fail"]
        app.launch()
        newSessionInLastFolder(app)
        XCTAssertTrue(app.staticTexts["Project setup failed"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["setup-output"].label.contains("commander.version"), "shows the error output")
        XCTAssertTrue(app.buttons["Try setup again"].exists)
        app.buttons["setup-start-anyway"].tap()
        XCTAssertTrue(app.staticTexts["Ready for your first task"].waitForExistence(timeout: 15))
    }

}

private extension XCUIElement {
    var hasKeyboardFocusValue: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
}
