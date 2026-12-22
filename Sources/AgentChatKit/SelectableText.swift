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
            words, font: baseFont, fontContext: fontContext, color: color, lineSpacing: spacing, alignment: textAlignment
        )
        let baseline = content.length > 0
            ? (content.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.ascender ?? 0 : 0
        NativeSelectableText(content: content, openURL: openURL)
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
    #endif
}

#if os(iOS)
struct NativeSelectableText: UIViewRepresentable {
    let content: NSAttributedString
    let openURL: OpenURLAction

    final class Coordinator: NSObject, UITextViewDelegate {
        var appliedContent: NSAttributedString?
        var openURL: OpenURLAction

        init(openURL: OpenURLAction) {
            self.openURL = openURL
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case let .link(url) = textItem.content else { return defaultAction }
            return UIAction(title: defaultAction.title, image: defaultAction.image) { [weak self] _ in
                self?.openURL(url)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(openURL: openURL)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        let accent = UIColor(Color.accentColor)
        view.tintColor = accent
        view.linkTextAttributes = [.foregroundColor: accent]
        view.clipsToBounds = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.openURL = openURL
        let sameWords = (view.text ?? "").utf16.elementsEqual(content.string.utf16)
        // Compare the last input as TextKit can substitute fonts or normalize attributes in the actual view.
        guard context.coordinator.appliedContent != content || !sameWords else { return }
        context.coordinator.appliedContent = content
        if sameWords {
            // Restyling should never reset the user's selection while the words have stayed the same.
            view.textStorage.beginEditing()
            content.enumerateAttributes(in: NSRange(location: 0, length: content.length)) { attributes, range, _ in
                view.textStorage.setAttributes(attributes, range: range)
            }
            // apple-lint: allow raw-keyboard-dismissal: balances NSTextStorage.beginEditing to batch attribute changes
            view.textStorage.endEditing()
        } else {
            view.attributedText = content
        }
        view.invalidateIntrinsicContentSize()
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

    /// SwiftUI's Markdown attributes are semantic; resolve them against the host's actual font and colour for TextKit.
    static func attributedContent(
        _ words: AttributedString, font: Font, fontContext: Font.Context, color: Color, lineSpacing: CGFloat,
        alignment: NSTextAlignment
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineSpacing = lineSpacing
        let content = NSMutableAttributedString()
        for run in words.runs {
            let part = AttributedString(words[run.range])
            let intents = run.inlinePresentationIntent ?? []
            var runFont = part.swiftUI.font ?? font
            if intents.contains(.code) { runFont = runFont.monospaced() }
            if intents.contains(.stronglyEmphasized) { runFont = runFont.weight(.bold) }
            if intents.contains(.emphasized) { runFont = runFont.italic() }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: runFont.resolve(in: fontContext).ctFont as UIFont,
                .foregroundColor: UIColor(part.swiftUI.foregroundColor ?? color),
                .paragraphStyle: style,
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
#endif
