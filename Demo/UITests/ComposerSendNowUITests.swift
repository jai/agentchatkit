import XCTest

/// Press and hold the send button: "Send now" comes up with the keyboard still there, and it and the plain tap each
/// send (Agent Pager, Jai 2026-11-24: the keyboard went away as the menu came up).
final class ComposerSendNowUITests: FixtureUITestCase {
    // Well beyond UIKit's standard 500 ms long press, including on a busy simulator.
    private let holdDuration = 2.0
    private var field: XCUIElement { app.textViews["sessionReplyField"] }
    private var send: XCUIElement { app.buttons["sessionReplySend"] }

    private func type(_ words: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText(words)
    }

    func testHoldingSendKeepsTheKeyboardUpAndSendsNow() throws {
        launch("composer-send-now")
        type("Stop and look")
        let place = field.frame
        send.press(forDuration: holdDuration)
        let sendNow = app.buttons["Send now"]
        XCTAssertTrue(sendNow.waitForExistence(timeout: 5), "the menu")
        try keep("send-now-menu")
        // The system folds the keyboard's row of suggestions away while a menu is up, so the field settles that much
        // lower; with the keyboard gone it dropped 300 pt. The keyboard still "exists" as it goes, so its place says.
        XCTAssertEqual(field.frame.minY, place.minY, accuracy: 60, "the field stays over the keyboard")
        sendNow.tap()
        notice("Sent now: Stop and look")
        field.typeText("Next")
        send.tap()
        notice("Sent: Next")
    }

    func testClosingTheMenuKeepsTheKeyboardUpAndSendsNothing() throws {
        launch("composer-send-now")
        type("Stop and look")
        let place = field.frame
        send.press(forDuration: holdDuration)
        XCTAssertTrue(app.buttons["Send now"].waitForExistence(timeout: 5), "the menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25)).tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Send now"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
        notice("Nothing sent")
        // Just after the menu closes, one lookup can read a stale accessibility tree that lacks the keyboard while it
        // is on screen. Wait a bounded time for it: nothing here brings a dismissed keyboard back, so this still fails
        // if closing the menu takes the keyboard away.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard stays after the menu closes")
        XCTAssertEqual(field.frame.minY, place.minY, accuracy: 60, "the field stays over the keyboard")
        // Typing needs the original field to have kept its focus, and the draft is still there, unsent.
        field.typeText(" again")
        XCTAssertEqual(field.value as? String, "Stop and look again")
        try keep("send-now-menu-dismissed")
    }

    func testAnEmptyBoxSendsNothing() {
        launch("composer-send-now")
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertFalse(send.isEnabled)
    }

    /// Send keeps its colour while the last message goes (`isEnabled` draws it), but neither the tap nor the press and
    /// hold sends another (Agent Pager fb_0d3b7679635181ed).
    func testSendKeepsItsColourWhileSendingAndSendsNothing() throws {
        launch("composer-sending")
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isEnabled)
        XCTAssertEqual(send.value as? String, "Sending")
        try keep("send-sending")
        let middle = send.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.tap()
        middle.press(forDuration: holdDuration)
        XCTAssertFalse(app.buttons["Send now"].waitForExistence(timeout: 2), "no menu")
        notice("Nothing sent")
    }
}
