import SwiftUI

/// A GitHub table: a header on the fill, a hairline between rows, each column aligned as its `:---:` says. One with more
/// columns than there is room for is read sideways, in pages of whole columns: "150,339" cut by an edge would read as
/// another number. An arrow in its header says that it goes on, and goes there.
struct MarkdownTableView: View {
    /// What shows of a wide table.
    private struct Reading: Equatable {
        var page = 0
        var pages = 1
        var width: CGFloat = 0

        var isLast: Bool { page >= pages - 1 }
    }

    @Environment(\.chatTheme) private var theme
    let table: MarkdownTable
    @State private var position = ScrollPosition(edge: .leading)
    @State private var reading = Reading()

    var body: some View {
        SidewaysPages {
            MarkdownTableParts(table: table)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: Reading.self) { @Sendable scroll in
            let width = max(1, scroll.containerSize.width)
            return Reading(
                page: Int((scroll.contentOffset.x / width).rounded()),
                pages: Int((scroll.contentSize.width / width).rounded()), width: width
            )
        } action: { before, now in
            reading = now
            if before.width != now.width {
                position.scrollTo(x: CGFloat(before.page) * now.width)
            }
        }
        .accessibilityIdentifier("markdown-table")
        .overlay(alignment: .topTrailing) {
            if reading.pages > 1 {
                arrow
            }
        }
    }

    private var arrow: some View {
        Button {
            let page = reading.isLast ? 0 : reading.page + 1
            withAnimation(ChatMotion.fold) { position.scrollTo(x: CGFloat(page) * reading.width) }
        } label: {
            Image(systemName: reading.isLast ? theme.symbols.back : theme.symbols.drillIn)
                .font(theme.font(.subheadline).weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: MarkdownTablePages.margin)
                .padding(.leading, ChatSpace.lg)
                .padding(.vertical, ChatSpace.sm)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(reading.isLast ? "First columns" : "More columns")
        .accessibilityIdentifier("markdown-table-more")
    }
}

/// The table itself, all its pages side by side.
private struct MarkdownTableParts: View {
    @Environment(\.chatTheme) private var theme
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fonts
    let table: MarkdownTable

    var body: some View {
        MarkdownTableLayout(rows: table.rows.count + 1, needed: needed) {
            UnevenRoundedRectangle(
                topLeadingRadius: ChatRadius.sm, topTrailingRadius: ChatRadius.sm, style: .continuous
            )
            .fill(theme.groundFill)
            .layoutValue(key: MarkdownTablePart.self, value: .headerFill)
            row(table.header, at: 0)
            ForEach(table.rows.indices, id: \.self) { index in
                Divider()
                    .layoutValue(key: MarkdownTablePart.self, value: .line(above: index + 1))
                row(table.rows[index], at: index + 1)
            }
            RoundedRectangle(cornerRadius: ChatRadius.sm, style: .continuous)
                .strokeBorder(theme.line, lineWidth: MarkdownStyle.hairline)
                .layoutValue(key: MarkdownTablePart.self, value: .border)
        }
    }

    private func row(_ cells: [AttributedString], at row: Int) -> some View {
        ForEach(cells.indices.prefix(table.header.count), id: \.self) { column in
            let alignment = table.alignment(of: column)
            Text(cells[column])
                .fontWeight(row == 0 ? .semibold : nil)
                .multilineTextAlignment(alignment.ofText)
                .padding(.horizontal, ChatSpace.sm)
                .padding(.vertical, ChatSpace.xs)
                .layoutValue(
                    key: MarkdownTablePart.self, value: .cell(row: row, column: column, alignment: alignment)
                )
        }
    }

    /// How narrow each column may get: as wide as its widest word, and never narrower than a few words.
    private var needed: [CGFloat] {
        // Bold, the widest that a cell's words can be.
        let type = (font ?? .body).bold()
        let words = WordWidths(type.resolve(in: fonts).ctFont)
        let code = WordWidths(type.monospaced().resolve(in: fonts).ctFont)
        let fewWords = words.width(of: "twelve chars")
        return table.header.indices.map { column in
            let widest = ([table.header] + table.rows).reduce(fewWords) { widest, row in
                guard row.indices.contains(column) else {
                    return widest
                }
                let own = row[column].runs.contains { $0.inlinePresentationIntent?.contains(.code) == true }
                    ? max(words.widest(in: row[column]), code.widest(in: row[column])) : words.widest(in: row[column])
                return max(widest, own)
            }
            return widest.rounded(.up) + 1 + 2 * ChatSpace.sm
        }
    }
}

private extension MarkdownTable {
    func alignment(of column: Int) -> Alignment {
        alignments.indices.contains(column) ? alignments[column] : .leading
    }
}

private extension MarkdownTable.Alignment {
    var ofText: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}
