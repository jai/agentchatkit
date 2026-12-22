import AgentChatKit
import SwiftUI

/// Standalone selectable Markdown, as used by a host for comments and descriptions.
struct DemoMarkdownSelection: View {
    @State private var copied = ""
    @State private var opened = ""
    @State private var openCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MarkdownText("Prefix Bravo charlie delta echo foxtrot golf hotel india juliet kilo **omega**")
                // apple-lint: allow no-fixed-text-size: the UI fixture uses fixed glyph geometry to find selection handles
                .font(.system(size: 20, design: .monospaced))
                .frame(width: 250, alignment: .leading)
            TextField("Paste copied text", text: $copied)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("markdown-selection-paste")
            MarkdownText("[Open the review](https://example.test/review)")
                .environment(\.openURL, OpenURLAction { url in
                    openCount += 1
                    opened = "\(url.absoluteString) (\(openCount))"
                    return .handled
                })
            Text(opened).accessibilityIdentifier("markdown-selection-link-result")
            Spacer()
        }
        .padding()
        .navigationTitle("Markdown selection")
    }
}
