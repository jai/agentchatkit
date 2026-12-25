#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
struct MarkdownSelectionAlignmentTests {
    private let source = """
    ## Heading

    First paragraph with **bold** words, `code` and 🧭. A second line wraps when the column is narrow.

    A second paragraph with *italic* and a few words that wrap in the narrower column.

    1. A long list item that runs to the next line and hangs underneath its own words
       - A nested item with a **bold** word and some `code` that must also wrap

    > A quote with a [link](https://example.com) and enough words to wrap to a second line.
    """

    @Test func issue193NativeHitTestingUsesTheVisibleWordBoundaries() throws {
        let blocks = MarkdownBlocks.parse("A short introduction.\n\nbegin begin\n\nA paragraph with **bold**, `code` and 🧭.\n\nfinish finish")
        let context = MarkdownBlockView.Context(
            headingFont: nil, checkboxes: [:], onCheckbox: nil, folds: FoldSet(), isSelectable: true
        )
        let host = NSHostingView(rootView: MarkdownBody(
            blocks: blocks, context: context, firstBlockInset: 0, hasPointer: true
        )
        .font(.system(size: 12))
        .lineSpacing(3)
        .frame(width: 320, alignment: .leading))
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -3000, y: -3000), size: host.bounds.size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let surface = try #require(findSurface(in: host))
        let view = surface.makeSelectionView()
        #expect(view.bounds == surface.bounds)
        view.selectAll(nil)
        #expect(view.bounds == surface.bounds)
        let lines = try #require(surface.source?.lines)
        #expect(lines.count == 4)
        let first = try #require(lines.dropFirst().first)
        let last = try #require(lines.last)
        let start = view.characterIndexForInsertion(at: CGPoint(x: first.rect.minX + first.rect.width * 0.53, y: first.rect.midY))
        let end = view.characterIndexForInsertion(at: CGPoint(x: last.rect.minX + last.rect.width * 0.47, y: last.rect.midY))
        let expected = (view.string as NSString).range(of: "begin\nA paragraph with bold, code and 🧭.\nfinish")
        #expect(start == expected.location)
        #expect(end == NSMaxRange(expected))
        #expect(surface.source?.linkRects.isEmpty == true)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        func event(_ type: NSEvent.EventType, _ line: MarkdownLine, _ fraction: CGFloat) throws -> NSEvent {
            let point = CGPoint(x: line.rect.minX + line.rect.width * fraction, y: line.rect.midY)
            return try #require(NSEvent.mouseEvent(
                with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
        }
        window.postEvent(try event(.leftMouseUp, last, 0.47), atStart: true)
        window.postEvent(try event(.leftMouseDragged, last, 0.47), atStart: true)
        surface.mouseDown(with: try event(.leftMouseDown, first, 0.53))
        print("Issue193 drag bounds=\(surface.bounds) view=\(view.bounds) selection=\(view.selectedRange()) expected=\(expected)")
        #expect(view.selectedRange() == expected)
        #expect(view.bounds == surface.bounds)
    }

    @Test func issue193TextKitLinesFollowTheVisibleSwiftUIWords() throws {
        let fonts: [(String, Font)] = [
            ("footnote", .system(size: 12)),
            ("body", .system(size: 14)),
            ("custom", .custom("Georgia", fixedSize: 12)),
        ]
        let blocks = MarkdownBlocks.parse(source)
        let passage = try #require(MarkdownPassage.group(blocks, hasActions: false).first)
        for (name, font) in fonts {
            for width: CGFloat in [220, 380] {
                for spacing: CGFloat in [0, 3] {
                    let measurements = LineMeasurements()
                    let context = MarkdownBlockView.Context(
                        headingFont: font.weight(.semibold), checkboxes: [:], onCheckbox: nil, folds: FoldSet(), isSelectable: true
                    )
                    let host = NSHostingView(rootView: MarkdownBody(
                        blocks: blocks, context: context, firstBlockInset: 0, hasPointer: true
                    )
                    .font(font)
                    .lineSpacing(spacing)
                    .frame(width: width, alignment: .leading)
                    .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                        GeometryReader { proxy in
                            let lines = layouts.flatMap { text in
                                let origin = proxy[text.origin]
                                return text.layout.map { line in
                                    line.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                                }
                            }
                            LineProbe(lines: lines, measurements: measurements)
                        }
                    })
                    host.frame.size = host.fittingSize
                    host.layoutSubtreeIfNeeded()
                    host.displayIfNeeded()
                    let visible = measurements.lines
                    let surface = try #require(findSurface(in: host))
                    #expect(surface.source?.passage == passage)
                    #expect(surface.source?.linkRects.isEmpty == false)
                    let view = surface.makeSelectionView()
                    view.selectAll(nil)
                    let manager = try #require(view.layoutManager)
                    let container = try #require(view.textContainer)
                    manager.ensureLayout(for: container)
                    var native: [CGRect] = []
                    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, rect, _, _, _ in
                        native.append(rect)
                    }

                    #expect(!visible.isEmpty)
                    let rows = visible.reduce(into: [CGRect]()) { rows, rect in
                        if let last = rows.last, abs(last.midY - rect.midY) < 1 {
                            rows[rows.count - 1] = last.union(rect)
                        } else {
                            rows.append(rect)
                        }
                    }
                    print("Issue193 \(name) w=\(width) spacing=\(spacing) visible=\(rows.count) native=\(native.count)")
                    #expect(rows.count == native.count)
                    for (swiftUI, textKit) in zip(rows, native) {
                        #expect(swiftUI == textKit)
                    }
                }
            }
        }
    }

    private func findSurface(in view: NSView) -> MarkdownSelectionSurface? {
        if let surface = view as? MarkdownSelectionSurface { return surface }
        return view.subviews.lazy.compactMap { self.findSurface(in: $0) }.first
    }
}

@MainActor private final class LineMeasurements {
    var lines: [CGRect] = []
}

private struct LineProbe: NSViewRepresentable {
    let lines: [CGRect]
    let measurements: LineMeasurements

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        measurements.lines = lines
    }
}
#endif
