#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

/// Same description, list and stream on the main-code and candidate runners. Measure the host's layout,
/// without XCTest launch time, after one warm-up. Report the median of five independent opens.
@MainActor
@Suite(.serialized)
struct MarkdownSelectionIntegrationTests {
    private let description = (1...300).map { "Paragraph \($0) has **bold** words." }.joined(separator: "\n\n")
    private let list = (1...300).map { "\($0). A long list item with **bold** words and enough text to wrap in the column." }
        .joined(separator: "\n")

    private let tokens = [
        " We", "’re", " almost", " done", ",", " but", " don", "'t", " skip", " the",
        " café", " 🧭", ".\n\n", "Check", " the", " results", ",", " then", " ship", ".",
    ]

    private func render(_ source: String, hovered: Bool = false) -> AnyView {
        if hovered {
            return AnyView(HoveredReply(source: source).font(.system(size: 14)).frame(width: 380))
        }
        return AnyView(MarkdownText(source, isSelectable: true).font(.system(size: 14)).frame(width: 380))
    }

    private struct HoveredReply: View {
        let source: String
        @State private var stream = MarkdownStream()
        @State private var folds = FoldSet()

        var body: some View {
            let context = MarkdownBlockView.Context(
                headingFont: nil, checkboxes: [:], onCheckbox: nil, folds: folds, isSelectable: true
            )
            return MarkdownBody(blocks: stream.parse(source), context: context, firstBlockInset: 0, hasPointer: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    private func measure(_ source: String, streaming: Bool, realistic: Bool = false, hovered: Bool = false) throws -> Double {
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: 380, height: 500),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let start = Date.now
        let host = NSHostingView(rootView: render(source, hovered: hovered))
        window.contentView = host
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let height = host.fittingSize.height
        #expect(height > 500)
        guard streaming else { return Date.now.timeIntervalSince(start) * 1000 }
        let stream = Date.now
        var reply = source
        for token in realistic ? tokens : Array(repeating: " word", count: 20) {
            reply += token
            host.rootView = render(reply, hovered: hovered)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }
        #expect(host.fittingSize.height >= height)
        return Date.now.timeIntervalSince(stream) * 1000 / 20
    }

    private func median(_ source: String, streaming: Bool = false) throws -> Double {
        _ = try measure(source, streaming: streaming)
        let times = try (1...5).map { _ in try measure(source, streaming: streaming) }
        return times.sorted()[2]
    }

    @Test func issue193OpenThreeHundredParagraphsAndListItems() throws {
        let paragraphs = try median(description)
        let items = try median(list)
        print("Issue193 median ms to open 300 paragraphs=\(paragraphs) list=\(items)")
    }

    @Test func issue193StreamingWithSelectionEnabled() throws {
        let token = try median(description, streaming: true)
        print("Issue193 median ms per token with 300 paragraphs=\(token)")
    }

    @Test func issue193RealisticStreamingWithAndWithoutHover() throws {
        for hovered in [false, true] {
            _ = try measure(description, streaming: true, realistic: true, hovered: hovered)
            let times = try (1...5).map { _ in
                try measure(description, streaming: true, realistic: true, hovered: hovered)
            }
            print("Issue193 realistic hovered=\(hovered) samples=\(times) median=\(times.sorted()[2])")
        }
    }

    @Test func issue193SelectAllIncludesTheFirstBlockWithAReservedCorner() throws {
        let blocks = MarkdownBlocks.parse("A first paragraph.\n\nA second paragraph.")
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let view = MarkdownSelectionView(frame: NSRect(x: 0, y: 0, width: 240, height: 100))
        view.source = { MarkdownSelectionSource(passage: passage) }
        view.selectAll(nil)
        let selection = view.selectedRange()
        let selected = try #require(view.textStorage?.attributedSubstring(from: selection))
        #expect(MarkdownSelectionView.plainText(selected) == "A first paragraph.\n\nA second paragraph.")
    }

    @Test func issue193StreamingDoesNotReplaceTheReadersSelection() throws {
        let view = MarkdownSelectionView(frame: NSRect(x: 0, y: 0, width: 240, height: 100))
        func update(_ text: String) throws {
            let blocks = MarkdownBlocks.parse(text)
            let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
            let source = MarkdownSelectionSource(passage: passage)
            view.source = { source }
            view.refresh(source)
        }
        try update("First paragraph.\n\nA second")
        view.selectAll(nil)
        let selection = view.selectedRange()
        try update("First paragraph.\n\nA second paragraph.")
        #expect(view.selectedRange() == selection)
        view.selectAll(nil)
        #expect(view.selectedRange().length > selection.length)
        try update("Changed content.\n\nThe new ending.")
        #expect(view.selectedRange().length == 0)
        #expect(view.string == "Changed content.\nThe new ending.")
    }

    @Test func issue193WriteSelectionUsesCleanTextForServicesAndDragOut() throws {
        let blocks = MarkdownBlocks.parse("First.\n\nSecond.\n\n- One\n- Two")
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let view = MarkdownSelectionView(usingTextLayoutManager: false)
        view.source = { MarkdownSelectionSource(passage: passage) }
        view.selectAll(nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(view.writeSelection(to: board, types: [.string]))
        #expect(board.string(forType: .string) == "First.\n\nSecond.\n\n• One\n• Two")
    }

    @Test func issue193StreamingDefersTextKitLayoutUntilSelectionStarts() throws {
        let blocks = MarkdownBlocks.parse(description)
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let surface = MarkdownSelectionSurface(frame: NSRect(x: 0, y: 0, width: 380, height: 500))
        surface.update(MarkdownSelectionSource(passage: passage))
        #expect(surface.selectionView == nil)
        let view = surface.makeSelectionView()
        #expect(view.textStorage?.length == 0)
        view.selectAll(nil)
        #expect(view.string.contains("Paragraph 300"))
        #expect(view.selectedRange().length == view.textStorage?.length)
    }
}
#endif
