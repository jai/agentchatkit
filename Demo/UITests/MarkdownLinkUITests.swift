import XCTest

/// A tap on a link in selectable Markdown opens it, once; the words around it still select (jai/prhub#218).
@MainActor
final class MarkdownLinkUITests: FixtureUITestCase {
    /// Each starts its text, so the top of its frame at the reading start is always the link, even when it wraps.
    private let links = [("The guide", "guide"), ("A heading link", "heading"), ("An item link", "item"),
                         ("A quote link that runs on long enough to wrap", "quote")]

    private var opened: XCUIElement { element("markdown-links-opened") }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func open(appearance: String = "light", arguments: [String] = []) {
        launch("markdown-links", appearance: appearance, arguments: arguments)
        XCTAssertTrue(opened.waitForExistence(timeout: 10))
    }

    private func link(_ label: String) -> XCUIElement {
        let link = app.links[label].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "the link \(label)")
        return link
    }

    private func expectOpened(_ count: Int, _ url: String) {
        wait(opened, "label == 'Opened \(count): \(url)'")
        // A second opening of the same tap would come within a moment.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(opened.label, "Opened \(count): \(url)", "one tap opens the link once")
    }

    /// Taps each link on its first glyphs: a wrapped link's frame is both its lines, whose middle can be the words
    /// beside it. Right to left, the text starts at the right.
    private func tapEachLink(from start: Int = 0, rightToLeft: Bool = false) {
        let offset = CGVector(dx: rightToLeft ? 0.9 : 0.1, dy: 0.25)
        for (index, (label, path)) in links.enumerated() {
            link(label).coordinate(withNormalizedOffset: offset).tap()
            expectOpened(start + index + 1, "https://example.com/\(path)")
        }
    }

    func testIssue218ATapOnALinkInSelectableTextOpensItOnce() {
        open()
        tapEachLink()
    }

    func testIssue218ALinkInSelectableTextKeepsVoiceOversLinks() {
        open()
        for (label, _) in links {
            XCTAssertTrue(link(label).exists)
        }
    }

    func testIssue218ALongPressBesideOrOnALinkSelectsAndOpensNothing() {
        open()
        let words = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'plain words'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5))
        words.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2)).press(forDuration: 1)
        XCTAssertTrue(app.menuItems["Copy"].waitForExistence(timeout: 5), "a long press on the words selects them")
        app.tap()
        link("The guide").press(forDuration: 1)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(opened.label, "Opened 0: none", "a long press on a link doesn't open it")
    }

    /// The largest text sizes wrap links onto two lines.
    func testIssue218AWrappedLinksAtALargeTextSizeOpen() {
        open(appearance: "large")
        let heights = links.map { link($0.0).frame.height }
        XCTAssertGreaterThan(heights.max() ?? 0, 1.6 * (heights.min() ?? 0), "a link wraps onto a second line")
        tapEachLink()
    }

    func testIssue218ALinksInRightToLeftTextOpen() {
        open(arguments: ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
        tapEachLink(rightToLeft: true)
    }

    /// The layer over the links moves with the words.
    func testIssue218ALinksOpenAfterThePageScrollsAndTurns() {
        open()
        let window = app.windows.firstMatch
        let before = link("The guide").frame.minY
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            .press(
                forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)),
                withVelocity: .slow, thenHoldForDuration: 0.5
            )
        // A tap while the page still moves only stops it, for any tap: hold still before letting go, then let it settle.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertLessThan(link("The guide").frame.minY, before - 20, "the page scrolled")
        tapEachLink()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(opened.waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        tapEachLink(from: links.count)
    }
}
