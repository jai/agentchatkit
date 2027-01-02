import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Where one link of a Text was drawn, in the coordinates of the view that holds the Text.
struct MarkdownLinkBox: Equatable {
    let rect: CGRect
    let url: URL

    /// A finger is wider than a line of small text.
    static let outset = CGSize(width: 2, height: 4)

    /// Each link of `content` by its characters, counted in UTF-16 as `Text.Layout` counts them.
    static func links(in content: AttributedString) -> [(range: Range<Int>, url: URL)] {
        var links: [(range: Range<Int>, url: URL)] = []
        var position = 0
        for run in content.runs {
            let end = position + String(content[run.range].characters).utf16.count
            if let url = run.link { links.append((position ..< end, url)) }
            position = end
        }
        return links
    }

    /// The link's box under a point, with room for a finger around each box.
    static func box(at point: CGPoint, in boxes: [Self]) -> Self? {
        boxes.first { $0.rect.insetBy(dx: -outset.width, dy: -outset.height).contains(point) }
    }

    /// The link under a point, with room for a finger around each box.
    static func link(at point: CGPoint, in boxes: [Self]) -> URL? {
        box(at: point, in: boxes)?.url
    }
}

/// One opening per tap. The layer over a link and SwiftUI's own link in the Text under it could both open the same
/// address for one tap; today SwiftUI's stops at the layer, but that is its private behaviour. A second opening of the
/// same address within half a second is dropped.
@MainActor final class MarkdownLinkOnce {
    static let window: TimeInterval = 0.5
    private var last: (url: URL, at: Date)?

    func shouldOpen(_ url: URL, at now: Date = .now) -> Bool {
        if let last, last.url == url, now.timeIntervalSince(last.at) < Self.window {
            return false
        }
        last = (url, now)
        return true
    }
}

extension Text.Layout {
    /// The box of each link's glyphs, line by line, offset by where SwiftUI placed the Text. `content` is what the Text
    /// draws; its runs say which characters are a link.
    func linkBoxes(for content: AttributedString, at origin: CGPoint) -> [MarkdownLinkBox] {
        let links = MarkdownLinkBox.links(in: content)
        guard !links.isEmpty, let first = lazy.flatMap({ $0.lazy.flatMap(\.characterIndices) }).min() else { return [] }
        var boxes: [MarkdownLinkBox] = []
        /// Which link the last box is: two links to one address, with words between them, keep two boxes.
        var lastLink: Int?
        for line in self {
            for run in line {
                for slice in run {
                    guard let index = slice.characterIndices.first else { continue }
                    let offset = first.distance(to: index)
                    guard let index = links.firstIndex(where: { $0.range.contains(offset) }) else { continue }
                    let url = links[index].url
                    let rect = slice.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    // One box per link per line: the glyphs of a word run together.
                    if let last = boxes.last, lastLink == index, abs(last.rect.midY - rect.midY) < 1 {
                        boxes[boxes.count - 1] = MarkdownLinkBox(rect: last.rect.union(rect), url: url)
                    } else {
                        boxes.append(MarkdownLinkBox(rect: rect, url: url))
                    }
                    lastLink = index
                }
            }
        }
        return boxes
    }
}

#if os(iOS)
extension View {
    /// A tap on a link in selectable text opens it (jai/prhub#218). iPadOS lets the text selection take the tap before
    /// SwiftUI opens the link on some screens (an iPad Pro 13-inch, in every layout tried), so the tap did nothing. A
    /// layer over just the links' glyphs opens them through the environment's `openURL`. Everywhere else the touch
    /// goes to the text as before: a long press beside a link selects. A press held on a link shows the link's menu
    /// (Open Link, Copy Link, Share…), as a link in a UITextView does; SwiftUI's hit testing stops at the layer, so
    /// selection starts from the words around a link. The layer is hidden from accessibility: VoiceOver keeps the
    /// Text's own links and their rotor.
    @ViewBuilder func markdownLinkTaps(_ content: AttributedString, isOn: Bool) -> some View {
        if isOn, content.runs.contains(where: { $0.link != nil }) {
            modifier(MarkdownLinkTaps(content: content))
        } else {
            self
        }
    }
}

private struct MarkdownLinkTaps: ViewModifier {
    let content: AttributedString
    @Environment(\.openURL) private var openURL
    @State private var once = MarkdownLinkOnce()

    func body(content text: Content) -> some View {
        let open = OpenURLAction { [openURL, once] url in
            if once.shouldOpen(url) {
                openURL(url)
            }
            return .handled
        }
        text
            .environment(\.openURL, open)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    MarkdownLinkTapLayer(
                        boxes: layouts.flatMap { $0.layout.linkBoxes(for: content, at: proxy[$0.origin]) },
                        openURL: open
                    )
                }
                .accessibilityHidden(true)
            }
    }
}

struct MarkdownLinkTapLayer: UIViewRepresentable {
    let boxes: [MarkdownLinkBox]
    let openURL: OpenURLAction

    func makeUIView(context: Context) -> MarkdownLinkTapView {
        MarkdownLinkTapView(frame: .zero)
    }

    func updateUIView(_ view: MarkdownLinkTapView, context: Context) {
        view.boxes = boxes
        view.openURL = openURL
    }
}

/// Takes a touch only on a link's glyphs, a little outset for a finger; elsewhere the text under it gets the touch.
final class MarkdownLinkTapView: UIView, UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate {
    var boxes: [MarkdownLinkBox] = []
    var openURL: OpenURLAction?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        // A press held on a link is its menu: the link doesn't open when the finger lifts.
        let press = UILongPressGestureRecognizer()
        press.delegate = self
        tap.require(toFail: press)
        addGestureRecognizer(press)
        addGestureRecognizer(tap)
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func link(at point: CGPoint) -> URL? {
        box(at: point)?.url
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        link(at: point) != nil
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard tap.state == .ended, let url = link(at: tap.location(in: self)) else { return }
        openURL?(url)
    }

    // The press here only holds the tap back, and a page's scrolling starts from a link as from any word.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func box(at point: CGPoint) -> MarkdownLinkBox? {
        MarkdownLinkBox.box(at: point, in: boxes)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let box = box(at: location) else { return nil }
        let url = box.url
        return UIContextMenuConfiguration(identifier: NSValue(cgRect: box.rect), previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Open Link", image: UIImage(systemName: "safari")) { _ in self?.openURL?(url) },
                UIAction(title: "Copy Link", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.url = url
                },
                UIAction(title: "Share…", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    self?.share(url, from: box.rect)
                },
            ])
        }
    }

    /// The link's own words lift, as in a UITextView: the layer itself draws nothing.
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview(configuration)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview(configuration)
    }

    private func preview(_ configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let rect = (configuration.identifier as? NSValue)?.cgRectValue, let window else { return nil }
        let lifted = rect.insetBy(dx: -MarkdownLinkBox.outset.width, dy: -MarkdownLinkBox.outset.height)
        guard let words = window.resizableSnapshotView(
            from: convert(lifted, to: window), afterScreenUpdates: false, withCapInsets: .zero
        ) else { return nil }
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: words.bounds, cornerRadius: 4)
        return UITargetedPreview(
            view: words, parameters: parameters, target: UIPreviewTarget(container: self, center: CGPoint(
                x: lifted.midX, y: lifted.midY
            ))
        )
    }

    private func share(_ url: URL, from rect: CGRect) {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = self
        sheet.popoverPresentationController?.sourceRect = rect
        var responder: UIResponder? = self
        while let next = responder?.next, !(next is UIViewController) {
            responder = next
        }
        (responder?.next as? UIViewController)?.present(sheet, animated: true)
    }
}
#endif
