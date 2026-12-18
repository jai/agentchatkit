@testable import AgentChatKit
import Testing

struct ComposerSendTapTests {
    @Test(arguments: [0.1, 0.3, 0.35, 0.4, 0.45, 0.499])
    func aPressShorterThanTheMenusThresholdSends(duration: Double) {
        #expect(ComposerSendTap.accepts(duration: duration))
    }

    @Test(arguments: [0.5, 0.55, 1.2, 2.0])
    func aPressAsLongAsTheMenusThresholdNeverSends(duration: Double) {
        #expect(!ComposerSendTap.accepts(duration: duration))
    }

    @Test func aMissingOrReversedTouchIntervalNeverSends() {
        #expect(!ComposerSendTap.accepts(duration: 0))
        #expect(!ComposerSendTap.accepts(duration: -0.1))
    }
}
