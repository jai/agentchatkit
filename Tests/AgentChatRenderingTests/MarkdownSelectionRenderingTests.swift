#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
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
        return try snapshot(host)
    }

    private func snapshot(_ host: NSView) throws -> NSBitmapImageRep {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    @Test func issue193HoverAndTheFirstClickKeepTheImageAndTextInPlace() throws {
        let image = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
        let fixture = sample + "\n\n![Picture](data:image/png;base64,\(image))"
        let blocks = MarkdownBlocks.parse(fixture)
        #expect(blocks.contains { block in
            if case .image = block.kind { return true }
            return false
        })
        let context = MarkdownBlockView.Context(
            headingFont: .headline, checkboxes: [:], onCheckbox: nil, folds: FoldSet(), isSelectable: true
        )
        let normal = MarkdownBody(blocks: blocks, context: context, firstBlockInset: 30)
        let hovered = MarkdownBody(blocks: blocks, context: context, firstBlockInset: 30, hasPointer: true)
        let before = try render(normal)
        let host = NSHostingView(rootView: hovered.font(.system(size: 14)).frame(width: 220, alignment: .leading))
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        let surface = try #require(selectionSurface(in: host))
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -3000, y: -3000), size: host.frame.size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let afterHover = try snapshot(host)
        let point = surface.convert(CGPoint(x: 12, y: 10), to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
        }
        window.postEvent(try event(.leftMouseUp), atStart: true)
        surface.mouseDown(with: try event(.leftMouseDown))
        #expect(surface.selectionView?.selectedRange().length == 0)
        let afterClick = try snapshot(host)
        let expected = before.representation(using: .png, properties: [:])
        #expect(expected == afterHover.representation(using: .png, properties: [:]))
        #expect(afterHover.representation(using: .png, properties: [:]) == afterClick.representation(using: .png, properties: [:]))
    }

    private func selectionSurface(in view: NSView) -> MarkdownSelectionSurface? {
        if let surface = view as? MarkdownSelectionSurface { return surface }
        return view.subviews.lazy.compactMap { self.selectionSurface(in: $0) }.first
    }

    /// The original block layout, including the single measurement of the list words and the quote's full-height bar.
    @Test func issue193MatchesTheOriginalHeadingListAndQuotePixels() throws {
        let blocks = MarkdownBlocks.parse(sample)
        let reference = VStack(alignment: .leading, spacing: ChatSpace.sm) {
            ForEach(blocks) { block in
                switch block.kind {
                case .heading:
                    Text(block.content)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.trailing, 30)
                case .listItem(let marker, let depth):
                    MarkdownListItemLayout(gap: MarkdownStyle.markerGap) {
                        Text(marker).monospacedDigit().foregroundStyle(.secondary)
                        Text(block.content)
                    }
                    .padding(.leading, CGFloat(depth - 1) * MarkdownStyle.indent)
                case .quote:
                    Text(block.content)
                        .foregroundStyle(.secondary)
                        .padding(.leading, MarkdownStyle.quoteInset)
                        .overlay(alignment: .leading) {
                            Capsule().fill(.tertiary).frame(width: MarkdownStyle.quoteBar)
                        }
                default:
                    Text(block.content)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        let main = try render(reference)
        let selected = try render(MarkdownText(sample, headingFont: .headline, firstBlockInset: 30))
        #expect(main.size == selected.size)
        #expect(main.representation(using: .png, properties: [:]) == selected.representation(using: .png, properties: [:]))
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

    @Test func issue193VoiceOverStillFindsTheHeadingAsItsOwnElement() throws {
        let host = NSHostingView(rootView: MarkdownText("## Heading\n\nBody text.").frame(width: 220))
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: 220, height: 180),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        // SwiftUI materializes its accessibility tree on demand. Ask the in-process test application
        // to expose it, and restore that runtime flag before this test exits.
        let request = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = NSApplication.shared.perform(request, with: true, with: "AXEnhancedUserInterface")
        defer { _ = NSApplication.shared.perform(request, with: false, with: "AXEnhancedUserInterface") }
        let until = Date(timeIntervalSinceNow: 2)
        var roles: [String] = []
        while !roles.contains("AXHeading"), Date.now < until {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            roles = accessibilityRoles(in: host)
        }
        #expect(roles.contains("AXHeading"), "Roles: \(roles)")
    }

    private func accessibilityRoles(in element: NSObject) -> [String] {
        // SwiftUI's accessibility elements answer the selectors without declaring NSAccessibility conformance.
        let children = NSSelectorFromString("accessibilityChildren")
        let role = NSSelectorFromString("accessibilityRole")
        guard element.responds(to: children),
              let items = element.perform(children)?.takeUnretainedValue() as? [NSObject] else { return [] }
        return items.flatMap { child -> [String] in
            let name = child.responds(to: role) ? child.perform(role)?.takeUnretainedValue() as? String : nil
            return [name].compactMap { $0 } + accessibilityRoles(in: child)
        }
    }
}
#endif
