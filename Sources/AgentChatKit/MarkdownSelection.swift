#if os(macOS)
import AppKit
import SwiftUI

extension EnvironmentValues {
    @Entry var markdownUsesBubbleMenu = false
}

/// SwiftUI has already shaped the words, chosen a font for each run and wrapped the lines. Use its actual
/// coordinates for the native selection instead of asking TextKit to guess the same typography a second time.
struct MarkdownTextLayout: Equatable {
    let origin: CGPoint
    let layout: Text.Layout
}

struct MarkdownSelectionOverlay: NSViewRepresentable {
    let passage: MarkdownPassage
    let layouts: [MarkdownTextLayout]
    let highlight: MarkdownHighlight
    @Environment(\.openURL) private var openURL
    @Environment(\.layoutDirection) private var direction
    @Environment(\.multilineTextAlignment) private var alignment
    @Environment(\.markdownUsesBubbleMenu) private var usesBubbleMenu

    func makeNSView(context: Context) -> MarkdownSelectionSurface {
        MarkdownSelectionSurface(frame: .zero)
    }

    func updateNSView(_ view: MarkdownSelectionSurface, context: Context) {
        view.openURL = openURL
        view.highlight = highlight
        view.usesBubbleMenu = usesBubbleMenu
        view.update(MarkdownSelectionSource(
            passage: passage, layouts: layouts, direction: direction, alignment: alignment
        ))
    }
}

/// A separate background avoids tinting the visible glyphs, quote bars and links. AppKit can
/// repaint the selection without invalidating the SwiftUI text layout on every drag event.
@MainActor final class MarkdownHighlight {
    weak var view: MarkdownHighlightView?
    weak var selection: MarkdownSelectionView?
}

struct MarkdownHighlightLayer: NSViewRepresentable {
    let highlight: MarkdownHighlight

    func makeNSView(context: Context) -> MarkdownHighlightView {
        let view = MarkdownHighlightView(frame: .zero)
        view.highlight = highlight
        highlight.view = view
        return view
    }

    func updateNSView(_ view: MarkdownHighlightView, context: Context) {}
}

final class MarkdownHighlightView: NSView {
    weak var highlight: MarkdownHighlight?
    override var isFlipped: Bool { true }
    private var emphasized = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self)
        guard let window else { return }
        // AppKit updates the window after a first-responder change, including when focus
        // moves to a non-text control. Only repaint if the selection's emphasis changed.
        for name in [NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(updateFocus), name: name, object: window)
        }
        updateFocus()
    }

    @objc private func updateFocus() {
        let active = window?.isKeyWindow == true && window?.firstResponder === highlight?.selection
        guard active != emphasized else { return }
        emphasized = active
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let selection = highlight?.selection, selection.selectedRange().length > 0,
              let manager = selection.layoutManager, let container = selection.textContainer else { return }
        let range = manager.glyphRange(forCharacterRange: selection.selectedRange(), actualCharacterRange: nil)
        let color = emphasized ? NSColor.selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor
        color.setFill()
        manager.enumerateEnclosingRects(
            forGlyphRange: range, withinSelectedGlyphRange: range, in: container
        ) { rect, _ in
            if dirtyRect.intersects(rect) { rect.fill() }
        }
    }
}

/// Keep the plain surface cheap while a message is streaming. The text system is made on first use.
final class MarkdownSelectionSurface: NSView {
    var usesBubbleMenu = false
    private(set) var source: MarkdownSelectionSource?
    var openURL: OpenURLAction?
    private(set) var selectionView: MarkdownSelectionView?
    weak var highlight: MarkdownHighlight?

    func update(_ source: MarkdownSelectionSource) {
        self.source = source
        selectionView?.openURL = openURL
        selectionView?.refresh(source)
        window?.invalidateCursorRects(for: self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Let the enclosing SwiftUI bubble handle its own context menu, even after a text view
    // has been installed. Other Markdown hosts retain the standard AppKit text menu.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if usesBubbleMenu, let event = NSApp.currentEvent,
           event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            return nil
        }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        let view = makeSelectionView()
        if let previous = window?.firstResponder as? MarkdownSelectionView, previous !== view {
            previous.setSelectedRange(NSRange(location: previous.selectedRange().location, length: 0))
        }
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
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.heightTracksTextView = true
        // NSTextView otherwise fits its initial empty storage to a single line, even when the
        // containing passage is hundreds of lines tall. Size it after configuring the text container.
        view.frame = bounds
        view.delegate = view
        view.autoresizingMask = [.width, .height]
        view.source = { [weak self] in self?.source }
        view.openURL = openURL
        view.highlight = highlight
        highlight?.selection = view
        addSubview(view)
        view.frame = bounds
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

    @MainActor func text() -> NSMutableAttributedString {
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
    weak var highlight: MarkdownHighlight?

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

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1b}" {
            nextResponder?.keyDown(with: event)
        } else {
            super.keyDown(with: event)
        }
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
        // Layout preferences can briefly be incomplete during an edit. A typesetter from an
        // earlier message must never index the new text, even for the first layout pass.
        manager.typesetter = lines.isEmpty ? NSTypesetter.sharedSystemTypesetter : MarkdownTypesetter(lines: lines)
        let text = source.text()
        if lines.isEmpty {
            text.addAttribute(
                .font, value: NSFont.systemFont(ofSize: NSFont.systemFontSize), range: NSRange(location: 0, length: text.length)
            )
        }
        storage.setAttributedString(text)
        if let superview { frame = superview.bounds }
        if let textContainer { manager.ensureLayout(for: textContainer) }
        laidOut = source
    }

    // SwiftUI draws the words. Only the background view paints the selection.
    override func draw(_ dirtyRect: NSRect) {}

    func textViewDidChangeSelection(_ notification: Notification) {
        highlight?.view?.needsDisplay = true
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
