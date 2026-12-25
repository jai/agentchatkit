@testable import AgentChatKit
import Testing

struct MarkdownSelectionSourceTests {
    @Test func issue193ParagraphsKeepTheirInlineStyleAndOrder() throws {
        let blocks = MarkdownBlocks.parse("First **bold** paragraph.\n\nSecond paragraph has `code`.")
        #expect(blocks.count == 2)
        let first = try #require(blocks.first)
        #expect(String(first.content.characters) == "First bold paragraph.")
        #expect(first.content.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        #expect(blocks.last?.content.runs.contains { $0.inlinePresentationIntent?.contains(.code) == true } == true)
    }

    @Test func issue193ListMarkersFollowTheOriginalDepth() {
        let blocks = MarkdownBlocks.parse("1. A list item\n   - A nested item\n2. The last item")
        #expect(blocks.map(\.kind) == [
            .listItem(marker: "1.", depth: 1),
            .listItem(marker: "•", depth: 2),
            .listItem(marker: "2.", depth: 1),
        ])
    }
}
