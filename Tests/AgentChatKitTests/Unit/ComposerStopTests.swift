@testable import AgentChatKit
import Testing

/// Unified trailing Stop / Send slot logic and double-tap debouncing for `SessionComposer` (`ComposerStop`).
struct ComposerStopTests {
    @Test func defaultsMatchStandardStopControl() {
        let stop = ComposerStop {}
        #expect(stop.isWorking)
        #expect(!stop.isStopping)
        #expect(stop.label == "Stop")
        #expect(ChatTheme.Symbols().stop == "stop.fill")
    }

    @Test func showsStopOnlyWhenWorkingEmptyAndNotSending() {
        let working = ComposerStop(isWorking: true) {}
        let idle = ComposerStop(isWorking: false) {}

        // Hidden when nil or idle.
        #expect(!ComposerStopState.showsStop(stop: nil, isSending: false, hasDraftContent: false))
        #expect(!ComposerStopState.showsStop(stop: idle, isSending: false, hasDraftContent: false))

        // Shown in place of disabled Send when working with empty draft and not sending.
        #expect(ComposerStopState.showsStop(stop: working, isSending: false, hasDraftContent: false))

        // Yields to Send as soon as the user has draft text/attachments or a send is in flight.
        #expect(!ComposerStopState.showsStop(stop: working, isSending: false, hasDraftContent: true))
        #expect(!ComposerStopState.showsStop(stop: working, isSending: true, hasDraftContent: false))
        #expect(!ComposerStopState.showsStop(stop: working, isSending: true, hasDraftContent: true))
    }

    @Test func beginDebouncesRepeatTapsUntilFinishOrReset() {
        var state = ComposerStopState()
        let working = ComposerStop(isWorking: true) {}

        #expect(!state.isStopping(for: working))

        let first = state.begin(for: working)
        #expect(first != nil)
        #expect(state.isPending)
        #expect(state.isStopping(for: working))

        // Second tap while first is still in flight is debounced.
        #expect(state.begin(for: working) == nil)

        // Finishing with the matching generation clears pending and allows a future tap.
        if let first {
            state.finish(generation: first)
        }
        #expect(!state.isPending)
        #expect(!state.isStopping(for: working))

        let next = state.begin(for: working)
        #expect(next != nil)
        #expect(next != first)
    }

    @Test func beginRefusesNilIdleOrHostStoppingState() {
        var state = ComposerStopState()
        let idle = ComposerStop(isWorking: false) {}
        let hostStopping = ComposerStop(isWorking: true, isStopping: true) {}

        #expect(state.begin(for: nil) == nil)
        #expect(state.begin(for: idle) == nil)
        #expect(state.isStopping(for: hostStopping))
        #expect(state.begin(for: hostStopping) == nil)
        #expect(!state.isPending)
    }

    @Test func staleCompletionAfterResetCannotClearNewerTurn() {
        var state = ComposerStopState()
        let working = ComposerStop(isWorking: true) {}

        let oldTurn = state.begin(for: working)
        #expect(oldTurn != nil)

        // Turn finishes (or composer disappears), then a new turn starts a fresh stop attempt.
        state.reset()
        #expect(!state.isPending)

        let newTurn = state.begin(for: working)
        #expect(newTurn != nil)
        #expect(state.isPending)

        // Late completion from old turn must not clear the new turn's pending state.
        if let oldTurn {
            state.finish(generation: oldTurn)
        }
        #expect(state.isPending)

        if let newTurn {
            state.finish(generation: newTurn)
        }
        #expect(!state.isPending)
    }

    @Test @MainActor func syncAndAsyncActionsBothRun() async {
        var calls = 0
        let syncStop = ComposerStop(label: "Interrupt") {
            calls += 1
        }
        #expect(syncStop.label == "Interrupt")
        await syncStop.action()
        #expect(calls == 1)

        let asyncStop = ComposerStop {
            await Task.yield()
            calls += 1
        }
        await asyncStop.action()
        #expect(calls == 2)
    }
}
