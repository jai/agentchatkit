@testable import AgentChatKit
import Testing

struct ComposerSendTapTests {
    @Test func aShortTapSends() {
        #expect(ComposerSendTap.accepts(duration: 0.1))
        #expect(ComposerSendTap.accepts(duration: 0.3))
        #expect(ComposerSendTap.accepts(duration: 0.349))
    }

    @Test(arguments: [0.35, 0.4, 0.45, 0.5, 0.55, 1.2, 2.0])
    func aPressNearOrLongerThanTheMenusThresholdNeverSends(duration: Double) {
        #expect(!ComposerSendTap.accepts(duration: duration))
    }

    @Test func aMissingOrReversedTouchIntervalNeverSends() {
        #expect(!ComposerSendTap.accepts(duration: 0))
        #expect(!ComposerSendTap.accepts(duration: -0.1))
    }
}
