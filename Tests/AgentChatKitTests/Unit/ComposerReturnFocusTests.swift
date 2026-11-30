@testable import AgentChatKit
import Testing

/// Post-send focus preservation window for Return / Enter in `SessionComposer` (`ComposerReturnFocus`).
struct ComposerReturnFocusTests {
    @Test func beginSendEnablesPreservationUntilFinishClosesTheWindow() {
        var focus = ComposerReturnFocus()
        #expect(!focus.isPreserving)
        #expect(!focus.shouldRestoreOnFocusLoss)

        let token = focus.beginSend()
        #expect(focus.isPreserving)
        #expect(focus.isCurrent(generation: token))
        // Both SwiftUI's focus-state change and UIKit/AppKit's responder resign can fire during one send window.
        #expect(focus.shouldRestoreOnFocusLoss)
        #expect(focus.shouldRestoreOnFocusLoss)

        let finishedFirst = focus.finish(generation: token)
        #expect(finishedFirst)
        #expect(!focus.isPreserving)
        #expect(!focus.shouldRestoreOnFocusLoss)
        let finishedSecond = focus.finish(generation: token)
        #expect(!finishedSecond)
    }

    @Test func newerSendInvalidatesEarlierFinishAndRestoreToken() {
        var focus = ComposerReturnFocus()
        let first = focus.beginSend()
        let second = focus.beginSend()

        #expect(first != second)
        #expect(!focus.isCurrent(generation: first))
        #expect(focus.isCurrent(generation: second))
        let finishedFirst = focus.finish(generation: first)
        #expect(!finishedFirst)
        #expect(focus.isPreserving)
        let finishedSecond = focus.finish(generation: second)
        #expect(finishedSecond)
        #expect(!focus.isPreserving)
    }

    @Test func cancelStopsPreservationAndInvalidatesPendingRestore() {
        var focus = ComposerReturnFocus()
        let token = focus.beginSend()
        #expect(focus.shouldRestoreOnFocusLoss)
        #expect(focus.isCurrent(generation: token))

        focus.cancel()
        #expect(!focus.isPreserving)
        #expect(!focus.shouldRestoreOnFocusLoss)
        #expect(!focus.isCurrent(generation: token))
        let finishedAfterCancel = focus.finish(generation: token)
        #expect(!finishedAfterCancel)
    }
}
