import AgentChatKit
import SwiftUI

/// A chat fixture with an active working line where `send` clears `focused`, verifying that pressing Return / Enter
/// keeps keyboard focus in `SessionComposer` so the user can immediately type a follow-up message.
struct DemoComposerReturnFocus: View {
    @State private var draft = ""
    @State private var messages: [ChatMessage] = [
        ChatMessage(id: "greeting", role: .theirs, text: "Ready for your questions."),
    ]
    @State private var sentCount = 0
    @State private var isSending = false
    @State private var isWorking = true
    @State private var clearsFocusOnSend: Bool
    @State private var readsEnd = true
    @FocusState private var focused: Bool

    init(clearsFocusOnSend: Bool = true) {
        _clearsFocusOnSend = State(initialValue: clearsFocusOnSend)
    }

    var body: some View {
        ChatView(
            messages: messages, sent: sentCount, readsEnd: $readsEnd, focus: $focused,
            extras: { _ in EmptyView() },
            header: {
                HStack(spacing: ChatSpace.md) {
                    Toggle("Clear focus on send", isOn: $clearsFocusOnSend)
                    Button("Dismiss focus") { focused = false }
                        .accessibilityIdentifier("composer-dismiss-focus")
                }
                .padding(.bottom, ChatSpace.xs)
            },
            footer: {
                if isWorking {
                    ChatWorkingLine(activity: "Reading the repo")
                }
            }
        ) {
            SessionComposer(
                draft: $draft, isSending: isSending, send: sendDraft,
                placeholder: "Ask a question", focused: $focused
            )
            .composerBar()
        }
        .navigationTitle("Return focus")
    }

    private func sendDraft() {
        let words = draft
        draft = ""
        if clearsFocusOnSend {
            focused = false
        }
        sentCount += 1
        messages.append(ChatMessage(id: "sent-\(sentCount)", role: .mine, text: words, ticks: .sent))
        isWorking = true
        isSending = true
        Task {
            try? await Task.sleep(for: .milliseconds(40))
            isSending = false
        }
    }
}
