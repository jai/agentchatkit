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

    private func render(_ source: String) -> AnyView {
        AnyView(MarkdownText(source, isSelectable: true).font(.system(size: 14)).frame(width: 380))
    }

    private func measure(_ source: String, streaming: Bool) throws -> Double {
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: 380, height: 500),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let start = Date.now
        let host = NSHostingView(rootView: render(source))
        window.contentView = host
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let height = host.fittingSize.height
        #expect(height > 500)
        guard streaming else { return Date.now.timeIntervalSince(start) * 1000 }
        let stream = Date.now
        for count in 1...20 {
            host.rootView = render(source + String(repeating: " word", count: count))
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

    @Test func issue193SelectAllIncludesTheFirstBlockWithAReservedCorner() throws {
        let blocks = MarkdownBlocks.parse("A first paragraph.\n\nA second paragraph.")
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let font = NSFont.systemFont(ofSize: 14)
        let view = MarkdownSelectionView(frame: NSRect(x: 0, y: 0, width: 240, height: 100))
        view.source = { MarkdownSelectionSource(passage: passage, inset: 40, spacing: 0, body: font, title: font, subtitle: font) }
        view.selectAll(nil)
        let selection = view.selectedRange()
        let selected = try #require(view.textStorage?.attributedSubstring(from: selection))
        #expect(MarkdownSelectionView.plainText(selected) == "A first paragraph.\n\nA second paragraph.")
    }

    @Test func issue193StreamingDoesNotReplaceTheReadersSelection() throws {
        let font = NSFont.systemFont(ofSize: 14)
        let view = MarkdownSelectionView(frame: NSRect(x: 0, y: 0, width: 240, height: 100))
        func update(_ text: String) throws {
            let blocks = MarkdownBlocks.parse(text)
            let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
            view.source = { MarkdownSelectionSource(passage: passage, inset: 0, spacing: 0, body: font, title: font, subtitle: font) }
        }
        try update("First paragraph.\n\nA second")
        view.selectAll(nil)
        let selection = view.selectedRange()
        try update("First paragraph.\n\nA second paragraph.")
        #expect(view.selectedRange() == selection)
        view.selectAll(nil)
        #expect(view.selectedRange().length > selection.length)
    }

    @Test func issue193StreamingDefersTextKitLayoutUntilSelectionStarts() throws {
        let blocks = MarkdownBlocks.parse(description)
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        let font = NSFont.systemFont(ofSize: 14)
        let surface = MarkdownSelectionSurface(frame: NSRect(x: 0, y: 0, width: 380, height: 500))
        var layouts = 0
        surface.source = {
            layouts += 1
            return MarkdownSelectionSource(passage: passage, inset: 0, spacing: 0, body: font, title: font, subtitle: font)
        }
        #expect(layouts == 0)
        #expect(surface.selectionView == nil)
        let view = surface.makeSelectionView()
        #expect(view.textStorage?.length == 0)
        view.selectAll(nil)
        #expect(layouts == 1)
        #expect(view.string.contains("Paragraph 300"))
        #expect(view.selectedRange().length == view.textStorage?.length)
    }
}
#endif
