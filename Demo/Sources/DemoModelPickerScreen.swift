import AgentChatKit
import SwiftUI

/// Deterministic composer fixture for the harness-driven Model & Reasoning picker: full multi-model switching with
/// effort clamping, single-effort reasoning hiding, locked single-model badge, and omitted/empty state.
struct DemoModelPickerScreen: View {
    enum Mode {
        case full
        case singleEffort
        case locked
        case omitted
    }

    @Environment(\.chatTheme) private var theme
    let mode: Mode
    @State private var options: ModelReasoning
    @State private var draft = ""
    @State private var readsEnd = true
    @State private var messages: [ChatMessage]
    @State private var sentCount = 0
    @FocusState private var focused: Bool

    init(mode: Mode = .full) {
        self.mode = mode
        _options = State(initialValue: Self.initialOptions(for: mode))
        _messages = State(initialValue: [
            ChatMessage(
                id: "q-1", role: .mine,
                text: "Does this change retry timed-out requests or fail immediately?",
                date: .now.addingTimeInterval(-120), ticks: .delivered
            ),
            ChatMessage(
                id: "a-1", role: .theirs,
                text: """
                It retries **idempotent GET requests** up to twice with exponential backoff, and fails immediately on non-idempotent writes.

                Switch the model or reasoning level below to trade off speed and depth for your next question.
                """,
                date: .now.addingTimeInterval(-95),
                footnote: Self.initialOptions(for: mode).chip
            ),
        ])
    }

    var body: some View {
        ChatView(
            messages: messages, sent: sentCount, readsEnd: $readsEnd, focus: $focused,
            extras: { _ in EmptyView() },
            header: { EmptyView() },
            footer: { EmptyView() },
            composer: {
                SessionComposer(
                    draft: $draft, isSending: false, send: send, placeholder: "Ask about this PR",
                    focused: $focused,
                    modelPicker: mode == .omitted ? nil : ModelPicker(options: $options, defaultEffort: "medium")
                )
                .composerBar()
            }
        )
        .background(theme.groundPage)
        .navigationTitle("Model & reasoning")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func send() {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else {
            return
        }
        draft = ""
        sentCount += 1
        messages.append(ChatMessage(id: "u-\(sentCount)", role: .mine, text: words, date: .now, ticks: .delivered))
        let label = options.chip ?? "default"
        messages.append(ChatMessage(
            id: "r-\(sentCount)", role: .theirs, text: "Answered with \(label).", date: .now, footnote: options.chip
        ))
    }

    private static func initialOptions(for mode: Mode) -> ModelReasoning {
        let allEfforts: [ModelReasoning.Effort] = [
            .init(id: "low", label: "Low"), .init(id: "medium", label: "Medium"),
            .init(id: "high", label: "High"), .init(id: "max", label: "Max"),
        ]
        let standardEfforts = Array(allEfforts.prefix(3))
        let lowOnly: [ModelReasoning.Effort] = [.init(id: "low", label: "Low")]
        switch mode {
        case .full:
            return ModelReasoning(
                models: [
                    .init(id: "opus", label: "Claude Opus 5.5", short: "Opus 5.5", detail: "Deepest",
                          efforts: allEfforts),
                    .init(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", detail: "Balanced",
                          efforts: standardEfforts),
                    .init(id: "haiku", label: "Claude Haiku 5.5", short: "Haiku 5.5", detail: "Fastest",
                          efforts: []),
                ],
                model: "sonnet", effort: "medium"
            )
        case .singleEffort:
            return ModelReasoning(
                models: [
                    .init(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", efforts: lowOnly),
                    .init(id: "haiku", label: "Claude Haiku 5.5", short: "Haiku 5.5", efforts: lowOnly),
                ],
                model: "sonnet", effort: "low"
            )
        case .locked:
            return ModelReasoning(
                models: [.init(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", efforts: lowOnly)],
                model: "sonnet", effort: "low"
            )
        case .omitted:
            return ModelReasoning(models: [], model: nil, effort: nil)
        }
    }
}
