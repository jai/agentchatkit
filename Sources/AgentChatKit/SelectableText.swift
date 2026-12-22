import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Read-only text that supports native selection within a run of words, including across wrapped lines on iOS.
/// Supply a colour for text drawn in a host's custom foreground style, and use the usual font and layout modifiers.
public struct SelectableText: View {
    private let words: AttributedString
    private let color: Color
    private let lineSpacing: CGFloat?
    @Environment(\.lineSpacing) private var inheritedLineSpacing
    #if os(iOS)
    @Environment(\.font) private var font
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.multilineTextAlignment) private var alignment
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.lineLimit) private var lineLimit
    @Environment(\.truncationMode) private var truncationMode
    @Environment(\.openURL) private var openURL
    #endif

    public init(_ words: String, color: Color = .primary, lineSpacing: CGFloat? = nil) {
        self.init(AttributedString(words), color: color, lineSpacing: lineSpacing)
    }

    public init(_ words: AttributedString, color: Color = .primary, lineSpacing: CGFloat? = nil) {
        self.words = words
        self.color = color
        self.lineSpacing = lineSpacing
    }

    public var body: some View {
        let spacing = lineSpacing ?? inheritedLineSpacing
        #if os(iOS)
        let baseFont = font ?? .body
        let content = NativeSelectableText.attributedContent(
            words, style: .init(font: baseFont, fontContext: fontContext, color: color, lineSpacing: spacing, alignment: textAlignment)
        )
        let baseline = content.length > 0
            ? (content.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.ascender ?? 0 : 0
        NativeSelectableText(content: content, maximumLines: lineLimit ?? 0, lineBreakMode: lineBreakMode, openURL: openURL)
            .alignmentGuide(.firstTextBaseline) { _ in baseline }
        #else
        Text(words)
            .foregroundStyle(color)
            .lineSpacing(spacing)
            .textSelection(.enabled)
        #endif
    }

    #if os(iOS)
    private var textAlignment: NSTextAlignment {
        switch alignment {
        case .center: .center
        case .leading: layoutDirection == .rightToLeft ? .right : .left
        case .trailing: layoutDirection == .rightToLeft ? .left : .right
        @unknown default: .natural
        }
    }

    private var lineBreakMode: NSLineBreakMode {
        guard lineLimit != nil else { return .byWordWrapping }
        return switch truncationMode {
        case .head: .byTruncatingHead
        case .middle: .byTruncatingMiddle
        case .tail: .byTruncatingTail
        @unknown default: .byTruncatingTail
        }
    }
    #endif
}

#if os(iOS)
struct NativeSelectableText: UIViewRepresentable {
    let content: NSAttributedString
    let maximumLines: Int
    let lineBreakMode: NSLineBreakMode
    let openURL: OpenURLAction

    final class Coordinator: NSObject, UITextViewDelegate {
        var appliedContent: NSAttributedString?
        var openURL: OpenURLAction

        init(openURL: OpenURLAction) {
            self.openURL = openURL
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case let .link(url) = textItem.content else { return defaultAction }
            return openLink(url, title: defaultAction.title, image: defaultAction.image)
        }

        func textView(
            _ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu
        ) -> UITextItem.MenuConfiguration? {
            guard case let .link(url) = textItem.content else { return UITextItem.MenuConfiguration(menu: defaultMenu) }
            // UIKit's generated link preview/menu would open the URL outside the host's OpenURLAction.
            let copy = UIAction(title: "Copy Link", image: UIImage(systemName: "doc.on.doc")) { _ in
                Pasteboard.copy(url.absoluteString)
            }
            let menu = UIMenu(children: [openLink(url, title: "Open Link", image: UIImage(systemName: "arrow.up.right")), copy])
            return UITextItem.MenuConfiguration(preview: nil, menu: menu)
        }

        private func openLink(_ url: URL, title: String, image: UIImage?) -> UIAction {
            UIAction(title: title, image: image) { [weak self] _ in self?.openURL(url) }
        }

        func updateContent(_ content: NSAttributedString, in view: UITextView) {
            let sameWords = (view.text ?? "").utf16.elementsEqual(content.string.utf16)
            // Compare the last input as TextKit can substitute fonts or normalize attributes in the actual view.
            guard appliedContent != content || !sameWords else { return }
            appliedContent = content
            if sameWords {
                // Restyling should never reset the user's selection while the words have stayed the same.
                let selection = view.selectedRange
                view.textStorage.beginEditing()
                content.enumerateAttributes(in: NSRange(location: 0, length: content.length)) { attributes, range, _ in
                    view.textStorage.setAttributes(attributes, range: range)
                }
                // apple-lint: allow raw-keyboard-dismissal: balances NSTextStorage.beginEditing to batch attribute changes
                view.textStorage.endEditing()
                if view.selectedRange != selection { view.selectedRange = selection }
            } else {
                view.attributedText = content
            }
            view.invalidateIntrinsicContentSize()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(openURL: openURL)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = TintedTextView()
        view.delegate = context.coordinator
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.linkTextAttributes = [.foregroundColor: view.tintColor ?? UIColor.link]
        view.clipsToBounds = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.openURL = openURL
        if view.textContainer.maximumNumberOfLines != maximumLines || view.textContainer.lineBreakMode != lineBreakMode {
            view.textContainer.maximumNumberOfLines = maximumLines
            view.textContainer.lineBreakMode = lineBreakMode
            view.invalidateIntrinsicContentSize()
        }
        context.coordinator.updateContent(content, in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context _: Context) -> CGSize? {
        guard content.length > 0 else { return .zero }
        let natural = content.boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        )
        let width = min(proposal.width ?? ceil(natural.width), ceil(natural.width))
        guard width > 0 else { return .zero }
        let measured = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(measured.height))
    }

    struct Style {
        let font: Font
        let fontContext: Font.Context
        let color: Color
        let lineSpacing: CGFloat
        let alignment: NSTextAlignment
    }

    /// SwiftUI's Markdown attributes are semantic; resolve them against the host's actual font and colour for TextKit.
    static func attributedContent(_ words: AttributedString, style: Style) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = style.alignment
        paragraphStyle.lineSpacing = style.lineSpacing
        let content = NSMutableAttributedString()
        for run in words.runs {
            let part = AttributedString(words[run.range])
            let intents = run.inlinePresentationIntent ?? []
            var runFont = part.swiftUI.font ?? style.font
            if intents.contains(.code) { runFont = runFont.monospaced() }
            if intents.contains(.stronglyEmphasized) { runFont = runFont.weight(.bold) }
            if intents.contains(.emphasized) { runFont = runFont.italic() }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: runFont.resolve(in: style.fontContext).ctFont as UIFont,
                .foregroundColor: UIColor(part.swiftUI.foregroundColor ?? style.color),
                .paragraphStyle: paragraphStyle,
            ]
            if let background = part.swiftUI.backgroundColor { attributes[.backgroundColor] = UIColor(background) }
            if intents.contains(.strikethrough) || part.swiftUI.strikethroughStyle != nil {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if part.swiftUI.underlineStyle != nil { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            content.append(NSAttributedString(string: String(part.characters), attributes: attributes))
        }
        return content
    }
}

/// Let native selection handles and links follow the host's inherited UIKit tint, including changes at runtime.
private final class TintedTextView: UITextView {
    override func tintColorDidChange() {
        super.tintColorDidChange()
        linkTextAttributes = [.foregroundColor: tintColor ?? UIColor.link]
    }
}
#endif
