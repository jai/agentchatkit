import AgentChatKit
import SwiftUI

/// Standalone selectable Markdown, as used by a host for comments and descriptions.
struct DemoMarkdownSelection: View {
    @State private var copied = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            MarkdownText("Prefix Bravo charlie delta echo foxtrot golf hotel india juliet kilo **omega**")
                .font(.system(size: 20, design: .monospaced))
                .frame(width: 250, alignment: .leading)
            TextField("Paste copied text", text: $copied)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("markdown-selection-paste")
            Spacer()
        }
        .padding()
        .navigationTitle("Markdown selection")
    }
}
