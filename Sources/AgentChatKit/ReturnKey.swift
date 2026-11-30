import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Return in a message box, with a hardware keyboard: it sends, and so does Command-Return; Shift-Return (and
/// Option-Return) starts a new line, as in the chat apps Jai uses (2026-11-12: "on an iPad … I can't hit Enter or
/// Command + Enter"). The on-screen keyboard's return key is not a hardware key: it keeps starting a new line, and the
/// send button sends.
public enum ReturnKey: Equatable, Sendable {
    case send
    case newLine

    /// The modifiers held with Return.
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let shift = Self(rawValue: 1 << 0)
        public static let option = Self(rawValue: 1 << 1)
        public static let command = Self(rawValue: 1 << 2)
        public static let control = Self(rawValue: 1 << 3)
    }

    public static func action(_ modifiers: Modifiers) -> Self {
        modifiers.contains(.shift) || modifiers.contains(.option) ? .newLine : .send
    }
}

extension ReturnKey.Modifiers {
    init(_ modifiers: EventModifiers) {
        self = []
        if modifiers.contains(.shift) { insert(.shift) }
        if modifiers.contains(.option) { insert(.option) }
        if modifiers.contains(.command) { insert(.command) }
        if modifiers.contains(.control) { insert(.control) }
    }
}

extension View {
    /// The Mac's Return in a message field (`ReturnKey`): Return, numpad Enter and Command-Return send; Shift-Return
    /// and Option-Return start a new line at the cursor. The phone's field takes its keys itself (`ChatTextView`).
    public func sendsOnReturn(_ send: @escaping () -> Void) -> some View {
        #if os(macOS)
        onKeyPress(keys: [.return, KeyEquivalent("\u{3}")], phases: .down) { press in
            // While a word is being composed (Japanese, Chinese), Return confirms it: the field keeps it.
            if (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true {
                return .ignored
            }
            switch ReturnKey.action(ReturnKey.Modifiers(press.modifiers)) {
            case .send:
                send()
                return .handled
            case .newLine:
                // As Option-Return does, at the cursor: the field takes a bare Shift-Return as Return.
                NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                return .handled
            }
        }
        #else
        self
        #endif
    }
}

/// Tracks the brief window after a Return/Enter send in which `SessionComposer` keeps keyboard focus in the field,
/// even if a host's `send` closure clears its focus binding or the post-send view update drops first responder.
/// Any later explicit dismissal (Escape, clicking or tapping outside, scrolling) runs once the window is closed and
/// releases focus cleanly.
struct ComposerReturnFocus: Equatable, Sendable {
    private(set) var generation: UInt64 = 0
    private(set) var isPreserving = false

    /// Starts a preservation window for a Return/Enter send and returns its generation token.
    mutating func beginSend() -> UInt64 {
        generation &+= 1
        isPreserving = true
        return generation
    }

    /// Whether a focus drop occurring right now falls inside the active Return/Enter preservation window.
    /// Does not close the window early because SwiftUI's `@FocusState` change and UIKit/AppKit's actual responder
    /// resign can arrive in separate turns after a single `send()`.
    var shouldRestoreOnFocusLoss: Bool {
        isPreserving
    }

    /// Closes the window for `token` after the post-send update settles.
    /// Returns `true` if this send's window was still open so a fallback focus check should run.
    mutating func finish(generation token: UInt64) -> Bool {
        guard generation == token else {
            return false
        }
        let wasPreserving = isPreserving
        isPreserving = false
        return wasPreserving
    }

    /// Whether a deferred restore scheduled for `token` is still valid.
    func isCurrent(generation token: UInt64) -> Bool {
        generation == token
    }

    /// Cancels any in-flight preservation or pending restore (for example when the composer disappears).
    mutating func cancel() {
        generation &+= 1
        isPreserving = false
    }
}
