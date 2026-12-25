#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

@MainActor
struct MarkdownSelectionRenderingTests {
    private let sample = """
    ## A heading

    A first paragraph with **bold** and `code`.

    1. A very long item which must wrap underneath the words of the list and retain its hanging indent
       - A nested item with enough words to wrap around the right side of the column

    > A quote long enough to wrap to several lines, with a [link](https://example.com) inside it.
    """

    private func render(_ view: some View) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.font(.system(size: 14)).frame(width: 220, alignment: .leading))
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    @Test func issue193EnablingSelectionDoesNotMoveOrRedrawTheWords() throws {
        let before = try render(MarkdownText(sample, firstBlockInset: 30, isSelectable: false))
        let after = try render(MarkdownText(sample, firstBlockInset: 30, isSelectable: true))
        #expect(before.size == after.size)
        #expect(before.representation(using: .png, properties: [:]) == after.representation(using: .png, properties: [:]))
    }

    @Test func issue193ParagraphsKeepTheirOriginalSpacingAndHeadingFont() throws {
        let source = "## Heading\n\nBody text."
        let reference = VStack(alignment: .leading, spacing: ChatSpace.sm) {
            Text("Heading").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Body text.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        let main = try render(reference)
        let selected = try render(MarkdownText(source, headingFont: .headline))
        #expect(main.size == selected.size)
        #expect(main.representation(using: .png, properties: [:]) == selected.representation(using: .png, properties: [:]))
    }
}
#endif
