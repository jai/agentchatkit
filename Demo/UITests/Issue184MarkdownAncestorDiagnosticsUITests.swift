import XCTest

@MainActor
final class Issue184MarkdownAncestorDiagnosticsUITests: FixtureUITestCase {
    private let words = "When a payment fails, checkout now shows Try again instead of a dead end. "
        + "The retry calls retryPayment, which the server treats as the same payment."

    func testIssue184BareMarkdownAtLeadingOrigin() throws {
        try checkSelection("markdown-diagnostic-bare-leading", left: 24)
    }

    func testIssue184BareMarkdownAtPRHubOffset() throws {
        try checkSelection("markdown-diagnostic-bare-offset", left: 466)
    }

    func testIssue184MarkdownWithPaddingOnly() throws {
        try checkSelection("markdown-diagnostic-padding", left: 466)
    }

    func testIssue184MarkdownWithPaddingAndBackground() throws {
        try checkSelection("markdown-diagnostic-background", left: 466)
    }

    func testIssue184MarkdownWithPaddingBackgroundAndClip() throws {
        try checkSelection("markdown-diagnostic-clip", left: 466)
    }

    func testIssue184MarkdownWithPaddingBackgroundAndStroke() throws {
        try checkSelection("markdown-diagnostic-stroke", left: 466)
    }

    func testIssue184MarkdownWithPaddingAndClipWithoutBackground() throws {
        try checkSelection("markdown-diagnostic-clip-only", left: 466)
    }

    func testIssue184MarkdownInsideClippedPaddedCard() throws {
        try checkSelection("markdown-diagnostic-card", left: 466)
    }

    func testIssue184MarkdownCardInsideScrollView() throws {
        try checkSelection("markdown-diagnostic-scroll", left: 466)
    }

    func testIssue184MarkdownCardInsideOffsetScrollView() throws {
        try checkSelection("markdown-diagnostic-scroll-offset", left: 466)
    }

    func testIssue184MarkdownCardInsideLazyScrollView() throws {
        try checkSelection("markdown-diagnostic-lazy", left: 466)
    }

    func testIssue184MarkdownCardInsideOffsetLazyScrollView() throws {
        try checkSelection("markdown-diagnostic-lazy-offset", left: 466)
    }

    private func checkSelection(_ fixture: String, left: CGFloat) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Matches the reported landscape iPad")
        let previousOrientation = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = previousOrientation }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(fixture)

        let paragraph = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR value == %@", words, words)
        ).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 5))
        // The offset variants restore a scroll position; wait for the same visible origin before dragging.
        let positioned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(paragraph.frame.minY - 620) <= 12
        }, object: nil)
        _ = XCTWaiter.wait(for: [positioned], timeout: 5)
        let bounds = paragraph.frame
        let geometry = XCTAttachment(string: "Paragraph bounds: \(bounds)")
        geometry.name = "\(fixture)-geometry"
        geometry.lifetime = .keepAlways
        add(geometry)
        try keep("\(fixture)-layout")
        XCTAssertEqual(bounds.minX, left, accuracy: 12, "Keep the tested screen origin comparable")
        XCTAssertEqual(bounds.minY, 620, accuracy: 12, "Keep the tested screen origin comparable")
        XCTAssertEqual(bounds.width, 754, accuracy: 35, "Match the PR description's wrapped width")

        let font = UIFont.preferredFont(
            forTextStyle: .footnote, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityMedium)
        )
        XCTAssertGreaterThan(bounds.height, font.lineHeight * 1.5, "The description must wrap")
        let firstWordEnd = ("When a payment" as NSString).size(withAttributes: [.font: font]).width
        let origin = paragraph.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: firstWordEnd - 24, dy: font.lineHeight / 2)).press(forDuration: 0.8)
        try keep("\(fixture)-before-drag")
        XCTAssertTrue(editMenuItem("Copy").waitForExistence(timeout: 5), "The native selection menu")

        let handle = origin.withOffset(CGVector(dx: firstWordEnd, dy: font.lineHeight + 5))
        // The stock UITextView experiment established a touch-to-caret offset at the trailing handle.
        let end = origin.withOffset(CGVector(dx: firstWordEnd + 15, dy: bounds.height + 55))
        handle.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        try keep("\(fixture)-after-drag")
        let copy = editMenuItem("Copy")
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "The selection menu returns after moving the handle")
        copy.tap()

        let field = app.textFields["markdown-selection-paste"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.press(forDuration: 0.8)
        let paste = editMenuItem("Paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        let selected = try XCTUnwrap(field.value as? String)
        XCTAssertTrue(selected.hasPrefix("payment"), "The selection starts at the chosen word: \(selected)")
        XCTAssertTrue(selected.contains("Try again") && selected.contains("retryPayment"), "Copy spans the Markdown runs")
        XCTAssertLessThan(selected.count, words.count, "Copy selects a range")
    }

    private func editMenuItem(_ title: String) -> XCUIElement {
        let item = app.menuItems[title].firstMatch
        if item.waitForExistence(timeout: 3) { return item }
        let menuButton = app.menus.buttons[title].firstMatch
        if menuButton.exists { return menuButton }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
