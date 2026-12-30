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
    /// All heights a table answered with, and where each cell's words stand in it, all pages side by side.
    private struct Seen {
        var heights: [CGFloat] = []
        var place: CGRect = .zero
        var cells: [CGRect] = []

        var words: CGRect { cells.reduce(.null) { $0.union($1) } }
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
            notes.seen.withLock { $0.heights += [needed] + answers }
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

    private func table(
        _ source: String = source, width: CGFloat = 318, offered more: [CGFloat] = [0], onAPage: Bool = false
    ) -> Seen {
        let notes = Notes()
        let view = Offers(width: width, more: more, notes: notes) {
            MarkdownText(source, isSelectable: false)
                .font(.system(size: 17))
                .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                    GeometryReader { proxy in Self.noting(layouts, proxy, in: notes) }
                }
        }
        if onAPage {
            let page = ScrollView { VStack { view.contentMargins(15) } }.contentMargins(20).safeAreaPadding(10)
            Self.show(page, CGSize(width: width + 200, height: 600))
        } else {
            Self.show(view, nil)
        }
        return notes.seen.withLock { $0 }
    }

    private static func show(_ view: some View, _ size: CGSize?) {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size ?? host.fittingSize)
        host.layoutSubtreeIfNeeded()
    }

    private static func noting(_ layouts: Text.LayoutKey.Value, _ proxy: GeometryProxy, in notes: Notes) -> some View {
        let cells = layouts.map { text in
            text.layout.reduce(CGRect.null) { all, line in
                let origin = proxy[text.origin], rect = line.typographicBounds.rect
                return all.union(rect.offsetBy(dx: origin.x, dy: origin.y))
            }
        }
        notes.seen.withLock {
            $0.place = CGRect(origin: .zero, size: proxy.size)
            $0.cells = cells
        }
        return Color.clear
    }

    /// None offered, a little more, more, much more, less; from the first time it is asked on, so that nothing jumps.
    @Test(arguments: [false, true])
    func itIsAsTallAsItsRowsWhateverHeightItIsOffered(onAPage: Bool) {
        let heights = table(offered: [0.4, 20, 300, -20], onAPage: onAPage).heights
        #expect(heights.count >= 5 && heights[0] > 150)
        #expect(Set(heights).count == 1, "\(heights)")
    }

    @Test(arguments: [CGFloat(0), 0.4, 20, 300])
    func everyRowLiesInsideIt(more: CGFloat) {
        let table = table(offered: [more])
        #expect(table.cells.count == 15)
        #expect(table.words.minY >= 0 && table.words.maxY <= table.place.maxY, "words \(table.words) in \(table.place)")
    }

    /// Names beside numbers, as in the table that lost the last digit of each number on Jai's phone.
    @Test func namesWrapSoThatTheNumbersFitBesideThem() {
        let table = table("""
        | What asked | Requests |
        |---|---:|
        | GitHub notifications | 150,339 |
        | Tool connections, listings, probes and other requests without a tool call | 154,702 |
        | **Total** | **445,299** |
        """)
        #expect(table.cells.count == 8 && table.words.maxX <= 318, "\(table.words)")
        let numbers = [3, 5, 7].map { table.cells[$0] }
        #expect(Set(numbers.map { ($0.maxX * 2).rounded() }).count == 1, "they end below each other: \(numbers)")
        #expect(numbers.allSatisfy { $0.height < 25 }, "each on one line: \(numbers)")
    }

    @Test(arguments: [CGFloat(200), 318, 326, 500], 2...8)
    func noWordIsCutByAPagesEdgeOrBroken(width: CGFloat, columns: Int) {
        for onAPage in [false, true] {
            noWordIsCutByAPagesEdgeOrBroken(width: width, columns: columns, onAPage: onAPage)
        }
    }

    private func noWordIsCutByAPagesEdgeOrBroken(width: CGFloat, columns: Int, onAPage: Bool) {
        let words = ["Period", "150,339", "A few words that take some lines", "2026-12-30", "12 %", "`code`", "Yes", "Done"]
        func row(_ shift: Int) -> String {
            "| " + (0..<columns).map { words[($0 + shift) % words.count] }.joined(separator: " | ") + " |"
        }
        let table = table(
            ([row(0), "|" + String(repeating: "---|", count: columns)] + (1...5).map(row)).joined(separator: "\n"),
            width: width, onAPage: onAPage
        )
        #expect(table.cells.count == 6 * columns)
        for (index, cell) in table.cells.enumerated() {
            let word = words[(index / columns + index % columns) % words.count]
            let page = (cell.minX / width).rounded(.down)
            #expect(cell.maxX <= (page + 1) * width, "\(word) at \(cell) on page \(page) of \(width)")
            #expect(cell.height < 25 || word.contains(" "), "\(word) on more than one line: \(cell)")
        }
        #expect(table.place.width <= width, "it takes no more room than it has")
    }
}
#endif
