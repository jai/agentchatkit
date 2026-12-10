/// When the message field moves the keyboard: only when the screen's `focused` changes, never because it merely
/// disagrees. On iOS 26.5 a screen's focus state can stay off while the field is first responder (a composer with no
/// attachments never turned it on), and pushing that off value into UIKit closed the keyboard after the first letter.
/// Such a screen can't put the keyboard away through `focused` either, since setting it off changes nothing: it
/// needs a way that doesn't go through focus, such as `scrollDismissesKeyboard`.
enum ChatFieldFocus: Equatable {
    case take
    case give

    /// `last` is the `focused` the field saw at its previous update, `nil` at its first.
    static func move(wants: Bool, last: Bool?, isFirstResponder: Bool) -> Self? {
        guard wants != last else {
            return nil
        }
        if wants {
            return isFirstResponder ? nil : .take
        }
        // At the first update, off only says nothing has asked for the keyboard yet.
        return last == nil || !isFirstResponder ? nil : .give
    }
}

#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Holds a weak reference to the iOS text view so `SessionComposer` can restore first responder right after a
/// hardware-keyboard Return send if SwiftUI or the host dropped focus.
@MainActor
final class ChatTextViewHandle {
    weak var textView: PictureTextView?

    func focusTextView() {
        guard let textView, textView.window != nil, !textView.isFirstResponder else {
            return
        }
        _ = textView.becomeFirstResponder()
    }
}

/// The phone's message field. A UIKit text view, because only a text view of its own can offer Paste for a picture:
/// with `pastePicture`, Paste with a picture and no words on the clipboard hands each picture over; words paste as
/// always. Grows to `maxLines`, then scrolls, and keeps `focused` and the keyboard in step both ways.
struct ChatTextView: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focused: FocusState<Bool>.Binding
    let maxLines: Int
    let pastePicture: (@MainActor @Sendable (Data) -> Void)?
    /// Return and Command-Return on a hardware keyboard (`ReturnKey`).
    let send: () -> Void
    let isPreservingFocus: Bool
    let handle: ChatTextViewHandle
    let onEndEditing: () -> Void

    func makeUIView(context: Context) -> PictureTextView {
        let view = PictureTextView()
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.accessibilityIdentifier = "sessionReplyField"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        handle.textView = view
        return view
    }

    func updateUIView(_ view: PictureTextView, context: Context) {
        context.coordinator.parent = self
        handle.textView = view
        if view.text != text {
            if text.isEmpty, view.markedTextRange != nil {
                view.unmarkText()
            }
            view.text = text
            if text.isEmpty {
                context.coordinator.cancelPendingScrollChange()
                if view.isScrollEnabled {
                    view.isScrollEnabled = false
                }
                if view.contentOffset != .zero {
                    view.setContentOffset(.zero, animated: false)
                }
            }
        }
        view.pastePicture = pastePicture
        view.send = send
        view.accessibilityLabel = placeholder
        let wantsFocus = focused.wrappedValue
        let move = ChatFieldFocus.move(
            wants: wantsFocus, last: context.coordinator.lastFocused, isFirstResponder: view.isFirstResponder
        )
        context.coordinator.lastFocused = wantsFocus
        if wantsFocus || isPreservingFocus {
            context.coordinator.focusTask?.cancel()
            context.coordinator.focusTask = nil
        }
        if let move {
            // Do not resign first responder during the brief window right after a Return/Enter send.
            if move == .give, isPreservingFocus {
                return
            }
            // After this update: a view not yet in a window can't take the keyboard.
            let coordinator = context.coordinator
            coordinator.focusTask?.cancel()
            coordinator.focusTask = Task { @MainActor in
                guard !Task.isCancelled else {
                    return
                }
                if move == .give {
                    guard !coordinator.parent.focused.wrappedValue, !coordinator.parent.isPreservingFocus else {
                        return
                    }
                    _ = view.resignFirstResponder()
                } else if coordinator.parent.focused.wrappedValue, !view.becomeFirstResponder() {
                    // Not taken: the next update asks again.
                    coordinator.lastFocused = nil
                }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: PictureTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else {
            return nil
        }
        let line = view.font?.lineHeight ?? UIFont.preferredFont(forTextStyle: .body).lineHeight
        let most = ceil(line * CGFloat(maxLines))
        let fit = ceil(view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        let shouldScroll = fit > most
        if view.isScrollEnabled != shouldScroll {
            context.coordinator.scheduleScrollEnabled(shouldScroll, on: view)
        }
        return CGSize(width: width, height: min(max(fit, ceil(line)), most))
    }

    static func dismantleUIView(_ uiView: PictureTextView, coordinator: Coordinator) {
        coordinator.focusTask?.cancel()
        coordinator.focusTask = nil
        coordinator.cancelPendingScrollChange()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ChatTextView
        /// `focused` at the previous update, so only a change of it moves the keyboard (`ChatFieldFocus`).
        var lastFocused: Bool?
        var focusTask: Task<Void, Never>?
        private var pendingScrollWork: DispatchWorkItem?

        init(parent: ChatTextView) {
            self.parent = parent
        }

        func cancelPendingScrollChange() {
            pendingScrollWork?.cancel()
            pendingScrollWork = nil
        }

        /// Applies `isScrollEnabled` outside SwiftUI's `sizeThatFits` measurement pass so mutating the text view's
        /// scroll state never triggers re-entrant UIKit layout invalidation mid-measurement.
        func scheduleScrollEnabled(_ enabled: Bool, on view: PictureTextView) {
            pendingScrollWork?.cancel()
            let work = DispatchWorkItem { [weak view] in
                guard let view, view.isScrollEnabled != enabled else {
                    return
                }
                view.isScrollEnabled = enabled
                if !enabled, view.contentOffset != .zero {
                    view.setContentOffset(.zero, animated: false)
                }
            }
            pendingScrollWork = work
            DispatchQueue.main.async(execute: work)
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if !parent.focused.wrappedValue {
                parent.focused.wrappedValue = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.focused.wrappedValue {
                parent.focused.wrappedValue = false
            }
            parent.onEndEditing()
        }
    }
}

/// A text view whose Paste takes a picture when the clipboard holds pictures and no words, and whose Return on a
/// hardware keyboard sends (`ReturnKey`).
final class PictureTextView: UITextView {
    var pastePicture: (@MainActor @Sendable (Data) -> Void)?
    var send: (() -> Void)?

    /// Return and Command-Return from a hardware keyboard send (`ReturnKey`), ahead of the text view's own Return.
    /// Shift-Return and Option-Return start a new line at the cursor, as key commands of their own: left to the text
    /// view, the iPad's keyboard sent them nowhere (Agent Pager's iPad set, 2026-11-13). The on-screen keyboard's return
    /// key is not a key command, and starts a new line as before.
    override var keyCommands: [UIKeyCommand]? {
        // While a word is being composed (Japanese, Chinese), Return confirms it: the text view keeps it.
        guard markedTextRange == nil else {
            return super.keyCommands
        }
        let sends = [UIKeyModifierFlags(), .command].map { flags in
            command(flags, #selector(returnPressed(_:)))
        }
        let lines = [UIKeyModifierFlags.shift, .alternate].map { flags in
            command(flags, #selector(newLinePressed(_:)))
        }
        return (super.keyCommands ?? []) + sends + lines
    }

    private func command(_ flags: UIKeyModifierFlags, _ action: Selector) -> UIKeyCommand {
        let command = UIKeyCommand(input: "\r", modifierFlags: flags, action: action)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    @objc func returnPressed(_ command: UIKeyCommand) {
        if markedTextRange == nil {
            send?()
        }
    }

    /// A new line at the cursor, in place of any selection, as typing one would: undo takes it back, and the field's
    /// owner hears the change.
    @objc func newLinePressed(_ command: UIKeyCommand) {
        if markedTextRange == nil {
            insertText("\n")
        }
    }

    private var clipboardHasOnlyPictures: Bool {
        pastePicture != nil && UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), clipboardHasOnlyPictures {
            return true
        }
        // The text view refuses actions it does not know, which would disable the Return commands and swallow the key.
        if action == #selector(returnPressed(_:)) || action == #selector(newLinePressed(_:)) {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard clipboardHasOnlyPictures, let pastePicture else {
            super.paste(sender)
            return
        }
        // A copied photo is a promise until it is loaded, so its bytes come from its item provider.
        for provider in UIPasteboard.general.itemProviders
            where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            _ = provider.loadDataRepresentation(for: .image) { @Sendable data, _ in
                guard let data else {
                    return
                }
                Task { @MainActor in pastePicture(data) }
            }
        }
    }
}
#endif
