import Foundation

enum ComposerSendTap {
    static func accepts(duration: TimeInterval) -> Bool {
        // The menu opens at UIKit's default long press, 500 ms. Any shorter press sends: between the two, a slow press
        // did nothing and left the words in the box (Agent Pager, 2026-12-19).
        duration > 0 && duration < 0.5
    }
}

#if os(iOS)
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// The send menu can fall back to its primary action after a hold. A separate tap checks the actual touch
/// timestamps before it sends anything, even if both touch events reached the main thread late.
struct ComposerSendTapGesture: UIGestureRecognizerRepresentable {
    let send: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> TimedTap {
        let recognizer = TimedTap()
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: TimedTap, context: Context) {
        guard recognizer.state == .ended,
              let duration = recognizer.duration,
              ComposerSendTap.accepts(duration: duration) else {
            return
        }
        // Let UIKit finish the touch before a send changes the composer.
        Task { @MainActor in send() }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        // The native control still needs the same touch to highlight and open its menu.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }

    final class TimedTap: UITapGestureRecognizer {
        private var beganAt: TimeInterval?
        private(set) var duration: TimeInterval?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            beganAt = touches.count == 1 ? touches.first?.timestamp : nil
            super.touchesBegan(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if let beganAt, let endedAt = touches.first?.timestamp, touches.count == 1 {
                duration = endedAt - beganAt
            }
            super.touchesEnded(touches, with: event)
        }

        override func reset() {
            super.reset()
            beganAt = nil
            duration = nil
        }
    }
}
#endif
