#if os(macOS)
@testable import AgentChatKit
import AppKit
import Testing

@MainActor
struct MarkdownSelectionTests {
    private func layout(_ source: String, inset: CGFloat = 0) throws -> NSAttributedString {
        let blocks = MarkdownBlocks.parse(source)
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let body = NSFont.systemFont(ofSize: 14)
        return MarkdownSelectionSource(
            passage: passage, inset: inset, spacing: 2, body: body,
            title: .boldSystemFont(ofSize: 18), subtitle: .boldSystemFont(ofSize: 16)
        ).layout()
    }

    @Test func issue193ParagraphsAndListItemsCopyInReadingOrder() throws {
        let text = try layout("First.\n\nSecond.\n\n- One\n- Two")
        #expect(MarkdownSelectionView.plainText(text) == "First.\n\nSecond.\n\n• One\n• Two")
        let fragment = text.attributedSubstring(from: NSRange(location: 3, length: 9))
        #expect(MarkdownSelectionView.plainText(fragment) == "st.\n\nSecon")
    }

    @Test func issue193ParagraphSpacingAndTheFirstCornerAreIndependent() throws {
        let text = try layout("First.\n\nSecond.", inset: 24)
        let first = try #require(text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        let second = try #require(text.attribute(.paragraphStyle, at: 7, effectiveRange: nil) as? NSParagraphStyle)
        #expect(first.tailIndent == -24)
        #expect(second.tailIndent == 0)
        #expect(first.paragraphSpacing == ChatSpace.sm)
        #expect(first.lineSpacing == 2)
    }

    @Test func issue193TheNestedMarkerAndWrappedWordsUseTheirOwnIndents() throws {
        let text = try layout("1. First\n   - A nested item\n2. Last")
        let marker = (text.string as NSString).range(of: "•")
        let style = try #require(text.attribute(.paragraphStyle, at: marker.location, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.firstLineHeadIndent == MarkdownStyle.indent)
        #expect(style.headIndent > style.firstLineHeadIndent + MarkdownStyle.markerGap)
        #expect(style.tabStops.first?.location == style.headIndent)
    }

    @Test func issue193QuoteDecorationStaysOutOfTheClipboardAndLinksSurvive() throws {
        let text = try layout("> Read the [guide](https://example.com).\n\nNext paragraph.")
        let link = (text.string as NSString).range(of: "guide")
        #expect(text.attribute(.link, at: link.location, effectiveRange: nil) as? URL == URL(string: "https://example.com"))
        #expect(MarkdownSelectionView.plainText(text) == "Read the guide.\n\nNext paragraph.")
    }

    @Test func issue193OnlyInteractiveCheckboxesEndASelection() {
        let blocks = MarkdownBlocks.parse("Opening\n\nAnother\n\n- ☐ Check this\n\nClosing\n\nLast")
        let runs = MarkdownPassage.group(blocks, hasActions: true)
        #expect(runs.map { $0.blocks.count } == [2, 1, 2])
        #expect(MarkdownPassage.group(blocks, hasActions: false).count == 1)
    }

    @Test func issue193AStreamKeepsTheSamePassageIdentity() throws {
        let body = (1...100).map { "Paragraph \($0)" }.joined(separator: "\n\n")
        let original = try #require(MarkdownPassage.group(MarkdownBlocks.parse(body), hasActions: false).first)
        let streaming = try #require(MarkdownPassage.group(MarkdownBlocks.parse(body + " more"), hasActions: false).first)
        #expect(original.id == streaming.id)
        #expect(original.blocks.dropLast() == streaming.blocks.dropLast())
        #expect(original.blocks.last != streaming.blocks.last)
    }

    @Test func issue193StreamingPreservesTheFullParserOutput() {
        let stream = MarkdownStream()
        let start = "First paragraph.\n\nA paragraph with **bold** words."
        let sources = [
            start, start + " more", start + " more words", start + " more words", start,
            start + " stre", start + " streaming", start + " streaming words",
            start + " **strong**", start + " **strong** after", start + "\n\nNext",
            "A [link](https://example.com)", "A [link](https://example.com) next",
            "A [reference][a]", "A [reference][a]\n\n[a]: https://example.com",
            "The end.\n\n[a]: https://example.com/end.", "The end.\n\n[a]: https://example.com/end. next",
            "Line\n\n- One", "Line\n\n- One more", "A quote\n\n> Hello", "A quote\n\n> Hello again",
            "An unfinished *phrase", "An unfinished *phrase here", "An unfinished *phrase here*",
            "Trailing space ", "Trailing space more", "An emoji 👋", "An emoji 👋 hello", "",
        ]
        for source in sources {
            #expect(stream.parse(source) == MarkdownBlocks.parse(source))
        }
    }
}
#endif
