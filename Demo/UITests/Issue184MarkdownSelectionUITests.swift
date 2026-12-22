import XCTest

@MainActor
final class Issue184MarkdownSelectionUITests: FixtureUITestCase {
    func testIssue184MarkdownSelectionDragsAcrossWrappedRows() throws {
        launch("markdown-selection")
        let words = "Prefix Bravo charlie delta echo foxtrot golf hotel india juliet kilo omega"
        let paragraph = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR value == %@", words, words)
        ).firstMatch
        XCTAssertTrue(paragraph.waitForExistence(timeout: 5))

        let font = UIFont.monospacedSystemFont(ofSize: 20, weight: .regular)
        XCTAssertGreaterThan(paragraph.frame.height, font.lineHeight * 2, "The paragraph spans several visual rows")
        let wordEnd = ("Prefix Bravo" as NSString).size(withAttributes: [.font: font]).width
        let origin = paragraph.coordinate(withNormalizedOffset: .zero)
        // Start with a proper subset of row one, then move the native trailing handle to the last row.
        origin.withOffset(CGVector(dx: wordEnd - 15, dy: font.lineHeight / 2)).press(forDuration: 0.8)
        try keep("issue-184-markdown-before-drag")
        XCTAssertTrue(editMenuItem("Copy").waitForExistence(timeout: 5))
        let handle = origin.withOffset(CGVector(dx: wordEnd, dy: font.lineHeight + 5))
        let lastRow = origin.withOffset(CGVector(
            dx: paragraph.frame.width - 3, dy: paragraph.frame.height - font.lineHeight / 2
        ))
        handle.press(forDuration: 0.05, thenDragTo: lastRow, withVelocity: .slow, thenHoldForDuration: 0.2)
        try keep("issue-184-markdown-after-drag")
        let copy = editMenuItem("Copy")
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        copy.tap()

        let field = app.textFields["markdown-selection-paste"]
        field.tap()
        field.press(forDuration: 0.8)
        let paste = editMenuItem("Paste")
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        let selected = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(selected, "Bravo charlie delta echo foxtrot golf hotel india juliet kilo omega")
    }

    func testIssue184SelectableMarkdownLinkUsesTheHostsOpenURLAction() {
        launch("markdown-selection")
        let link = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Open the review' OR value == 'Open the review'")
        ).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.tap()
        wait(element("markdown-selection-link-result"), "label == 'https://example.test/review (1)'")
        link.press(forDuration: 0.8)
        let open = editMenuItem("Open Link")
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        wait(element("markdown-selection-link-result"), "label == 'https://example.test/review (2)'")
    }

    private func editMenuItem(_ title: String) -> XCUIElement {
        let item = app.menuItems[title].firstMatch
        if item.waitForExistence(timeout: 3) {
            return item
        }
        return app.menus.buttons[title].firstMatch
    }
}
