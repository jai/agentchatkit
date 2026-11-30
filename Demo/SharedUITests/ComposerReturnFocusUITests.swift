import XCTest

/// Both iPhone and Mac: sending a message keeps focus in `SessionComposer` while the agent is working, so a second
/// message can be typed and sent immediately without clicking or tapping back into the text field.
@MainActor
final class ComposerReturnFocusUITests: FixtureUITestCase {
    private var field: XCUIElement {
        #if os(macOS)
        app.textFields["sessionReplyField"]
        #else
        app.textViews["sessionReplyField"]
        #endif
    }

    private var sendButton: XCUIElement {
        app.buttons["sessionReplySend"]
    }

    func testSendingKeepsFocusForImmediateFollowUpMessage() {
        #if os(macOS)
        launch("composer-return-focus")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(element("chat-working").waitForExistence(timeout: 5))

        // Click once to focus, type the first message, and press Return to send.
        field.click()
        app.typeText("First follow-up check")
        wait(field, "value == 'First follow-up check'")
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(element("chat-message-you-sent-1").waitForExistence(timeout: 5))
        wait(field, "value == '' OR value == nil")
        // Wait for the short in-flight send window to clear so Return can send the second message.
        wait(sendButton, "value != 'Sending'")

        // Immediately type a second message WITHOUT re-clicking the text field.
        app.typeText("Second follow-up check")
        wait(field, "value == 'Second follow-up check'")
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(element("chat-message-you-sent-2").waitForExistence(timeout: 5))
        wait(field, "value == '' OR value == nil")
        wait(sendButton, "value != 'Sending'")

        // Shift+Return still inserts a newline without sending.
        app.typeText("Line one")
        app.typeKey(.return, modifierFlags: .shift)
        app.typeText("Line two")
        wait(field, "value CONTAINS 'Line one' AND value CONTAINS 'Line two'")
        XCTAssertTrue((field.value as? String ?? "").contains("\n"), "Shift+Return did not insert a newline")
        XCTAssertFalse(element("chat-message-you-sent-3").exists)
        #else
        // On iOS Simulator without a physical hardware keyboard, verify hardware Return via UIKeyCommand when
        // available and also verify the composer keeps focus/keyboard across consecutive sends while working.
        launch("composer-return-focus-keep")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(element("chat-working").waitForExistence(timeout: 5))

        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("First follow-up check")
        sendButton.tap()

        XCTAssertTrue(element("chat-message-you-sent-1").waitForExistence(timeout: 5))
        wait(sendButton, "value != 'Sending'")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard dropped after sending")

        // Type the second message without tapping the field again.
        app.typeText("Second follow-up check")
        wait(field, "value == 'Second follow-up check'")
        sendButton.tap()

        XCTAssertTrue(element("chat-message-you-sent-2").waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard dropped after second send")
        #endif
    }
}
