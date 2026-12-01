import AgentChatKit
import SwiftUI

/// Deterministic fixture for the unified trailing Stop / Send action slot in `SessionComposer`:
/// - `interactive`: starts working with an empty draft (Stop shown); typing switches the exact same slot to Send;
///   tapping Stop invokes the stop action, transitions to idle, and returns the slot to disabled Send.
/// - `pending`: stays working in host-managed `isStopping: true` state to verify the spinner and repeat-tap debounce.
/// - `omitted`: passes `stop: nil` while working to verify hosts that do not opt in see zero change.
struct DemoComposerStop: View {
    enum Mode {
        case interactive
        case pending
        case omitted
    }

    @Environment(\.chatTheme) private var theme
    let mode: Mode
    @State private var draft = ""
    @State private var attachments = ComposerAttachments()
    @State private var isWorking = true
    @State private var isStopping: Bool
    @State private var stopCalls = 0
    @State private var sentCount = 0
    @State private var messages: [ChatMessage] = [
        ChatMessage(
            id: "u-1", role: .mine,
            text: "Can you inspect the deployment logs and summarize what failed?",
            date: .now.addingTimeInterval(-90), ticks: .delivered
        ),
        ChatMessage(
            id: "a-1", role: .theirs,
            text: "Checking the latest build output and verifying the configuration changes now.",
            date: .now.addingTimeInterval(-60)
        ),
    ]
    @State private var readsEnd = true
    @FocusState private var focused: Bool

    init(mode: Mode = .interactive) {
        self.mode = mode
        _isStopping = State(initialValue: mode == .pending)
    }

    private var composerStop: ComposerStop? {
        switch mode {
        case .omitted:
            nil
        case .interactive, .pending:
            ComposerStop(isWorking: isWorking, isStopping: isStopping, action: handleStop)
        }
    }

    var body: some View {
        ChatView(
            messages: messages, sent: sentCount, readsEnd: $readsEnd, focus: $focused,
            extras: { _ in EmptyView() },
            header: {
                HStack(spacing: ChatSpace.md) {
                    Toggle("Working", isOn: $isWorking)
                    Text("Stop calls: \(stopCalls)")
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.inkQuiet)
                        .accessibilityIdentifier("fixture-notice")
                }
                .padding(.bottom, ChatSpace.xs)
            },
            footer: {
                if isWorking {
                    ChatWorkingLine(activity: isStopping ? "Stopping…" : "Inspecting logs…")
                }
            },
            composer: {
                SessionComposer(
                    draft: $draft, isSending: false, send: sendDraft,
                    placeholder: "Reply to this thread", focused: $focused,
                    attachments: attachments,
                    stop: composerStop
                )
                .composerBar()
            }
        )
        .background(theme.groundPage)
        .navigationTitle("Composer stop")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func handleStop() {
        stopCalls += 1
        if mode == .interactive {
            isWorking = false
            isStopping = false
        }
    }

    private func sendDraft() {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else {
            return
        }
        draft = ""
        sentCount += 1
        messages.append(ChatMessage(id: "sent-\(sentCount)", role: .mine, text: words, date: .now, ticks: .sent))
    }
}
