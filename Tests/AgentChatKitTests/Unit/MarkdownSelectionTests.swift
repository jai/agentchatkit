#if os(macOS)
@testable import AgentChatKit
import AppKit
import Testing

@MainActor
struct MarkdownSelectionTests {
    private func layout(_ source: String) throws -> NSAttributedString {
        let blocks = MarkdownBlocks.parse(source)
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        return MarkdownSelectionSource(passage: passage).text()
    }

    @Test func issue193MissingLayoutsResetTheTypesetterBeforeChangingText() throws {
        let blocks = MarkdownBlocks.parse("One.\n\nTwo.")
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let surface = MarkdownSelectionSurface(frame: NSRect(x: 0, y: 0, width: 180, height: 100))
        surface.update(MarkdownSelectionSource(passage: passage))
        let view = surface.makeSelectionView()
        let manager = try #require(view.layoutManager)
        // The old layout is longer than the replacement and must not see its new storage.
        manager.typesetter = MarkdownTypesetter(lines: [
            MarkdownLine(rect: .zero, range: NSRange(location: 0, length: 80), glyphs: []),
        ])
        view.selectAll(nil)
        #expect(!(manager.typesetter is MarkdownTypesetter))
        let storage = try #require(view.textStorage)
        #expect(storage.attribute(.font, at: 0, effectiveRange: nil) is NSFont)
        #expect(view.string == "One.\nTwo.")
        #expect(view.selectedRange().length == storage.length)
    }

    @Test func issue193ParagraphsAndListItemsCopyInReadingOrder() throws {
        let text = try layout("First.\n\nSecond.\n\n- One\n- Two")
        #expect(MarkdownSelectionView.plainText(text) == "First.\n\nSecond.\n\n• One\n• Two")
        let fragment = text.attributedSubstring(from: NSRange(location: 3, length: 9))
        #expect(MarkdownSelectionView.plainText(fragment) == "st.\n\nSecon")
    }

    @Test func issue193DirectionAndAlignmentIncludeTheParagraphSeparator() throws {
        let blocks = MarkdownBlocks.parse("שלום.\n\nבוקר טוב.")
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let text = MarkdownSelectionSource(passage: passage, direction: .rightToLeft).text()
        let separator = (text.string as NSString).range(of: "\n")
        let style = try #require(text.attribute(.paragraphStyle, at: separator.location, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.baseWritingDirection == .rightToLeft)
        #expect(style.alignment == .right)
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

    @Test func issue193EveryStreamingPrefixMatchesAFullParse() {
        let replies = [
            "**Steps:**  \n1. Do this first.\n2. Now check the output.",
            "Read [the guide][manual].\n\n[manual]:\n  https://example.com/read\n  \"More details\"",
            "Here’s a reply, with **bold** words, `code`, emoji 🧭 and café.\n\n- First\n- Second",
            "A patch follows:\n\n```swift\nlet answer = 42\n```\n\n> A note.",
            "A table\n\n| Name | Count |\n| --- | ---: |\n| α | 3 |\n\nNext steps.",
            "שלום, world!\n\nA sentence with a [link](https://example.com) and a final word.",
        ]
        for reply in replies {
            let stream = MarkdownStream()
            for length in 0 ... reply.count {
                let prefix = String(reply.prefix(length))
                #expect(stream.parse(prefix) == MarkdownBlocks.parse(prefix), "Prefix: \(prefix)")
            }
        }
        let stream = MarkdownStream()
        for prefix in ["**Steps:**  \n1.", "**Steps:**  \n1. Do"] {
            #expect(stream.parse(prefix) == MarkdownBlocks.parse(prefix))
        }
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
            "end.\n\n[a]:\n  https://example.com/end.", "end.\n\n[a]:\n  https://example.com/end. next",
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
