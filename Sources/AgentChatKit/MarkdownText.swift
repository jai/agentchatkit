import SwiftUI

/// Markdown drawn as GitHub draws it: paragraphs, headings, nested bullet, numbered and task lists, fenced code and
/// tables that scroll sideways when wide, quotes, rules, images and `<details>` sections that open in place, with bold,
/// italic, strikethrough, `code` and links inside them. On macOS adjacent prose shares a selection while retaining
/// the same SwiftUI layout and accessibility as the other platforms. Code, tables, images and controls end
/// a passage. Command-A selects the current passage.
public struct MarkdownText: View {
    #if os(macOS)
    private let source: String
    @State private var stream = MarkdownStream()
    /// Parses the source on each access. The rendered view keeps its own per-message streaming snapshot.
    public var blocks: [MarkdownBlock] { MarkdownBlocks.parse(source) }
    #else
    public let blocks: [MarkdownBlock]
    #endif
    /// For small text, whose headings would otherwise tower over it.
    private let headingFont: Font?
    private let onCheckbox: ((Int, Bool) -> Void)?
    /// By block: which checkbox of the text it is, counting from 0, as the Worker counts them.
    #if !os(macOS)
    private let checkboxes: [Int: Int]
    #endif
    /// Room kept clear beside the first block only, for buttons over its top corner: the rest uses the full width.
    private let firstBlockInset: CGFloat
    /// Whether its words can be selected. A chat bubble on the phone turns it off: there a long press is the bubble's
    /// Copy, for the whole message, where selection took one paragraph at a time.
    private let isSelectable: Bool
    /// The `<details>` sections opened.
    @State private var folds = FoldSet()

    public init(
        _ source: String, headingFont: Font? = nil, firstBlockInset: CGFloat = 0,
        onCheckbox: ((Int, Bool) -> Void)? = nil, isSelectable: Bool = true
    ) {
        self.isSelectable = isSelectable
        #if os(macOS)
        self.source = source
        #else
        let parsed = MarkdownBlocks.parse(source)
        blocks = parsed
        checkboxes = Self.checkboxIndices(parsed)
        #endif
        self.headingFont = headingFont
        self.firstBlockInset = firstBlockInset
        self.onCheckbox = onCheckbox
    }

    private static func checkboxIndices(_ parsed: [MarkdownBlock]) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: parsed.flatMap(\.flattened).filter(Self.isCheckbox).enumerated()
            .map { ($1.id, $0) })
    }

    private static func isCheckbox(_ block: MarkdownBlock) -> Bool {
        guard case .listItem = block.kind else {
            return false
        }
        return MarkdownBlockView.checkedState(block) != nil
    }

    public var body: some View {
        #if os(macOS)
        let blocks = stream.parse(source)
        let checkboxes = onCheckbox == nil ? [:] : Self.checkboxIndices(blocks)
        #endif
        let context = MarkdownBlockView.Context(
            headingFont: headingFont, checkboxes: checkboxes, onCheckbox: onCheckbox, folds: folds,
            isSelectable: isSelectable
        )
        return MarkdownBody(blocks: blocks, context: context, firstBlockInset: firstBlockInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .selectable(isSelectable)
    }
}

/// Keep the same block views, including their own heading traits and list layout, whether or not selection is on.
struct MarkdownBody: View {
    let blocks: [MarkdownBlock]
    let context: MarkdownBlockView.Context
    let firstBlockInset: CGFloat

    #if os(macOS)
    @State var hasPointer = false
    #endif

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: ChatSpace.sm) {
            ForEach(MarkdownPassage.group(blocks, hasActions: context.onCheckbox != nil)) { passage in
                if passage.blocks.count > 1 {
                    MarkdownPassageView(
                        passage: passage, context: context, inset: passage.id == blocks.first?.id ? firstBlockInset : 0,
                        active: hasPointer && context.isSelectable
                    )
                } else if let block = passage.blocks.first {
                    single(block)
                }
            }
        }
        .contentShape(.rect)
        .onHover { inside in
            if inside { hasPointer = true }
        }
        #else
        VStack(alignment: .leading, spacing: ChatSpace.sm) {
            ForEach(blocks) { single($0) }
        }
        #endif
    }

    private func single(_ block: MarkdownBlock) -> some View {
        MarkdownBlockView(block: block, context: context)
            .padding(.trailing, block.id == blocks.first?.id ? firstBlockInset : 0)
    }
}

#if os(macOS)
/// Keep one snapshot per rendered message. A plain word appended to ordinary prose cannot change
/// earlier blocks. Reparse on edits, Markdown punctuation, line breaks and ambiguous endings.
@MainActor final class MarkdownStream {
    private var previous = ""
    private var blocks: [MarkdownBlock] = []

    func parse(_ source: String) -> [MarkdownBlock] {
        if !source.utf8.elementsEqual(previous.utf8), !appendProse(source) {
            blocks = MarkdownBlocks.parse(source)
        }
        previous = source
        return blocks
    }

    private func appendProse(_ source: String) -> Bool {
        guard let last = blocks.last, last.kind == .paragraph,
              let run = last.content.runs.last, run.link == nil, run.inlinePresentationIntent == nil,
              run.imageURL == nil, let end = previous.utf8.last, end == 46 || Self.isLetter(end),
              source.utf8.starts(with: previous.utf8)
        else { return false }
        let added = source.utf8.dropFirst(previous.utf8.count)
        let letters = added.first == 32 ? added.dropFirst() : added
        guard !letters.isEmpty, letters.allSatisfy(Self.isLetter), end != 46 || added.first == 32,
              previous.hasSuffix(String(last.content[run.range].characters))
        else { return false }
        // A link definition can end in the same letters as visible text. A bare "1." after
        // a hard break becomes a list marker as soon as the next token adds a space.
        let line = previous.reversed().prefix { !$0.isNewline }
        guard !line.contains("]"), line.contains(where: \.isLetter), !previous.contains("]:") else { return false }
        let words = AttributedString(String(decoding: added, as: UTF8.self), attributes: run.attributes)
        blocks[blocks.count - 1].content.append(words)
        return true
    }

    private nonisolated static func isLetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }
}

private struct MarkdownParagraphs: View, Equatable {
    let blocks: ArraySlice<MarkdownBlock>
    let inset: CGFloat

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.inset == rhs.inset && lhs.blocks == rhs.blocks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ChatSpace.sm) {
            ForEach(blocks) { block in
                Text(block.content)
                    .padding(.trailing, block.id == blocks.first?.id ? inset : 0)
            }
        }
    }
}

/// A reply can grow for a long time with no pointer over it. Avoid involving an AppKit view in its
/// layout until the reader enters the passage. Keep it across drags outside the passage and keyboard use.
private struct MarkdownPassageView: View {
    let passage: MarkdownPassage
    let context: MarkdownBlockView.Context
    let inset: CGFloat
    let active: Bool
    @State private var highlight = MarkdownHighlight()

    var body: some View {
        VStack(alignment: .leading, spacing: ChatSpace.sm) {
            if passage.blocks.allSatisfy({ $0.kind == .paragraph }) {
                MarkdownParagraphs(blocks: passage.blocks.dropLast(), inset: inset)
                    .equatable()
                if let last = passage.blocks.last { Text(last.content) }
            } else {
                ForEach(passage.blocks) { block in
                    MarkdownBlockView(block: block, context: context)
                        .padding(.trailing, block.id == passage.id ? inset : 0)
                }
            }
        }
        // A multi-block passage has one native selection. Keep SwiftUI's independent
        // text selections disabled throughout its lifetime so hover never replaces the words.
        .textSelection(.disabled)
        .background {
            if active {
                MarkdownHighlightLayer(highlight: highlight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            if active {
                GeometryReader { proxy in
                    MarkdownSelectionOverlay(
                        passage: passage,
                        layouts: layouts.map { MarkdownTextLayout(origin: proxy[$0.origin], layout: $0.layout) },
                        highlight: highlight
                    )
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Only independently interactive blocks break a passage. The first paragraph's reserved corner is a
/// margin on that paragraph, so it can still participate in a drag into the rest of the message.
struct MarkdownPassage: Identifiable, Equatable {
    let id: Int
    private(set) var blocks: [MarkdownBlock]

    static func group(_ blocks: [MarkdownBlock], hasActions: Bool) -> [Self] {
        var passages: [Self] = []
        var joining = false
        for block in blocks {
            let prose: Bool
            switch block.kind {
            case .paragraph, .heading, .quote:
                prose = true
            case .listItem:
                prose = !hasActions || MarkdownBlockView.checkedState(block) == nil
            default:
                prose = false
            }
            if joining, prose, let last = passages.indices.last {
                passages[last].blocks.append(block)
            } else {
                passages.append(Self(id: block.id, blocks: [block]))
            }
            joining = prose
        }
        return passages
    }
}
#endif

/// One block of `MarkdownText`, and the blocks inside it.
struct MarkdownBlockView: View {
    @Environment(\.chatTheme) private var theme
    struct Context {
        let headingFont: Font?
        let checkboxes: [Int: Int]
        let onCheckbox: ((Int, Bool) -> Void)?
        let folds: FoldSet
        let isSelectable: Bool
    }

    let block: MarkdownBlock
    let context: Context

    /// `PRMarkdown.clean` draws a task as one of these. Nil for an ordinary list item.
    nonisolated static func checkedState(_ block: MarkdownBlock) -> Bool? {
        switch block.content.characters.first {
        case "☐": false
        case "☑︎": true
        default: nil
        }
    }

    var body: some View {
        switch block.kind {
        case .paragraph:
            Text(block.content)
                .linkTaps(block.content, context)
        case .heading(let level):
            Text(block.content)
                .linkTaps(block.content, context)
                .font(context.headingFont ?? (level <= 2 ? theme.font(.headline) : theme.font(.subheadline).weight(.semibold)))
                #if os(macOS)
                // A selectable Text exposes a pair of AXStaticText elements. Keep one heading in the rotor
                // while the shared selection layer handles the pointer.
                .accessibilityElement(children: block.content.runs.contains { $0.link != nil } ? .contain : .ignore)
                .accessibilityLabel(Text(block.content))
                #endif
                .accessibilityAddTraits(.isHeader)
        case .listItem(let marker, let depth):
            listItem(marker: marker)
                .padding(.leading, CGFloat(depth - 1) * MarkdownStyle.indent)
        case .code:
            ScrollView(.horizontal, showsIndicators: false) {
                theme.code(Text(block.content))
                    .fixedSize()
                    .padding(ChatSpace.sm)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.fill.tertiary, in: .rect(cornerRadius: ChatRadius.md))
        case .quote:
            Text(block.content)
                .linkTaps(block.content, context)
                .foregroundStyle(.secondary)
                .padding(.leading, MarkdownStyle.quoteInset)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: MarkdownStyle.quoteBar)
                }
        case .rule:
            Divider()
        case let .table(table):
            MarkdownTableView(table: table)
        case let .image(url):
            MarkdownImage(url: url, alt: String(block.content.characters))
        case let .details(inner):
            details(inner)
        }
    }

    @ViewBuilder private func listItem(marker: String) -> some View {
        if let onCheckbox = context.onCheckbox, let index = context.checkboxes[block.id],
           let isChecked = Self.checkedState(block) {
            Button { onCheckbox(index, !isChecked) } label: {
                MarkdownListItemLayout(gap: MarkdownStyle.markerGap) {
                    Image(systemName: isChecked ? theme.symbols.taskDone : theme.symbols.taskOpen)
                        .foregroundStyle(isChecked ? Color.accentColor : Color.secondary)
                    // After the box and the space that follows it, so wrapped lines line up with the first.
                    let box = block.content.index(afterCharacter: block.content.startIndex)
                    let words = block.content[box...].characters.prefix(while: \.isWhitespace).count
                    Text(AttributedString(block.content[block.content.index(box, offsetByCharacters: words)...]))
                        .multilineTextAlignment(.leading)
                }
            }
            .buttonStyle(.plain)
            .accessibilityValue(isChecked ? "checked" : "unchecked")
            .accessibilityIdentifier("pr-checkbox-\(index)")
        } else {
            MarkdownListItemLayout(gap: MarkdownStyle.markerGap) {
                Text(marker)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(block.content)
                    .linkTaps(block.content, context)
            }
        }
    }

    /// GitHub's fold: the summary, a chevron, and what it holds once opened.
    private func details(_ inner: [MarkdownBlock]) -> some View {
        let id = "markdown-details-\(block.id)"
        let isOpen = context.folds.isFlipped(id)
        return VStack(alignment: .leading, spacing: ChatSpace.sm) {
            Button { context.folds.toggle(id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: MarkdownStyle.markerGap) {
                    Image(systemName: theme.symbols.fold)
                        .font(theme.font(.caption).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                    Text(block.content)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "open" : "closed")
            .accessibilityIdentifier(id)
            if isOpen {
                MarkdownBody(blocks: inner, context: context, firstBlockInset: 0)
                    .padding(.leading, MarkdownStyle.indent)
                    .transition(.opacity)
            }
        }
    }
}

/// A GitHub table: a header on the fill, a hairline between rows, each column aligned as its `:---:` says. Wider than
/// the text, it scrolls sideways; a long cell wraps at `MarkdownStyle.tableCellMaxWidth`.
private struct MarkdownTableView: View {
    @Environment(\.chatTheme) private var theme
    let table: MarkdownTable

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                row(table.header, isHeader: true)
                ForEach(table.rows.indices, id: \.self) { index in
                    Divider()
                    row(table.rows[index], isHeader: false)
                }
            }
            // As tall as its rows, whatever height it is offered: its cells would stretch to fill any more than that.
            .fixedSize(horizontal: false, vertical: true)
            .overlay(
                RoundedRectangle(cornerRadius: ChatRadius.sm, style: .continuous)
                    .strokeBorder(theme.line, lineWidth: MarkdownStyle.hairline)
            )
            .clipShape(.rect(cornerRadius: ChatRadius.sm, style: .continuous))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityIdentifier("markdown-table")
    }

    private func row(_ cells: [AttributedString], isHeader: Bool) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { column, words in
                CappedWidth(maxWidth: MarkdownStyle.tableCellMaxWidth) {
                    Text(words)
                        .fontWeight(isHeader ? .semibold : nil)
                        .multilineTextAlignment(textAlignment(column))
                }
                .padding(.horizontal, ChatSpace.sm)
                .padding(.vertical, ChatSpace.xs)
                // Each cell fills its row and column, so the header's fill has no gaps.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment(column))
                .background(isHeader ? theme.groundFill : Color.clear)
                .gridColumnAlignment(gridAlignment(column))
            }
        }
    }

    private func alignment(_ column: Int) -> MarkdownTable.Alignment {
        table.alignments.indices.contains(column) ? table.alignments[column] : .leading
    }

    private func textAlignment(_ column: Int) -> TextAlignment {
        switch alignment(column) {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func frameAlignment(_ column: Int) -> Alignment {
        switch alignment(column) {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func gridAlignment(_ column: Int) -> HorizontalAlignment {
        switch alignment(column) {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// An image on its own line, as wide as the text and no taller than `MarkdownStyle.imageMaxHeight`; its alt text while
/// it loads and when it can't be read (a private repo's attachment needs GitHub's sign-in).
private struct MarkdownImage: View {
    @Environment(\.chatTheme) private var theme
    let url: URL
    let alt: String

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: ChatMotion.swap)) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: MarkdownStyle.imageMaxHeight, alignment: .leading)
                    .clipShape(.rect(cornerRadius: ChatRadius.sm, style: .continuous))
                    .accessibilityLabel(alt)
            } else {
                Label(alt.isEmpty ? "Image" : alt, systemImage: theme.symbols.attachPhoto)
                    .labelStyle(.chatIconText)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Its view at its own width up to `maxWidth`, and wrapped to `maxWidth` past it, with the height that takes. A table in
/// a sideways scroll offers no width, so a cell's words would otherwise be measured on one line and drawn on several.
private struct CappedWidth: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else {
            return .zero
        }
        let width = self.width(view, proposal)
        return CGSize(width: width, height: view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }

    private func width(_ view: LayoutSubview, _ proposal: ProposedViewSize) -> CGFloat {
        let ideal = view.sizeThatFits(.unspecified).width
        return min(ideal, maxWidth, proposal.width ?? .infinity)
    }
}

extension View {
    /// On iOS, a tap on a link in selectable text opens it (`markdownLinkTaps`). The Mac's selection layer opens links
    /// itself, and text that can't be selected opens them as SwiftUI does.
    @ViewBuilder func linkTaps(_ content: AttributedString, _ context: MarkdownBlockView.Context) -> some View {
        #if os(iOS)
        markdownLinkTaps(content, isOn: context.isSelectable)
        #else
        self
        #endif
    }

    /// Text selection on or off, as a value.
    @ViewBuilder func selectable(_ isOn: Bool) -> some View {
        if isOn {
            textSelection(.enabled)
        } else {
            textSelection(.disabled)
        }
    }
}
