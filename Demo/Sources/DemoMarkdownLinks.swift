import AgentChatKit
import SwiftUI

/// Selectable Markdown with a link in each kind of text, opened through the host's `openURL`, which counts each
/// opening: a tap must open a link once (jai/prhub#218).
struct DemoMarkdownLinks: View {
    @State private var opened: [URL] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ChatSpace.lg) {
                // Room above and below, so the page can scroll with its links still on screen.
                Color.clear.frame(height: 100)
                MarkdownText("""
                [The guide](https://example.com/guide) says to read first, then keep reading these plain words.

                ## [A heading link](https://example.com/heading) and its words

                - [An item link](https://example.com/item) and its words

                > [A quote link that runs on long enough to wrap](https://example.com/quote) and more words.
                """)
                // A column as narrow as a phone's, so the long link wraps on any screen.
                .frame(maxWidth: 320, alignment: .leading)
                // A chat bubble's words don't select on the phone: a long press on its link is the bubble's menu.
                SessionBubble(
                    title: nil, text: "An answer with [a bubble link](https://example.com/bubble).", date: nil,
                    isMine: false
                )
                Text("Opened \(opened.count): \(opened.last?.absoluteString ?? "none")")
                    .accessibilityIdentifier("markdown-links-opened")
                Color.clear.frame(height: 1600)
            }
            .padding()
        }
        .environment(\.openURL, OpenURLAction { url in
            opened.append(url)
            return .handled
        })
    }
}
