import XCTest

/// Both iPhone and Mac: unified trailing Liquid Glass Stop / Send action slot in `SessionComposer`.
/// Verifies Stop replaces disabled Send while working with an empty draft, swaps cleanly in place to Send when typing
/// with zero frame jump, invokes the stop action and hides when idle, debounces taps while stopping, and stays hidden
/// when `stop` is `nil`.
@MainActor
final class ComposerStopUITests: FixtureUITestCase {
    private var field: XCUIElement {
        #if os(macOS)
        app.textFields["sessionReplyField"]
        #else
        app.textViews["sessionReplyField"]
        #endif
    }

    private var stopButton: XCUIElement { app.buttons["sessionReplyStop"] }
    private var sendButton: XCUIElement { app.buttons["sessionReplySend"] }

    func testStopReplacesSendWhenWorkingSwapsWhenTypingAndHidesWhenIdle() {
        launch("composer-stop")
        XCTAssertTrue(stopButton.waitForExistence(timeout: 10))
        XCTAssertFalse(sendButton.exists, "Send must not sit beside Stop while working with an empty draft")
        wait(stopButton, "label == 'Stop'")
        // Focus the field first and wait for the keyboard on iOS so keyboard position is settled.
        activate(field)
        #if os(iOS)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        #endif
        XCTAssertTrue(stopButton.exists, "Focusing an empty field while working must keep Stop")

        // Typing a follow-up draft switches the exact same trailing slot to active Send.
        #if os(macOS)
        app.typeText("Follow-up check")
        #else
        field.typeText("Follow-up check")
        #endif
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
        XCTAssertFalse(stopButton.exists, "Stop must yield to Send while the user has draft text")
        XCTAssertTrue(sendButton.isEnabled)
        let sendFrame = sendButton.frame

        // Sending clears the draft while still working, returning the exact same slot cleanly to Stop with zero jump.
        activate(sendButton)
        XCTAssertTrue(stopButton.waitForExistence(timeout: 5))
        XCTAssertFalse(sendButton.exists)
        let stopFrame = stopButton.frame
        XCTAssertEqual(stopFrame.minX, sendFrame.minX, accuracy: 2, "Trailing slot shifted horizontally: \(sendFrame) vs \(stopFrame)")
        XCTAssertEqual(stopFrame.minY, sendFrame.minY, accuracy: 2, "Trailing slot shifted vertically: \(sendFrame) vs \(stopFrame)")
        XCTAssertEqual(stopFrame.width, sendFrame.width, accuracy: 2, "Trailing slot changed width: \(sendFrame) vs \(stopFrame)")
        XCTAssertEqual(stopFrame.height, sendFrame.height, accuracy: 2, "Trailing slot changed height: \(sendFrame) vs \(stopFrame)")

        // Tapping Stop invokes the host action, transitions to idle, and returns the slot to disabled Send.
        activate(stopButton)
        notice("Stop calls: 1")
        wait(stopButton, "exists == false")
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
        XCTAssertFalse(sendButton.isEnabled)

        // Turning working back on restores Stop.
        toggle("Working")
        XCTAssertTrue(stopButton.waitForExistence(timeout: 5))
        XCTAssertFalse(sendButton.exists)
    }

    func testStopPendingStateShowsStoppingAndDebouncesTaps() {
        launch("composer-stop-pending")
        #if os(macOS)
        // On macOS, a pending button displaying an active ProgressView exposes its NSProgressIndicator role.
        let pendingStop = app.activityIndicators["sessionReplyStop"]
        XCTAssertTrue(pendingStop.waitForExistence(timeout: 10))
        wait(pendingStop, "label == 'Stop'")
        #else
        let pendingStop = stopButton
        XCTAssertTrue(pendingStop.waitForExistence(timeout: 10))
        wait(pendingStop, "value == 'Stopping'")
        #endif
        // Direct coordinate tap/click must be ignored while stopping.
        let center = pendingStop.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        #if os(macOS)
        center.click()
        #else
        center.tap()
        #endif
        notice("Stop calls: 0")
    }

    func testStopIsHiddenWhenOmitted() {
        launch("composer-stop-omitted")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
        XCTAssertFalse(stopButton.exists, "Omitted stop control must never show a Stop button")
    }

    func testStopAndTypingSendScreenshots() throws {
        for appearance in ["light", "dark"] {
            launch("composer-stop", appearance: appearance)
            XCTAssertTrue(stopButton.waitForExistence(timeout: 10))
            try keep("composer-stop-working-\(appearance)")

            activate(field)
            #if os(macOS)
            app.typeText("Checking follow-up send")
            #else
            field.typeText("Checking follow-up send")
            #endif
            XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
            try keep("composer-stop-typing-\(appearance)")
        }
    }
}
