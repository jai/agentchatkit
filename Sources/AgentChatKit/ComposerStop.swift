import SwiftUI

/// The stop control a reply box offers while an agent is working (`SessionComposer`'s `stop`).
///
/// Pass `nil` (or `isWorking: false`) when the agent is idle or the host does not support interruption: the composer
/// keeps its regular Send button with zero layout change.
///
/// While the agent is working and the composer has no draft text or attachments (and is not sending), the single
/// trailing circular Liquid Glass action slot becomes the Stop button—sharing the exact frame, vertical alignment, and
/// prominent Liquid Glass material of Send. As soon as the user types a follow-up draft or attaches media, that same
/// trailing slot switches seamlessly to the active Send button with zero layout jump.
///
/// Double-taps are debounced cleanly: while `isStopping` is `true` or an async `action` is in flight, the button shows
/// a spinner and ignores repeat taps.
public struct ComposerStop {
    /// Whether the agent is currently working and can be interrupted. When `false`, the trailing slot stays Send.
    public let isWorking: Bool
    /// Whether a stop request is already in flight on the host. While `true`, the button shows a spinner and ignores
    /// repeat taps.
    public let isStopping: Bool
    /// Accessible label for the button (and tooltip on macOS). Defaults to `"Stop"`.
    public let label: String
    /// Invoked when the user taps Stop and no stop is already in flight.
    public let action: @MainActor () async -> Void

    /// Creates a stop control for `SessionComposer`.
    /// - Parameters:
    ///   - isWorking: Whether the agent is working and Stop should replace the disabled Send button when the draft is
    ///     empty. Defaults to `true` so hosts that only pass a `ComposerStop` while working can write
    ///     `isWorking ? ComposerStop { ... } : nil`.
    ///   - isStopping: Host-managed pending state while a stop request is in flight. Defaults to `false`.
    ///   - label: Accessible label (and tooltip on macOS). Defaults to `"Stop"`.
    ///   - action: Called on tap (synchronous or asynchronous). While an async `action` is awaiting, the button
    ///     automatically enters its stopping state and ignores repeat taps until it completes.
    public init(
        isWorking: Bool = true,
        isStopping: Bool = false,
        label: String = "Stop",
        action: @escaping @MainActor () async -> Void
    ) {
        self.isWorking = isWorking
        self.isStopping = isStopping
        self.label = label
        self.action = action
    }
}

/// Tracks the trailing action slot's stop mode and in-flight stop action for `SessionComposer`, debouncing repeat taps
/// and ensuring stale completions from an earlier turn cannot clear a newer turn's state.
struct ComposerStopState: Equatable, Sendable {
    private(set) var generation: UInt64 = 0
    private(set) var isPending = false

    /// Whether the unified trailing action slot should show Stop instead of Send.
    /// Stop replaces the disabled Send button only when the host provides an active `ComposerStop`, no message is
    /// currently sending, and the composer has no draft text or attachments ready to send.
    static func showsStop(stop: ComposerStop?, isSending: Bool, hasDraftContent: Bool) -> Bool {
        stop?.isWorking == true && !isSending && !hasDraftContent
    }

    /// Whether the Stop button should show its pending/stopping appearance and ignore taps.
    func isStopping(for stop: ComposerStop?) -> Bool {
        isPending || (stop?.isStopping == true)
    }

    /// Begins a stop attempt if `stop` is active and neither the host nor this controller is already stopping.
    /// Returns a generation token to pass to `finish(generation:)` when the action completes, or `nil` if debounced.
    mutating func begin(for stop: ComposerStop?) -> UInt64? {
        guard stop?.isWorking == true, !isStopping(for: stop) else {
            return nil
        }
        generation &+= 1
        isPending = true
        return generation
    }

    /// Marks the stop attempt for `token` complete if it is still the current generation.
    mutating func finish(generation token: UInt64) {
        guard generation == token else {
            return
        }
        isPending = false
    }

    /// Clears pending state and invalidates any in-flight generation (for example when the agent stops working or the
    /// composer disappears).
    mutating func reset() {
        generation &+= 1
        isPending = false
    }
}

/// The unified trailing action slot in Stop mode: shares Send's exact circular Liquid Glass material, glyph frame, and
/// vertical alignment, tinted with the theme's destructive tone (`theme.toneBad`).
struct ComposerStopButton: View {
    @Environment(\.chatTheme) private var theme
    let label: String
    let isStopping: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            StopFace(isStopping: isStopping)
        }
        .modifier(StopStyle())
        .tint(theme.toneBad)
        // While stopping it keeps its colour and takes no tap; `disabled` would turn it grey.
        .allowsHitTesting(!isStopping)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(isStopping ? "Stopping" : "")
        .accessibilityIdentifier("sessionReplyStop")
        .transition(.identity)
    }
}

/// Empty, so the same at each redraw (`AttachStyle`, `SendStyle`).
private struct StopStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
    }
}

/// The stop button's square, and its spinner while stopping.
private struct StopFace: View {
    @Environment(\.chatTheme) private var theme
    let isStopping: Bool

    var body: some View {
        // The square stays, hidden, while stopping: its baseline is the one the Mac lines the button up by.
        Image(systemName: theme.symbols.stop)
            .composerGlyph()
            .opacity(isStopping ? 0 : 1)
            .overlay {
                if isStopping {
                    ChatSpinner(style: .body, capitals: ChatStyle.sendSpinner)
                        .tint(theme.onBubble)
                        // The Mac's spinner takes no tint: the dark one is light, as the square is.
                        #if os(macOS)
                        .environment(\.colorScheme, .dark)
                        #endif
                }
            }
    }
}
