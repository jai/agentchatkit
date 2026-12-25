#if os(macOS)
import AppKit
import SwiftUI

/// Keep SwiftUI in charge of layout, colour and VoiceOver. AppKit supplies a single selectable range over the
/// same words. It only lays them out when a reader starts selecting, including while a reply is streaming.
struct MarkdownSelectionOverlay: NSViewRepresentable {
    let passage: MarkdownPassage
    let headingFont: Font?
    let inset: CGFloat
    @Environment(\.chatTheme) private var theme
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fonts
    @Environment(\.lineSpacing) private var spacing
    @Environment(\.openURL) private var openURL

    func makeNSView(context: Context) -> MarkdownSelectionSurface {
        MarkdownSelectionSurface(frame: .zero)
    }

    func updateNSView(_ view: MarkdownSelectionSurface, context: Context) {
        view.openURL = openURL
        // Keep the current passage by value. Resolve the environment and build TextKit's attributes only
        // when a gesture or Select All asks for them. Streaming updates only replace this closure.
        view.source = { selectionSource() }
    }

    private func selectionSource() -> MarkdownSelectionSource {
        let body = font ?? .body
        let title = headingFont ?? theme.font(.headline)
        let subtitle = headingFont ?? theme.font(.subheadline).weight(.semibold)
        return MarkdownSelectionSource(
            passage: passage, inset: inset, spacing: spacing,
            body: body.resolve(in: fonts).ctFont as NSFont,
            title: title.resolve(in: fonts).ctFont as NSFont,
            subtitle: subtitle.resolve(in: fonts).ctFont as NSFont
        )
    }
}

/// A plain view has no text system or intrinsic text size. In particular SwiftUI can resize it as a
/// response grows without resizing an NSTextView, invalidating its layout or querying its text container.
final class MarkdownSelectionSurface: NSView {
    var source: (() -> MarkdownSelectionSource)?
    var openURL: OpenURLAction?
    private(set) var selectionView: MarkdownSelectionView?

    override func mouseDown(with event: NSEvent) {
        let view = makeSelectionView()
        window?.makeFirstResponder(view)
        view.mouseDown(with: event)
    }

    func makeSelectionView() -> MarkdownSelectionView {
        if let selectionView { return selectionView }
        let view = MarkdownSelectionView(frame: bounds)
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
        view.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.45)]
        view.delegate = view
        view.autoresizingMask = [.width, .height]
        view.source = { [weak self] in self?.source?() }
        view.openURL = openURL
        addSubview(view)
        selectionView = view
        return view
    }
}

/// TextKit's geometry mirrors the visible SwiftUI blocks. Paragraph spacing is a layout attribute. The extra
/// newline between paragraphs and the space after a list marker belong only to the plain-text clipboard.
struct MarkdownSelectionSource: Equatable {
    let passage: MarkdownPassage
    let inset: CGFloat
    let spacing: CGFloat
    let body: NSFont
    let title: NSFont
    let subtitle: NSFont

    @MainActor func layout() -> NSAttributedString {
        let result = NSMutableAttributedString()
        var afterItem = false
        for block in passage.blocks {
            let first = result.length == 0
            if !first {
                let sameList = afterItem && block.isListItem
                let separator = NSAttributedString(
                    string: "\n", attributes: [.paragraphBreak: !sameList, .font: body]
                )
                result.append(separator)
            }
            let paragraph = blockText(block, first: first)
            result.append(paragraph)
            afterItem = block.isListItem
        }
        return result
    }

    @MainActor private func blockText(_ block: MarkdownBlock, first: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.paragraphSpacing = ChatSpace.sm
        if first, inset > 0 {
            style.tailIndent = -inset
        }
        let words = NSMutableAttributedString()
        var font = body
        switch block.kind {
        case .heading(let level):
            font = level <= 2 ? title : subtitle
        case .quote:
            style.firstLineHeadIndent = MarkdownStyle.quoteInset
            style.headIndent = MarkdownStyle.quoteInset
        case .listItem(let marker, let depth):
            let digits = NSFont.monospacedDigitSystemFont(ofSize: body.pointSize, weight: .regular)
            let prefix = NSAttributedString(string: marker, attributes: [.font: digits])
            style.firstLineHeadIndent = CGFloat(depth - 1) * MarkdownStyle.indent
            style.headIndent = style.firstLineHeadIndent + prefix.size().width + MarkdownStyle.markerGap
            style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
            words.append(prefix)
            words.append(NSAttributedString(string: "\t", attributes: [.markerGap: true, .font: body]))
        default:
            break
        }
        for run in block.content.runs {
            let string = String(block.content[run.range].characters)
            var attributes: [NSAttributedString.Key: Any] = [.font: inlineFont(font, intent: run.inlinePresentationIntent)]
            if let url = run.link {
                attributes[.link] = url
            }
            words.append(NSAttributedString(string: string, attributes: attributes))
        }
        words.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: words.length))
        return words
    }

    @MainActor private func inlineFont(_ font: NSFont, intent: InlinePresentationIntent?) -> NSFont {
        guard let intent else { return font }
        var resolved = intent.contains(.code) ? NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular) : font
        if intent.contains(.stronglyEmphasized) {
            resolved = NSFontManager.shared.convert(resolved, toHaveTrait: .boldFontMask)
        }
        if intent.contains(.emphasized) {
            resolved = NSFontManager.shared.convert(resolved, toHaveTrait: .italicFontMask)
        }
        return resolved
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
    private var laidOut: MarkdownSelectionSource?

    override func mouseDown(with event: NSEvent) {
        prepareSelection()
        super.mouseDown(with: event)
    }

    override func selectAll(_ sender: Any?) {
        prepareSelection()
        super.selectAll(sender)
    }

    private func prepareSelection() {
        guard let source = source?(), source != laidOut, let storage = textStorage else { return }
        let selection = selectedRange()
        storage.setAttributedString(source.layout())
        if NSMaxRange(selection) <= storage.length {
            setSelectedRange(selection)
        }
        laidOut = source
    }

    /// Only highlight the selection. The SwiftUI text below this view still draws every glyph, link and quote bar.
    override func draw(_ dirtyRect: NSRect) {
        guard selectedRange().length > 0, let layoutManager, let textContainer else { return }
        let range = layoutManager.glyphRange(forBoundingRect: dirtyRect, in: textContainer)
        layoutManager.drawBackground(forGlyphRange: range, at: textContainerOrigin)
    }

    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { return }
        let text = storage.attributedSubstring(from: range)
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(Self.plainText(text), forType: .string)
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
