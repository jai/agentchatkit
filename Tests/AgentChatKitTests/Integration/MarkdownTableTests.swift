#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Synchronization
import Testing

/// A table keeps every row on screen, at whatever height its place offers it. A list measures a row, rounds that up to a
/// whole pixel and offers it back. A table whose cells filled that height answered with a greater one, so its rows were
/// drawn taller than the table and its last ones fell below its edge: 63 of 104 tables on Jai's phone, 30 Dec 2026.
@MainActor
struct MarkdownTableTests {
    /// The heights a table answered with, and where its words stand in it.
    private struct Seen {
        var heights: [CGFloat] = []
        var place: CGRect = .zero
        var words: CGRect = .null
        var texts = 0
    }

    private final class Notes: Sendable {
        let seen = Mutex(Seen())
    }

    /// Asks its view for its height at each offer, then places it at the last one.
    private struct Offers: Layout {
        let width: CGFloat
        let more: [CGFloat]
        let notes: Notes

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let needed = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            let answers = more.map {
                subviews[0].sizeThatFits(ProposedViewSize(width: width, height: needed + $0)).height
            }
            notes.seen.withLock { $0.heights = [needed] + answers }
            return CGSize(width: width, height: needed)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(
                at: bounds.origin, proposal: ProposedViewSize(width: width, height: bounds.height + (more.last ?? 0))
            )
        }
    }

    private static let long = "A cell with a long sentence that has to wrap at the widest a cell may be, and so takes some lines"
    private static let source = """
    | Name | What it says | Why |
    |---|---|---|
    | One | \(long) | Yes |
    | Two | \(long) | No |
    | Three | Short | No |
    | Total | 445,299 | |
    """

    private func table(offered more: [CGFloat]) -> Seen {
        let notes = Notes()
        let view = Offers(width: 318, more: more, notes: notes) {
            MarkdownText(Self.source, isSelectable: false)
                .font(.system(size: 17))
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in Self.noting(layouts, proxy, in: notes) }
                }
        }
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 318, height: host.fittingSize.height)
        host.layoutSubtreeIfNeeded()
        return notes.seen.withLock { $0 }
    }

    private static func noting(_ layouts: Text.LayoutKey.Value, _ proxy: GeometryProxy, in notes: Notes) -> some View {
        let words = layouts.reduce(CGRect.null) { all, text in
            text.layout.reduce(all) { all, line in
                let origin = proxy[text.origin], rect = line.typographicBounds.rect
                return all.union(rect.offsetBy(dx: origin.x, dy: origin.y))
            }
        }
        notes.seen.withLock {
            $0.place = CGRect(origin: .zero, size: proxy.size)
            $0.words = words
            $0.texts = layouts.count
        }
        return Color.clear
    }

    @Test func itIsAsTallAsItsRowsWhateverHeightItIsOffered() {
        let heights = table(offered: [0.4, 20, 300, -20]).heights
        #expect(heights.count == 5 && heights[0] > 150)
        #expect(Set(heights).count == 1, "none offered, a little more, more, much more, less: \(heights)")
    }

    @Test(arguments: [CGFloat(0), 0.4, 20, 300])
    func everyRowLiesInsideIt(more: CGFloat) {
        let table = table(offered: [more])
        #expect(table.texts == 15)
        #expect(table.words.minY >= 0 && table.words.maxY <= table.place.maxY, "words \(table.words) in \(table.place)")
    }
}
#endif
