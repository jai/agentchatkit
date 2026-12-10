#if os(macOS)
@testable import AgentChatKit
import AppKit
import SwiftUI
import Testing

@MainActor
@Observable
private final class ComposerFocusTestState {
    var dismissCount = 0
    var isSending = false
}

/// Pressing Return / Enter in `SessionComposer` keeps keyboard focus in the text field so the user can immediately
/// type a follow-up message — even while the agent is working or when the host clears `focused` inside `send()`.
/// Explicit dismissal afterward still releases focus cleanly.
@MainActor
@Suite(.serialized)
struct ComposerReturnFocusRenderingTests {
    private enum ClearMode {
        case never
        case sync
        case asyncTask
    }

    private struct Host: View {
        @State var draft = ""
        @State var sentMessages: [String] = []
        @State var readsEnd = true
        @FocusState var focused: Bool
        let clearMode: ClearMode
        let state: ComposerFocusTestState
        let onSent: (String) -> Void

        var body: some View {
            ChatView(
                messages: sentMessages.enumerated().map { ChatMessage(id: "\($0)", role: .mine, text: $1) },
                sent: sentMessages.count, readsEnd: $readsEnd, focus: $focused,
                extras: { _ in EmptyView() }, header: { EmptyView() },
                footer: {
                    if !sentMessages.isEmpty {
                        ChatWorkingLine(activity: "Reading the repo")
                    }
                }
            ) {
                SessionComposer(
                    draft: $draft, isSending: state.isSending,
                    send: {
                        let text = draft
                        draft = ""
                        switch clearMode {
                        case .never: break
                        case .sync: focused = false
                        case .asyncTask: Task { focused = false }
                        }
                        sentMessages.append(text)
                        onSent(text)
                        state.isSending = true
                        Task {
                            try? await Task.sleep(for: .milliseconds(30))
                            state.isSending = false
                        }
                    },
                    focused: $focused
                )
                .composerBar()
            }
            .onChange(of: state.dismissCount) { _, _ in
                focused = false
            }
        }
    }

    private func findTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField { return field }
        for subview in view.subviews {
            if let found = findTextField(in: subview) { return found }
        }
        return nil
    }

    private func pressKey(
        _ window: NSWindow, characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let keyDown = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ))
        let keyUp = try #require(NSEvent.keyEvent(
            with: .keyUp, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ))
        window.sendEvent(keyDown)
        window.sendEvent(keyUp)
    }

    private struct Harness {
        let window: NSWindow
        let field: NSTextField
        let state: ComposerFocusTestState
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

    private func type(_ text: String, in window: NSWindow) async throws {
        let editor = try #require(window.firstResponder as? NSTextView, "Composer text field lost focus")
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(50))
    }

    private func makeWindow(
        clearMode: ClearMode, onSent: @escaping (String) -> Void
    ) async throws -> Harness {
        let state = ComposerFocusTestState()
        let window = NSWindow(
            contentRect: NSRect(x: -3000, y: -3000, width: 600, height: 500),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        let root = NSHostingView(rootView: Host(clearMode: clearMode, state: state, onSent: onSent))
        window.contentView = root
        window.orderFront(nil)
        _ = await waitUntil { findTextField(in: root) != nil }
        let field = try #require(findTextField(in: root))
        #expect(window.makeFirstResponder(field))
        #expect(await waitUntil { window.firstResponder is NSTextView })
        try await Task.sleep(for: .milliseconds(50))
        return Harness(window: window, field: field, state: state)
    }

    @Test func returnKeepsFocusWhenHostDoesNotClearFocus() async throws {
        var sent: [String] = []
        let harness = try await makeWindow(clearMode: .never) { sent.append($0) }
        defer { harness.window.close() }

        try await type("First message", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["First message"] && harness.field.stringValue.isEmpty && !harness.state.isSending })
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })

        try await type("Second message", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["First message", "Second message"] && !harness.state.isSending })
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })
    }

    @Test func returnKeepsFocusWhenHostClearsFocusSynchronously() async throws {
        var sent: [String] = []
        let harness = try await makeWindow(clearMode: .sync) { sent.append($0) }
        defer { harness.window.close() }

        try await type("First question", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["First question"] && harness.field.stringValue.isEmpty && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(60))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })

        try await type("Follow-up question", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["First question", "Follow-up question"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(60))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })
    }

    @Test func returnKeepsFocusWhenHostClearsFocusAsynchronously() async throws {
        var sent: [String] = []
        let harness = try await makeWindow(clearMode: .asyncTask) { sent.append($0) }
        defer { harness.window.close() }

        try await type("Async first", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["Async first"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(80))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })

        try await type("Async second", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["Async first", "Async second"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(80))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })
    }

    @Test func numpadEnterAndCommandReturnSendAndKeepFocus() async throws {
        var sent: [String] = []
        let harness = try await makeWindow(clearMode: .sync) { sent.append($0) }
        defer { harness.window.close() }

        try await type("Numpad", in: harness.window)
        try pressKey(harness.window, characters: "\u{3}", keyCode: 76)
        #expect(await waitUntil { sent == ["Numpad"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(60))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })

        try await type("Command", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36, modifiers: [.command])
        #expect(await waitUntil { sent == ["Numpad", "Command"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(60))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })
    }

    @Test func explicitDismissAfterSendStillReleasesFocus() async throws {
        var sent: [String] = []
        let harness = try await makeWindow(clearMode: .sync) { sent.append($0) }
        defer { harness.window.close() }

        try await type("Sent", in: harness.window)
        try pressKey(harness.window, characters: "\r", keyCode: 36)
        #expect(await waitUntil { sent == ["Sent"] && !harness.state.isSending })
        try await Task.sleep(for: .milliseconds(300))
        #expect(await waitUntil { harness.window.firstResponder is NSTextView })

        harness.state.dismissCount += 1
        #expect(await waitUntil { !(harness.window.firstResponder is NSTextView) })
    }
}
#endif
