import AgentChatKit
import SwiftUI

struct DemoAdoptionFixtures: View {
    let fixture: String

    var body: some View {
        NavigationStack {
            switch fixture {
            case let name where name.hasPrefix("live-"): DemoLiveControlsFixture(fixture: name)
            case "threads": DemoThreadList()
            case "host-threads": DemoHostThreadList()
            case "host-routes": DemoHostThreadList(usesValueNavigation: true)
            case "row": DemoThreadRows()
            case "queue": DemoQueueScreen()
            case "queue-compact": DemoQueueScreen(compact: true)
            case "delivery": DemoDeliveryScreen()
            case "question": DemoQuestionScreen()
            case "question-host-controls": DemoHostControls { DemoQuestionScreen() }
            case "queue-host-controls": DemoHostControls { DemoQueueScreen() }
            case "question-styled": DemoStyledQuestion()
            case "screenshots": DemoScreenshotsScreen()
            case "screenshots-local": DemoScreenshotsScreen(sharesViewer: false)
            case "screenshots-conversation": DemoScreenshotConversation()
            case "message-content": DemoMessageContent()
            #if os(macOS)
            case "reply-menu": DemoReplySummary(isOn: true, hasParagraphs: true)
            case "markdown-hover":
                let image = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
                MarkdownText("""
                A heading and some **bold** words.

                A second paragraph with `code`.

                ![Picture](data:image/png;base64,\(image))
                """)
                .font(.system(size: 12))
                .lineSpacing(3)
                .frame(width: 240)
                .accessibilityIdentifier("markdown-hover")
            case "markdown-partial":
                MarkdownText("""
                A short introduction.

                begin begin

                A paragraph with **bold**, `code` and 🧭.

                finish finish
                """)
                .font(.system(size: 12))
                .lineSpacing(3)
                .frame(width: 320)
            case "markdown-description":
                ScrollView {
                    MarkdownText((1...300).map { "Paragraph \($0) has **bold** words." }.joined(separator: "\n\n"))
                        .frame(width: 380)
                }
                .frame(width: 380, height: 320)
                .accessibilityIdentifier("markdown-description")
            #endif
            case "markdown-selection":
                MarkdownText("""
                The first paragraph has **bold** words.

                A second paragraph has `code`.

                - One item
                - Another item
                """)
                .padding()
            case "markdown-links": DemoMarkdownLinks()
            case "reply-summary": DemoReplySummary(isOn: true)
            case "reply-summary-off": DemoReplySummary(isOn: false)
            case "composer-paste": DemoComposerPaste()
            case "composer-return-focus": DemoComposerReturnFocus()
            case "composer-return-focus-keep": DemoComposerReturnFocus(clearsFocusOnSend: false)
            case "composer-send-now": DemoComposerSendNow()
            case "composer-sending": DemoComposerSendNow(draft: "One more thing", isSending: true)
            case "composer-stop": DemoComposerStop(mode: .interactive)
            case "composer-stop-pending": DemoComposerStop(mode: .pending)
            case "composer-stop-omitted": DemoComposerStop(mode: .omitted)
            case "model-picker": DemoModelPickerScreen(mode: .full)
            case "model-picker-single-effort": DemoModelPickerScreen(mode: .singleEffort)
            case "model-picker-locked": DemoModelPickerScreen(mode: .locked)
            case "model-picker-omitted": DemoModelPickerScreen(mode: .omitted)
            case "video": DemoVideoScreen()
            default: ContentUnavailableView("Unknown fixture", systemImage: "questionmark")
            }
        }
        .dynamicTypeSize(DemoAdoptionSettings.large ? .accessibility2 : .large)
    }
}

private struct DemoThreadRows: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ChatSpace.lg) {
                row("context", context: "Context · host typography")
                Divider()
                row("fallback", context: nil)
            }
            .padding(ChatSpace.md)
        }
        .navigationTitle("Thread row")
    }

    private func row(_ id: String, context: String?) -> some View {
        ChatThreadRow(title: "Object title", context: context,
                      about: "Body text uses the host’s leading.\nThis second line makes line spacing visible.",
                      identifiers: DemoAdoptionSettings.rowIDs(id)) {
            Text("◈").accessibilityLabel("Host title mark")
        } accessory: {
            Text("Waiting").accessibilityIdentifier("slot-status-\(id)")
        } chips: {
            Text("Host chip").accessibilityIdentifier("slot-chip-\(id)")
        }
    }
}

/// A host's own action buttons through its theme: borderless, and "Reply…" with a reply arrow (jai/agentchatkit#18).
struct DemoHostControls<Content: View>: View {
    @Environment(\.chatTheme) private var theme
    @ViewBuilder let content: Content

    var body: some View {
        var host = theme
        host.controls.style = .borderless
        host.controls.replyLabel = "Reply…"
        host.symbols.reply = "arrowshape.turn.up.left"
        return content.chatTheme(host)
    }
}
