import SwiftUI

/// The columns of a table on pages as wide as the room there is: whole columns side by side, as many as go on a page.
struct MarkdownTablePages: Equatable {
    struct Column: Equatable {
        /// So wide its longest cell stands on one line, or as wide as a cell may be.
        let wanted: CGFloat
        /// So wide none of its words is cut.
        let needed: CGFloat
    }

    struct Place: Equatable {
        /// From the first page's edge.
        let start: CGFloat
        let width: CGFloat
    }

    /// Kept clear at the end of each page, for the arrow to the next.
    static let margin: CGFloat = 24
    /// In less room than this a table is only asked how far it gives.
    private static let leastRoom: CGFloat = 64
    /// What is over by less than this is over by rounding.
    private static let rounding: CGFloat = 0.5

    /// By column.
    private(set) var places: [Place] = []
    private(set) var count = 0

    init(_ columns: [Column], room offered: CGFloat) {
        let room = max(offered, Self.leastRoom)
        guard columns.reduce(0, { $0 + $1.needed }) > room + Self.rounding else {
            add(columns[...], in: room, startingAt: 0)
            return
        }
        let space = max(room - Self.margin, Self.leastRoom)
        var page = columns[..<0]
        for index in columns.indices {
            let withNext = columns[page.startIndex...index]
            if !page.isEmpty, withNext.reduce(0, { $0 + $1.needed }) > space {
                add(page, in: space, startingAt: CGFloat(count) * room)
                page = columns[index...index]
            } else {
                page = withNext
            }
        }
        add(page, in: space, startingAt: CGFloat(count) * room)
    }

    /// Where the last column ends.
    var width: CGFloat { places.last.map { $0.start + $0.width } ?? 0 }

    /// Each column gets what it wants, or, with less room, what it needs and a like part of what it wants beyond that.
    private mutating func add(_ columns: ArraySlice<Column>, in space: CGFloat, startingAt start: CGFloat) {
        let wanted = columns.reduce(0) { $0 + $1.wanted }
        let needed = columns.reduce(0) { $0 + $1.needed }
        let part = wanted <= space + Self.rounding ? 1 : max(0, space - needed) / max(1, wanted - needed)
        var start = start
        for column in columns {
            let width = min(column.needed + (column.wanted - column.needed) * part, space)
            places.append(Place(start: start, width: width))
            start += width
        }
        count += 1
    }
}

/// How wide words are in one type.
struct WordWidths {
    private let font: CTFont
    private let ascii: [CGFloat]

    init(_ font: CTFont) {
        let characters = (0..<128).map(UniChar.init)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        var advances = [CGSize](repeating: .zero, count: characters.count)
        CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, characters.count)
        self.font = font
        ascii = advances.map(\.width)
    }

    func widest(in text: AttributedString) -> CGFloat {
        String(text.characters).split(whereSeparator: \.isWhitespace).reduce(0) { max($0, width(of: $1)) }
    }

    func width(of word: Substring) -> CGFloat {
        if word.utf8.allSatisfy({ $0 < 128 }) {
            return word.utf8.reduce(0) { $0 + ascii[Int($1)] }
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(word), attributes: [.font: font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}

/// What a view in a `MarkdownTableLayout` is.
enum MarkdownTablePart: LayoutValueKey, Equatable {
    case headerFill
    case cell(row: Int, column: Int, alignment: MarkdownTable.Alignment)
    case line(above: Int)
    case border

    static var defaultValue: Self { .border }
}

/// Where the parts of a table go, on pages as wide as it is offered. Each row is as tall as its tallest cell, whatever
/// height it is offered.
struct MarkdownTableLayout: Layout {
    let rows: Int
    /// How narrow each column may get.
    let needed: [CGFloat]

    static var layoutProperties: LayoutProperties {
        // A `Divider` lies down in a stack from top to bottom.
        var properties = LayoutProperties()
        properties.stackOrientation = .vertical
        return properties
    }

    struct Cache {
        /// Each view on as few lines as it can stand on.
        let natural: [CGSize]
        let columns: [MarkdownTablePages.Column]
        let line: CGFloat
        fileprivate var plan: Plan?
    }

    /// The table in one room.
    fileprivate struct Plan {
        let room: CGFloat
        let pages: MarkdownTablePages
        /// Of each view.
        let sizes: [CGSize]
        let tops: [CGFloat]
        let heights: [CGFloat]

        var height: CGFloat { (tops.last ?? 0) + (heights.last ?? 0) }
    }

    func makeCache(subviews: Subviews) -> Cache {
        var wanted = [CGFloat](repeating: 0, count: needed.count), line: CGFloat = 0
        let natural = subviews.map { view in
            switch view[MarkdownTablePart.self] {
            case .cell(_, let column, _):
                let size = view.sizeThatFits(.unspecified)
                wanted[column] = max(wanted[column], size.width)
                return size
            case .line:
                line = line > 0 ? line : view.sizeThatFits(.unspecified).height
                return .zero
            case .headerFill, .border:
                return .zero
            }
        }
        let widest = MarkdownStyle.tableCellMaxWidth + 2 * ChatSpace.sm
        let columns = zip(wanted, needed).map { wanted, needed in
            MarkdownTablePages.Column(wanted: min(wanted, widest), needed: min(wanted, needed, widest))
        }
        return Cache(natural: natural, columns: columns, line: line)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let plan = plan(for: proposal.width ?? .infinity, subviews, &cache)
        let width = plan.pages.count > 1 ? plan.room * CGFloat(plan.pages.count) : plan.pages.width
        return CGSize(width: width, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let plan = plan(for: proposal.width ?? .infinity, subviews, &cache)
        func place(_ view: LayoutSubview, from top: CGFloat, height: CGFloat) {
            view.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + top),
                proposal: ProposedViewSize(width: plan.pages.width, height: height)
            )
        }
        for (view, size) in zip(subviews, plan.sizes) {
            switch view[MarkdownTablePart.self] {
            case .headerFill:
                place(view, from: 0, height: plan.heights[0])
            case .cell(let row, let column, let alignment):
                let place = plan.pages.places[column]
                view.place(at: CGPoint(
                    x: bounds.minX + place.start + (place.width - size.width) * alignment.shareBefore,
                    y: bounds.minY + plan.tops[row] + (plan.heights[row] - size.height) / 2
                ), proposal: ProposedViewSize(width: place.width, height: nil))
            case .line(let row):
                place(view, from: plan.tops[row] - cache.line, height: cache.line)
            case .border:
                place(view, from: 0, height: plan.height)
            }
        }
    }

    private func plan(for room: CGFloat, _ subviews: Subviews, _ cache: inout Cache) -> Plan {
        if let plan = cache.plan, plan.room == room {
            return plan
        }
        let pages = MarkdownTablePages(cache.columns, room: room)
        var heights = [CGFloat](repeating: 0, count: rows), top: CGFloat = 0
        let sizes = zip(subviews, cache.natural).map { view, natural in
            guard case .cell(let row, let column, _) = view[MarkdownTablePart.self] else {
                return natural
            }
            let width = pages.places[column].width
            let size = natural.width <= width
                ? natural : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            heights[row] = max(heights[row], size.height)
            return size
        }
        let tops = heights.map { height in
            defer { top += height + cache.line }
            return top
        }
        let plan = Plan(room: room, pages: pages, sizes: sizes, tops: tops, heights: heights)
        cache.plan = plan
        return plan
    }
}

private extension MarkdownTable.Alignment {
    /// How much of a cell's spare width stands before its words.
    var shareBefore: CGFloat {
        switch self {
        case .leading: 0
        case .center: 0.5
        case .trailing: 1
        }
    }
}
