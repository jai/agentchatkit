#if os(iOS)
@testable import AgentChatKit
import SwiftUI
import Testing
import UIKit

/// The phone's and iPad's text view with a hardware keyboard: Return and Command-Return are its key commands, ahead of
/// its own Return, and send; Shift-Return and Option-Return start a new line at the cursor; a word being composed keeps
/// Return for itself. Run in PRHub's scheme on a Simulator: `swift test` on the Mac has no UIKit.
@MainActor
@Suite(.serialized)
struct ChatTextViewKeysTests {
    private func returns(_ view: PictureTextView) -> [UIKeyCommand] {
        (view.keyCommands ?? []).filter { $0.input == "\r" }
    }

    @Test func returnAndCommandReturnSendAheadOfTheTextViewsOwnReturn() {
        let view = PictureTextView()
        var sent = 0
        view.send = { sent += 1 }
        let commands = returns(view).filter { $0.action == #selector(PictureTextView.returnPressed(_:)) }
        #expect(commands.map { $0.modifierFlags } == [[], .command])
        #expect(commands.allSatisfy { $0.wantsPriorityOverSystemBehavior })
        #expect(view.canPerformAction(#selector(PictureTextView.returnPressed(_:)), withSender: nil))
        for command in commands {
            view.returnPressed(command)
        }
        #expect(sent == 2)
    }

    @Test func shiftReturnAndOptionReturnStartALineAtTheCursorInPlaceOfTheSelection() {
        let view = PictureTextView()
        var sent = 0
        view.send = { sent += 1 }
        let lines = returns(view).filter { $0.action == #selector(PictureTextView.newLinePressed(_:)) }
        #expect(lines.map { $0.modifierFlags } == [.shift, .alternate])
        #expect(lines.allSatisfy { $0.wantsPriorityOverSystemBehavior })
        #expect(view.canPerformAction(#selector(PictureTextView.newLinePressed(_:)), withSender: nil))

        view.text = "Merge it."
        view.selectedRange = NSRange(location: 9, length: 0)
        view.newLinePressed(lines[0])
        #expect(view.text == "Merge it.\n")
        view.text = "Merge it now."
        // "now" selected: the line takes its place.
        view.selectedRange = NSRange(location: 9, length: 3)
        view.newLinePressed(lines[1])
        #expect(view.text == "Merge it \n.")
        #expect(sent == 0, "a new line sends nothing")
    }

    @Test func aWordBeingComposedKeepsReturn() {
        let view = PictureTextView()
        var sent = 0
        view.send = { sent += 1 }
        let command = returns(view)[0]
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        #expect(view.markedTextRange != nil)
        #expect(returns(view).isEmpty)
        view.returnPressed(command)
        #expect(sent == 0)
    }

    private struct ComposerHost: View {
        @State var draft = ""
        @State var isSending = false
        @FocusState var focused: Bool
        let onSent: (String) -> Void

        var body: some View {
            SessionComposer(
                draft: $draft, isSending: isSending,
                send: {
                    let words = draft
                    draft = ""
                    focused = false
                    onSent(words)
                },
                focused: $focused
            )
            .composerBar()
        }
    }

    private func findPictureTextView(in view: UIView) -> PictureTextView? {
        if let textView = view as? PictureTextView {
            return textView
        }
        for subview in view.subviews {
            if let found = findPictureTextView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func waitUntil(timeout: Duration = .seconds(30), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline {
                return false
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    @Test func returnSendKeepsFirstResponderEvenWhenHostClearsFocus() async throws {
        var sent: [String] = []
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIHostingController(rootView: ComposerHost { sent.append($0) })
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        _ = await waitUntil { findPictureTextView(in: root.view) != nil }
        let textView = try #require(findPictureTextView(in: root.view))
        #expect(textView.becomeFirstResponder())
        #expect(await waitUntil { textView.isFirstResponder })

        textView.insertText("First reply")
        try await Task.sleep(for: .milliseconds(50))
        let returnCommand = try #require(returns(textView).first { $0.modifierFlags.isEmpty })
        textView.returnPressed(returnCommand)
        #expect(await waitUntil { sent == ["First reply"] && textView.text.isEmpty })
        try await Task.sleep(for: .milliseconds(100))
        #expect(await waitUntil { textView.isFirstResponder })

        // Immediately type and send a second message without re-focusing.
        textView.insertText("Second reply")
        try await Task.sleep(for: .milliseconds(50))
        textView.returnPressed(returnCommand)
        #expect(await waitUntil { sent == ["First reply", "Second reply"] && textView.text.isEmpty })
        try await Task.sleep(for: .milliseconds(100))
        #expect(await waitUntil { textView.isFirstResponder })
    }

    @Test func multilineDraftExceedingMaxLinesClearsScrollStateCleanlyOnSend() async throws {
        var sent: [String] = []
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIHostingController(rootView: ComposerHost { sent.append($0) })
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        _ = await waitUntil { findPictureTextView(in: root.view) != nil }
        let textView = try #require(findPictureTextView(in: root.view))
        #expect(textView.becomeFirstResponder())
        #expect(await waitUntil { textView.isFirstResponder })

        let longDraft = (1...8).map { "Line \($0) of a long follow-up message." }.joined(separator: "\n")
        textView.insertText(longDraft)
        root.view.setNeedsLayout()
        root.view.layoutIfNeeded()
        #expect(await waitUntil { textView.isScrollEnabled })

        let returnCommand = try #require(returns(textView).first { $0.modifierFlags.isEmpty })
        textView.returnPressed(returnCommand)
        #expect(await waitUntil { sent == [longDraft] && textView.text.isEmpty && !textView.isScrollEnabled })
        #expect(textView.contentOffset == .zero)
    }
}
#endif
