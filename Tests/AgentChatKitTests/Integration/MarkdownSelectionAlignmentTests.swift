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
                    let view = surface.makeSelectionView()
                    view.selectAll(nil)
                    let manager = try #require(view.layoutManager)
                    let container = try #require(view.textContainer)
                    manager.ensureLayout(for: container)
                    var native: [CGRect] = []
                    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) { _, rect, _, _, _ in
                        native.append(rect)
                    }
                    print("Issue193 \(name) w=\(width) spacing=\(spacing) visible=\(visible.count) native=\(native.count)")
                    #expect(!visible.isEmpty)
                    let rows = visible.reduce(into: [CGRect]()) { rows, rect in
                        if let last = rows.last, abs(last.midY - rect.midY) < 1 {
                            rows[rows.count - 1] = last.union(rect)
                        } else {
                            rows.append(rect)
                        }
                    }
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
