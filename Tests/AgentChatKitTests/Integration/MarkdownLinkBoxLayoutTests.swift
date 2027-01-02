#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

/// Where SwiftUI drew each link, from the Text's own layout: what a tap on a link in selectable text is matched
/// against on iOS (jai/prhub#218).
@MainActor
struct MarkdownLinkBoxLayoutTests {
    private final class Capture {
        var boxes: [MarkdownLinkBox] = []
        var size = CGSize.zero
    }

    private struct Boxes: View {
        let capture: Capture
        let content: AttributedString
        let layouts: [Text.LayoutKey.AnchoredLayout]
        let proxy: GeometryProxy

        var body: some View {
            capture.boxes = layouts.flatMap { $0.layout.linkBoxes(for: content, at: proxy[$0.origin]) }
            capture.size = proxy.size
            return Color.clear
        }
    }

    private func boxes(_ markdown: String, width: CGFloat) throws -> Capture {
        let content = try #require(MarkdownBlocks.parse(markdown).first).content
        let capture = Capture()
        let view = Text(content)
            .font(.system(size: 14))
            .frame(width: width, alignment: .leading)
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { Boxes(capture: capture, content: content, layouts: layouts, proxy: $0) }
            }
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        return capture
    }

    @Test func issue218AEachLinkHasABoxWhereItIsDrawnAndThePlainWordsNone() throws {
        let capture = try boxes("Read [the guide](https://example.com/guide) first, then [more](https://example.com/more).",
                                width: 600)
        #expect(capture.boxes.map(\.url.path) == ["/guide", "/more"])
        let guide = try #require(capture.boxes.first)
        let more = try #require(capture.boxes.last)
        #expect(guide.rect.minX > 20, "after \"Read \"")
        #expect(more.rect.minX > guide.rect.maxX + 20, "after \" first, then \"")
        #expect(abs(guide.rect.midY - more.rect.midY) < 1, "one line")
        for box in capture.boxes {
            #expect(CGRect(origin: .zero, size: capture.size).contains(box.rect))
        }
    }

    @Test func issue218ATwoLinksToOneAddressKeepTheWordsBetweenThemUntappable() throws {
        let capture = try boxes("See [one](https://example.com/same) and [two](https://example.com/same) here.",
                                width: 600)
        #expect(capture.boxes.count == 2)
        let first = try #require(capture.boxes.first)
        let second = try #require(capture.boxes.last)
        #expect(second.rect.minX > first.rect.maxX + 15, "\" and \" is between them, in no box")
    }

    @Test func issue218AEmojiBeforeALinkMoveItsBoxAlongWithoutChangingIt() throws {
        let plain = try #require(boxes("Read [the guide](https://example.com/guide).", width: 600).boxes.first)
        for prefix in ["🧭 ", "👨‍👩‍👧 ", "🧭 👨‍👩‍👧 "] {
            let moved = try #require(boxes("\(prefix)Read [the guide](https://example.com/guide).", width: 600)
                .boxes.first)
            #expect(moved.rect.minX > plain.rect.minX + 10, "after \(prefix)")
            #expect(abs(moved.rect.width - plain.rect.width) < 1, "the same words, after \(prefix)")
        }
    }

    @Test func issue218AALinkThatWrapsHasABoxOnEachOfItsLines() throws {
        let capture = try boxes("See [a link long enough to wrap onto a second line](https://example.com/long).",
                                width: 160)
        #expect(capture.boxes.count >= 2)
        #expect(Set(capture.boxes.map(\.url.path)) == ["/long"])
        let lines = capture.boxes.map(\.rect.midY)
        #expect(Set(lines.map { Int($0.rounded()) }).count == capture.boxes.count, "one box per line")
        #expect(try boxes("No link in these words.", width: 160).boxes.isEmpty)
    }
}
#endif
