import XCTest

/// Both iPhone and Mac: harness-driven model and reasoning picker in `SessionComposer`, including clamping on model
/// switch, hiding Reasoning for <=1 level, locked read-only chip, omitted state, and light/dark/large screenshots.
@MainActor
final class ModelPickerUITests: FixtureUITestCase {
    private var chip: XCUIElement {
        #if os(macOS)
        app.menuButtons["modelReasoningChip"].firstMatch
        #else
        app.buttons["modelReasoningChip"].firstMatch
        #endif
    }

    private func menuOption(_ title: String) -> XCUIElement {
        #if os(macOS)
        app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@ OR label BEGINSWITH %@", title, title)).firstMatch
        #else
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        #endif
    }

    func testSelectingModelAndReasoningLevelClampsAndHidesUnsupportedReasoning() {
        launch("model-picker")
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        wait(chip, "label == 'Model and reasoning: Sonnet 5.5 · medium'")

        // Switch reasoning level on the same model.
        activate(chip)
        activate(menuOption("Low"))
        wait(chip, "label == 'Model and reasoning: Sonnet 5.5 · low'")

        // Switch to Opus: shared "low" level stays selected.
        activate(chip)
        activate(menuOption("Claude Opus 5.5"))
        wait(chip, "label == 'Model and reasoning: Opus 5.5 · low'")

        // Pick an Opus-only level ("Max"), then switch back to Sonnet -> clamps to Sonnet's valid level ("medium").
        activate(chip)
        activate(menuOption("Max"))
        wait(chip, "label == 'Model and reasoning: Opus 5.5 · max'")

        activate(chip)
        activate(menuOption("Claude Sonnet 5.5"))
        wait(chip, "label == 'Model and reasoning: Sonnet 5.5 · medium'")

        // Switch to Haiku (no reasoning levels): chip drops effort, and menu hides Reasoning.
        activate(chip)
        activate(menuOption("Claude Haiku 5.5"))
        wait(chip, "label == 'Model and reasoning: Haiku 5.5'")

        activate(chip)
        XCTAssertTrue(menuOption("Claude Sonnet 5.5").waitForExistence(timeout: 5))
        XCTAssertFalse(menuOption("Low").exists, "Reasoning section must be hidden for a model with no levels")
        activate(menuOption("Claude Sonnet 5.5"))
        wait(chip, "label == 'Model and reasoning: Sonnet 5.5 · medium'")
    }

    func testSingleEffortHidesReasoningSectionWhileKeepingModelSwitching() {
        launch("model-picker-single-effort")
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        wait(chip, "label == 'Model and reasoning: Sonnet 5.5 · low'")

        activate(chip)
        XCTAssertTrue(menuOption("Claude Haiku 5.5").waitForExistence(timeout: 5))
        XCTAssertFalse(menuOption("Low").exists, "Reasoning section must be hidden when <=1 level is offered")
        activate(menuOption("Claude Haiku 5.5"))
        wait(chip, "label == 'Model and reasoning: Haiku 5.5 · low'")
    }

    func testLockedAndOmittedHarnessStates() {
        launch("model-picker-locked")
        let lockedChip = element("modelReasoningChip")
        XCTAssertTrue(lockedChip.waitForExistence(timeout: 10))
        wait(lockedChip, "label == 'Model and reasoning: Sonnet 5.5 · low'")
        XCTAssertFalse(chip.exists, "Single locked model+effort must not render a menu button")

        launch("model-picker-omitted")
        XCTAssertTrue(element("sessionReplyField").waitForExistence(timeout: 10))
        XCTAssertFalse(element("modelReasoningChip").exists, "Omitted modelPicker must hide the chip completely")
    }

    func testModelPickerLightDarkAndLargeScreenshots() throws {
        for appearance in ["light", "dark", "large"] {
            launch("model-picker", appearance: appearance)
            XCTAssertTrue(chip.waitForExistence(timeout: 10))
            try keep("model-picker-\(appearance)")
            if appearance != "large" {
                activate(chip)
                XCTAssertTrue(menuOption("Claude Opus 5.5").waitForExistence(timeout: 5))
                try keep("model-picker-menu-\(appearance)")
                activate(menuOption("Claude Sonnet 5.5"))
            }
        }
    }
}
