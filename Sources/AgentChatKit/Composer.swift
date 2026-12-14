import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The reply field: grows to five lines, sends on the arrow, and with a hardware keyboard on Return or Command-Return
/// (Shift-Return for a new line; `ReturnKey`). Liquid Glass from the system, nothing custom behind it; the field is plain, so the Mac draws no box of its
/// own inside the glass.
/// With `modelPicker`, a chip above the field shows the chat's model and reasoning and changes them
/// (`ModelReasoningChip`); with none, no chip.
/// `focused` is the screen's, so a scroll or a tap in the content can put the keyboard away (`dismissesKeyboard`).
/// With `attachments`, a paperclip beside the field adds screenshots from Photos or Files, and from the clipboard while
/// it holds a picture (its menu's Paste); a picture pasted into the field is attached too (words paste as always). The
/// tray above the field shows them, and takes no room while empty. A message may then be screenshots alone.
/// With `stop`, the single trailing circular Liquid Glass action slot becomes a Stop button while the agent is working
/// and the draft is empty (with no attachments and no send in flight), sharing Send's exact frame, vertical alignment,
/// and Liquid Glass material; as soon as the user types text or attaches media, that same slot becomes the active Send
/// button with zero layout jump. When `stop` is `nil` or `stop.isWorking` is `false`, the slot stays Send.
public struct SessionComposer: View {
    /// From the field's bottom up to the middle of its last line: its padding and half a line.
    @ScaledMetric(relativeTo: .body) private var lineMiddle = 20.0
    @State private var returnFocus = ComposerReturnFocus()
    @State private var stopState = ComposerStopState()
    #if os(macOS)
    @State private var place = ComposerPlace()
    #else
    @State private var textViewHandle = ChatTextViewHandle()
    #endif
    @Binding public var draft: String
    public let isSending: Bool
    public let send: () -> Void
    public var placeholder = "Reply"
    public let focused: FocusState<Bool>.Binding
    public let attachments: ComposerAttachments?
    /// A second way to send, where the host has one: the send button's long-press (right-click on the Mac) offers it
    /// under `label`; the tap still sends. Agent Pager's "Send now" for a thread at work, which would otherwise queue.
    public let sendNow: SendNow?
    public let modelPicker: ModelPicker?
    /// Optional stop control for the trailing action slot while the agent is working (`ComposerStop`).
    /// Hidden when `nil` or idle; yields back to Send whenever the draft or attachment tray has content.
    public let stop: ComposerStop?

    public struct SendNow {
        public let label: String
        public let action: () -> Void

        public init(label: String, action: @escaping () -> Void) {
            self.label = label
            self.action = action
        }
    }

    public init(
        draft: Binding<String>, isSending: Bool, send: @escaping () -> Void, placeholder: String = "Reply",
        focused: FocusState<Bool>.Binding, attachments: ComposerAttachments? = nil, sendNow: SendNow? = nil,
        modelPicker: ModelPicker? = nil
    ) {
        self.init(
            draft: draft, isSending: isSending, send: send, placeholder: placeholder,
            focused: focused, attachments: attachments, sendNow: sendNow, modelPicker: modelPicker, stop: nil
        )
    }

    public init(
        draft: Binding<String>, isSending: Bool, send: @escaping () -> Void, placeholder: String = "Reply",
        focused: FocusState<Bool>.Binding, attachments: ComposerAttachments? = nil, sendNow: SendNow? = nil,
        modelPicker: ModelPicker? = nil, stop: ComposerStop?
    ) {
        _draft = draft
        self.isSending = isSending
        self.send = send
        self.placeholder = placeholder
        self.focused = focused
        self.attachments = attachments
        self.sendNow = sendNow
        self.modelPicker = modelPicker
        self.stop = stop
    }

    /// A key's send does what the button does: nothing for an empty box, or while the last one is still going.
    private func sendIfReady() {
        if canSend {
            send()
        }
    }

    /// Sends from Return / Enter and keeps keyboard focus in the field so the user can immediately type the next
    /// message, even when the host's `send` clears `focused` or the post-send view update drops first responder.
    private func sendFromReturn() {
        guard canSend else {
            return
        }
        let token = returnFocus.beginSend()
        send()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            guard returnFocus.finish(generation: token) else {
                return
            }
            restoreComposerFocus()
        }
    }

    private func handleUnexpectedFocusLoss() {
        guard returnFocus.shouldRestoreOnFocusLoss else {
            return
        }
        let token = returnFocus.generation
        Task { @MainActor in
            await nextMainTurn()
            guard returnFocus.isCurrent(generation: token) else {
                return
            }
            restoreComposerFocus()
        }
    }

    private func restoreComposerFocus() {
        if !focused.wrappedValue {
            focused.wrappedValue = true
        }
        #if os(macOS)
        place.focusTextField()
        #else
        textViewHandle.focusTextView()
        #endif
    }

    private func nextMainTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    private var hasDraftContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachments?.isEmpty == false
    }

    private var canSend: Bool {
        !isSending && hasDraftContent
    }

    private var showsStop: Bool {
        ComposerStopState.showsStop(stop: stop, isSending: isSending, hasDraftContent: hasDraftContent)
    }

    private func triggerStop() {
        guard let stop, let token = stopState.begin(for: stop) else {
            return
        }
        let action = stop.action
        Task { @MainActor in
            await action()
            stopState.finish(generation: token)
        }
    }

    /// The words: on the phone a text view that takes a pasted picture, on the Mac a field (Command-V attaches there).
    @ViewBuilder private var input: some View {
        #if os(iOS)
        ChatTextView(text: $draft, placeholder: placeholder, focused: focused, maxLines: 5,
                     pastePicture: attachments.map { box in { provider in box.pastePicture(from: provider) } },
                     send: sendFromReturn, isPreservingFocus: returnFocus.isPreserving, handle: textViewHandle,
                     onEndEditing: handleUnexpectedFocusLoss)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        #else
        TextField(placeholder, text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...5)
            .sendsOnReturn(sendFromReturn)
        #endif
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ChatSpace.xs) {
            if let modelPicker {
                ModelReasoningChip(picker: modelPicker)
            }
            if let attachments {
                ComposerAttachmentTray(attachments: attachments)
            }
            field
        }
        .chatBarWidth()
        .onChange(of: focused.wrappedValue) { _, isFocused in
            if !isFocused {
                handleUnexpectedFocusLoss()
            }
        }
        .onChange(of: stop?.isWorking == true) { _, isWorking in
            if !isWorking {
                stopState.reset()
            }
        }
        .onDisappear {
            returnFocus.cancel()
            stopState.reset()
        }
        #if os(macOS)
        .onKeyPress(.escape, phases: .down) { _ in
            returnFocus.cancel()
            return .ignored
        }
        .background(ComposerPlaceView(place: place))
        .modifier(OptionalCommandV(attachments: attachments, place: place))
        #endif
    }

    private var field: some View {
        HStack(alignment: .sendButton, spacing: ChatSpace.sm) {
            if let attachments {
                ComposerAttachButton(attachments: attachments)
            }
            input
                .focused(focused)
                .padding(ChatStyle.fieldInsets)
                .glassEffect(in: .rect(cornerRadius: ChatStyle.radius, style: .continuous))
                .alignmentGuide(.sendButton) { field in
                    #if os(macOS)
                    field[.lastTextBaseline]
                    #else
                    field[.bottom] - lineMiddle
                    #endif
                }
                .accessibilityIdentifier("sessionReplyField")
            if showsStop, let stop {
                ComposerStopButton(
                    label: stop.label,
                    isStopping: stopState.isStopping(for: stop),
                    action: triggerStop
                )
            } else {
                sendButton
                    .modifier(SendStyle())
                    // While sending it keeps its colour and takes no tap; `disabled` would turn it grey.
                    .disabled(!canSend && !isSending)
                    .allowsHitTesting(!isSending)
                    .accessibilityLabel("Send reply")
                    .accessibilityValue(isSending ? "Sending" : "")
                    .accessibilityIdentifier("sessionReplySend")
            }
        }
    }

    /// The tap sends; with `sendNow`, the long-press (a right-click on the Mac) offers it. On the phone that is a menu
    /// on the button, not a context menu: a context menu takes the keyboard away as it comes up (Jai, 2026-11-24).
    @ViewBuilder private var sendButton: some View {
        #if os(iOS)
        if let sendNow {
            SteadyMenu(
                sendNow.label, look: isSending, primary: SendChoice.primary,
                perform: { choice in
                    if choice == .now {
                        sendNowIfReady()
                    }
                },
                rows: { label, choose in SendNowButton(label: label) { choose(.now) } },
                face: { SendFace(isSending: $0) }
            )
            .gesture(ComposerSendTapGesture(send: sendIfReady))
            .accessibilityAction { sendIfReady() }
            .accessibilityAction(named: Text(sendNow.label)) { sendNowIfReady() }
            .transition(.identity)
        } else {
            Button(action: sendIfReady) { SendFace(isSending: isSending) }
                .transition(.identity)
        }
        #else
        Button(action: sendIfReady) { SendFace(isSending: isSending) }
            .contextMenu {
                if let sendNow {
                    SendNowButton(label: sendNow.label, send: sendNowIfReady)
                }
            }
        #endif
    }

    /// As the tap: nothing for an empty box, or while the last one is still going.
    private func sendNowIfReady() {
        if canSend {
            sendNow?.action()
        }
    }
}

/// Empty, so the same at each redraw (`AttachStyle`).
private struct SendStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .menuStyle(.button)
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
    }
}

#if os(iOS)
private enum SendChoice {
    // A primary callback keeps the menu on long press, but only the timed tap gesture can send.
    case primary
    case now
}
#endif

private struct SendNowButton: View {
    let label: String
    let send: () -> Void

    var body: some View {
        Button(label, action: send)
            .accessibilityIdentifier("sessionReplySendNow")
    }
}

/// The send button's arrow, and its spinner while sending.
private struct SendFace: View {
    @Environment(\.chatTheme) private var theme
    let isSending: Bool

    var body: some View {
        // The arrow stays, hidden, while sending: its baseline is the one the Mac lines the button up by.
        Image(systemName: "arrow.up")
            .composerGlyph()
            .opacity(isSending ? 0 : 1)
            .overlay {
                if isSending {
                    ChatSpinner(style: .body, capitals: ChatStyle.sendSpinner)
                        .tint(theme.onBubble)
                        // The Mac's spinner takes no tint: the dark one is light, as the arrow is.
                        #if os(macOS)
                        .environment(\.colorScheme, .dark)
                        #endif
                }
            }
    }
}

/// The glyph on a button beside the field, in a frame that grows with the theme's body font. The font's own size says by
/// how much: the Mac's text size is inside the host's fonts, where `@ScaledMetric` does not see it.
private struct ComposerGlyph: ViewModifier {
    @Environment(\.chatTheme) private var theme
    @Environment(\.fontResolutionContext) private var fonts

    private var side: CGFloat {
        let size = theme.font(.body).resolve(in: fonts).pointSize
        return max(ChatStyle.composerGlyph, (ChatStyle.composerGlyph * size / ChatStyle.composerGlyphFont).rounded())
    }

    func body(content: Content) -> some View {
        content
            .font(theme.font(.body).weight(.semibold))
            .frame(width: side, height: side)
    }
}

extension View {
    func composerGlyph() -> some View {
        modifier(ComposerGlyph())
    }
}

#if os(macOS)
private struct OptionalCommandV: ViewModifier {
    let attachments: ComposerAttachments?
    let place: ComposerPlace

    func body(content: Content) -> some View {
        if let attachments {
            content.modifier(CommandVPictures(attachments: attachments, place: place))
        } else {
            content
        }
    }
}
#endif

/// A message field's place above the keyboard or the tab bar: clear of what is behind it, with more room under it
/// while the keyboard is up. The page shows through glass as clashing text, so the bar has its own backing, which
/// fades in over the page above it. The keyboard's own notifications say when it is up: the screen's focus state
/// did not change for a field in a `safeAreaBar` (seen in the Simulator, iOS 26.5).
private struct ComposerBar: ViewModifier {
    @Environment(\.chatTheme) private var theme
    @State private var keyboardUp = false

    /// A Mac window has no safe area under the bar, so the bar clears its rounded corner by as much as its sides do.
    private var bottom: CGFloat {
        #if os(macOS)
        ChatSpace.lg
        #else
        keyboardUp ? ChatSpace.lg : ChatSpace.sm
        #endif
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal)
            .padding(.top, ChatStyle.barFade)
            .padding(.bottom, bottom)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [theme.groundPage.opacity(0), theme.groundPage],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: ChatStyle.barFade)
                    theme.groundPage
                }
                .ignoresSafeArea(edges: .bottom)
            }
            #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardUp = false
            }
            #endif
    }
}

extension View {
    public func composerBar() -> some View {
        modifier(ComposerBar())
    }
}
