@testable import AgentChatKit
import Foundation
import Testing

/// The sums behind a tap on a link in selectable text (jai/prhub#218).
struct MarkdownLinkBoxTests {
    private let guide = URL(string: "https://example.com/guide")!
    private let more = URL(string: "https://example.com/more")!

    @Test func issue218AEachLinkIsFoundByItsCharactersCountedAsTextLayoutCountsThem() throws {
        let block = try #require(MarkdownBlocks.parse(
            "🧭 Read [the guide](https://example.com/guide), then [more](https://example.com/more)."
        ).first)
        let links = MarkdownLinkBox.links(in: block.content)
        // The compass is two UTF-16 units: "🧭 Read " is 8.
        #expect(links.map(\.range) == [8 ..< 17, 24 ..< 28])
        #expect(links.map(\.url) == [guide, more])
        #expect(MarkdownLinkBox.links(in: AttributedString("No link here.")).isEmpty)
    }

    @MainActor @Test func issue218AASecondOpeningOfTheSameAddressWithinHalfASecondIsDropped() {
        let once = MarkdownLinkOnce()
        let start: TimeInterval = 1000
        #expect(once.shouldOpen(guide, at: start))
        #expect(!once.shouldOpen(guide, at: start + 0.3), "the same tap, opened twice")
        #expect(once.shouldOpen(more, at: start + 0.35), "another link")
        #expect(once.shouldOpen(guide, at: start + 0.4), "back to the first, after another")
        #expect(once.shouldOpen(guide, at: start + 1), "a second tap, later")
    }

    @Test func issue218AATapFindsTheLinkUnderItWithRoomForAFingerAndNothingBeside() {
        let boxes = [
            MarkdownLinkBox(rect: CGRect(x: 40, y: 0, width: 60, height: 16), url: guide),
            MarkdownLinkBox(rect: CGRect(x: 0, y: 20, width: 30, height: 16), url: more),
        ]
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 70, y: 8), in: boxes) == guide)
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 39, y: -3), in: boxes) == guide, "a finger's width outside")
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 10, y: 30), in: boxes) == more)
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 20, y: 8), in: boxes) == nil, "the plain words before the link")
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 110, y: 8), in: boxes) == nil, "the words after it")
    }

    @Test func issue218AATouchOnALinkPicksItOverTheMarginOfTheLinkAboveIt() {
        // Lines 2 pt apart: the top of the lower link is in the upper link's finger margin.
        let boxes = [
            MarkdownLinkBox(rect: CGRect(x: 0, y: 0, width: 80, height: 16), url: guide),
            MarkdownLinkBox(rect: CGRect(x: 0, y: 18, width: 80, height: 16), url: more),
        ]
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 40, y: 19), in: boxes) == more, "on the lower link's glyphs")
        #expect(MarkdownLinkBox.link(at: CGPoint(x: 40, y: 17), in: boxes) == guide, "between them, the first margin")
    }
}
