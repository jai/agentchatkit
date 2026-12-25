#if os(macOS)
import AppKit
import SwiftUI

/// SwiftUI has already shaped the words, chosen a font for each run and wrapped the lines. Use its actual
/// coordinates for the native selection instead of asking TextKit to guess the same typography a second time.
struct MarkdownTextLayout: Equatable {
    let origin: CGPoint
    let layout: Text.Layout
}

struct MarkdownSelectionOverlay: NSViewRepresentable {
    let passage: MarkdownPassage
    let layouts: [MarkdownTextLayout]
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var direction
    @Environment(\.multilineTextAlignment) private var alignment

    func makeNSView(context: Context) -> MarkdownSelectionSurface {
        MarkdownSelectionSurface(frame: .zero)
    }

    func updateNSView(_ view: MarkdownSelectionSurface, context: Context) {
        view.openURL = openURL
        view.update(MarkdownSelectionSource(
            passage: passage, layouts: layouts, direction: direction, alignment: alignment
        ))
    }
}

/// Keep the plain surface cheap while a message is streaming. The text system is made on first use.
final class MarkdownSelectionSurface: NSView {
    private(set) var source: MarkdownSelectionSource?
    var openURL: OpenURLAction?
    private(set) var selectionView: MarkdownSelectionView?

    func update(_ source: MarkdownSelectionSource) {
        self.source = source
        selectionView?.openURL = openURL
        selectionView?.refresh(source)
        window?.invalidateCursorRects(for: self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let view = makeSelectionView()
        window?.makeFirstResponder(view)
        view.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        makeSelectionView().menu(for: event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .iBeam)
        source?.linkRects.forEach { addCursorRect($0, cursor: .pointingHand) }
    }

    func makeSelectionView() -> MarkdownSelectionView {
        if let selectionView { return selectionView }
        let view = MarkdownSelectionView(usingTextLayoutManager: false)
        view.frame = bounds
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = false
        view.textContainer?.containerSize = NSSize(width: bounds.width, height: CGFloat.greatestFiniteMagnitude)
        view.delegate = view
        view.autoresizingMask = [.width, .height]
        view.source = { [weak self] in self?.source }
        view.openURL = openURL
        addSubview(view)
        selectionView = view
        return view
    }
}

/// The text storage is in reading order, independent of the positions of the visible runs. The extra
/// newline between paragraphs and the space after a marker belong only to the plain-text clipboard.
struct MarkdownSelectionSource: Equatable {
    let passage: MarkdownPassage
    var layouts: [MarkdownTextLayout] = []
    var direction: LayoutDirection = .leftToRight
    var alignment: TextAlignment = .leading

    @MainActor func text() -> NSAttributedString {
        let result = NSMutableAttributedString()
        var afterItem = false
        let style = NSMutableParagraphStyle()
        let rtl = direction == .rightToLeft
        style.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
        switch alignment {
        case .leading: style.alignment = rtl ? .right : .left
        case .center: style.alignment = .center
        case .trailing: style.alignment = rtl ? .left : .right
        }
        for block in passage.blocks {
            let isItem = block.isListItem
            if result.length > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [.paragraphBreak: !(afterItem && isItem)]))
            }
            if case .listItem(let marker, _) = block.kind {
                result.append(NSAttributedString(string: marker))
                result.append(NSAttributedString(string: "\t", attributes: [.markerGap: true]))
            }
            for run in block.content.runs {
                let words = String(block.content[run.range].characters)
                let attributes: [NSAttributedString.Key: Any] = run.link.map { [.link: $0] } ?? [:]
                result.append(NSAttributedString(string: words, attributes: attributes))
            }
            afterItem = isItem
        }
        result.addAttributes([.paragraphStyle: style, .ligature: 0], range: NSRange(location: 0, length: result.length))
        return result
    }

    var linkRects: [CGRect] {
        guard passage.blocks.contains(where: { $0.content.runs.contains { $0.link != nil } }) else { return [] }
        return lines.flatMap { line in
            line.glyphs.compactMap { $0.link ? $0.rect : nil }
        }
    }
}

private extension MarkdownBlock {
    var isListItem: Bool {
        if case .listItem = kind { return true }
        return false
    }
}

private extension NSAttributedString.Key {
    static let paragraphBreak = Self("MarkdownParagraphBreak")
    static let markerGap = Self("MarkdownMarkerGap")
}

final class MarkdownSelectionView: NSTextView, NSTextViewDelegate {
    var openURL: OpenURLAction?
    var source: (() -> MarkdownSelectionSource?)?
    private(set) var laidOut: MarkdownSelectionSource?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        prepareSelection()
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        prepareSelection()
        return super.menu(for: event)
    }

    override func selectAll(_ sender: Any?) {
        prepareSelection()
        super.selectAll(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        nextResponder?.tryToPerform(#selector(cancelOperation(_:)), with: sender)
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        return true
    }

    func refresh(_ source: MarkdownSelectionSource) {
        guard let old = laidOut, old != source, let storage = textStorage else { return }
        let selection = selectedRange()
        let previous = storage.string
        if selection.length == 0 {
            storage.setAttributedString(NSAttributedString())
            laidOut = nil
            return
        }
        install(source)
        if string.utf8.starts(with: previous.utf8) {
            setSelectedRange(selection)
        } else {
            setSelectedRange(NSRange(location: 0, length: 0))
        }
    }

    private func prepareSelection() {
        guard let source = source?(), source != laidOut else { return }
        if laidOut == nil { install(source) } else { refresh(source) }
    }

    private func install(_ source: MarkdownSelectionSource) {
        guard let storage = textStorage, let manager = layoutManager else { return }
        let lines = source.lines
        if !lines.isEmpty {
            manager.typesetter = MarkdownTypesetter(lines: lines)
        }
        storage.setAttributedString(source.text())
        laidOut = source
    }

    /// Only highlight the selection. The SwiftUI text below this view still draws every glyph, link and quote bar.
    override func draw(_ dirtyRect: NSRect) {
        guard selectedRange().length > 0, let layoutManager, let textContainer else { return }
        let range = layoutManager.glyphRange(forBoundingRect: dirtyRect, in: textContainer)
        layoutManager.drawBackground(forGlyphRange: range, at: textContainerOrigin)
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage, types.contains(.string) else { return false }
        let text = storage.attributedSubstring(from: range)
        board.clearContents()
        return board.setString(Self.plainText(text), forType: .string)
    }

    static func plainText(_ text: NSAttributedString) -> String {
        let copied = NSMutableString(string: text.string)
        let bounds = NSRange(location: 0, length: text.length)
        text.enumerateAttributes(in: bounds, options: .reverse) { attributes, range, _ in
            if attributes[.paragraphBreak] as? Bool == true {
                copied.replaceCharacters(in: range, with: "\n\n")
            } else if attributes[.markerGap] != nil {
                copied.replaceCharacters(in: range, with: " ")
            }
        }
        return copied as String
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL, let openURL else { return false }
        openURL(url)
        return true
    }
}
#endif
