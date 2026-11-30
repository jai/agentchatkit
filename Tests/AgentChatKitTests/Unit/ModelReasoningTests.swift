@testable import AgentChatKit
import SwiftUI
import Testing

/// The chip by the reply box (`ModelReasoningChip`), on Agent Pager's fixtures for an Orca chat: Opus at high.
struct ModelReasoningTests {
    private static let levels: [ModelReasoning.Effort] = [
        .init(id: "low", label: "Low"), .init(id: "medium", label: "Medium"), .init(id: "high", label: "High"),
        .init(id: "xhigh", label: "Extra high"), .init(id: "max", label: "Max"),
    ]

    private static let threeLevels: [ModelReasoning.Effort] = [
        .init(id: "low", label: "Low"), .init(id: "medium", label: "Medium"), .init(id: "high", label: "High"),
    ]

    private static func options(_ model: String?, _ effort: String?, fast: Bool = false) -> ModelReasoning {
        ModelReasoning(
            models: [
                .init(id: "opus", label: "Opus", efforts: levels),
                .init(id: "sonnet", label: "Sonnet", efforts: levels),
                .init(id: "haiku", label: "Haiku", efforts: []),
                .init(id: "claude-opus-5-5", label: "Claude Opus 5.5", short: "Opus 5.5", efforts: nil),
            ],
            model: model, effort: effort, fast: fast
        )
    }

    @Test func theChipSaysTheModelAndItsLevel() {
        #expect(Self.options("opus", "high").chip == "Opus · high")
        #expect(Self.options("sonnet", "xhigh").chip == "Sonnet · extra high")
    }

    @Test func fastModeComesAfterThem() {
        #expect(Self.options("opus", "high", fast: true).chip == "Opus · high · fast")
    }

    @Test func aModelWithoutLevelsHasNoReasoning() {
        let haiku = Self.options("haiku", nil)
        #expect(haiku.chip == "Haiku")
        #expect(haiku.efforts.isEmpty)
        #expect(!haiku.canPickEffort)
        #expect(haiku.canPickModel)
        #expect(haiku.canPick)
        #expect(Self.options("opus", "high").efforts.count == 5)
    }

    @Test func aModelWhoseLevelsArentKnownShowsTheLevelAsHeldAndItsShortName() {
        let options = Self.options("claude-opus-5-5", "high")
        #expect(options.chip == "Opus 5.5 · high")
        #expect(options.efforts.isEmpty)
        #expect(!options.canPickEffort)
    }

    @Test func aModelNotInTheChoicesShowsItsID() {
        #expect(Self.options("gpt-5", nil).chip == "gpt-5")
    }

    @Test func noChoicesOrNoModelIsNoChip() {
        let empty = ModelReasoning(models: [], model: "opus", effort: "high")
        #expect(empty.chip == nil)
        #expect(!empty.canPick)
        #expect(!empty.canPickModel)
        #expect(!empty.canPickEffort)
        #expect(Self.options(nil, nil).chip == nil)
    }

    @Test func singleEffortHidesReasoningPickerWhileKeepingChipLabel() {
        let singleEffort = [ModelReasoning.Effort(id: "low", label: "Low")]
        let options = ModelReasoning(
            models: [
                .init(id: "opus", label: "Claude Opus 5.5", short: "Opus 5.5", efforts: singleEffort),
                .init(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", efforts: singleEffort),
            ],
            model: "opus", effort: "low"
        )
        #expect(options.chip == "Opus 5.5 · low")
        #expect(options.canPickModel)
        #expect(!options.canPickEffort)
        #expect(options.canPick)
    }

    @Test func singleModelWithMultipleEffortsAllowsEffortPickingOnly() {
        let options = ModelReasoning(
            models: [.init(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", efforts: Self.threeLevels)],
            model: "sonnet", effort: "medium"
        )
        #expect(options.chip == "Sonnet 5.5 · medium")
        #expect(!options.canPickModel)
        #expect(options.canPickEffort)
        #expect(options.canPick)
    }

    @Test func singleModelWithAtMostOneEffortIsNotInteractive() {
        let fixedOne = ModelReasoning(
            models: [.init(id: "sonnet", label: "Sonnet 5.5", efforts: [.init(id: "medium", label: "Medium")])],
            model: "sonnet", effort: "medium"
        )
        #expect(fixedOne.chip == "Sonnet 5.5 · medium")
        #expect(!fixedOne.canPick)

        let fixedNone = ModelReasoning(
            models: [.init(id: "haiku", label: "Haiku 5.5", efforts: [])],
            model: "haiku", effort: nil
        )
        #expect(fixedNone.chip == "Haiku 5.5")
        #expect(!fixedNone.canPick)
    }

    @Test func switchingModelPreservesSupportedEffortAndClampsUnsupportedEffort() {
        let start = ModelReasoning(
            models: [
                .init(id: "opus", label: "Opus 5.5", efforts: Self.levels),
                .init(id: "sonnet", label: "Sonnet 5.5", efforts: Self.threeLevels),
                .init(id: "haiku", label: "Haiku 5.5", efforts: []),
                .init(id: "high-only", label: "High Only", efforts: [
                    .init(id: "medium", label: "Medium"), .init(id: "high", label: "High"),
                ]),
            ],
            model: "opus", effort: "max"
        )

        // Unsupported high effort clamps to the top of Sonnet's supported scale.
        let clampedToSonnet = start.applying(.model("sonnet"))
        #expect(clampedToSonnet.model == "sonnet")
        #expect(clampedToSonnet.effort == "high")
        #expect(clampedToSonnet.chip == "Sonnet 5.5 · high")

        // Supported effort is preserved across model switch.
        let mediumOpus = start.applying(.effort("medium"))
        #expect(mediumOpus.effort == "medium")
        let keptOnSonnet = mediumOpus.applying(.model("sonnet"))
        #expect(keptOnSonnet.effort == "medium")

        // Unsupported low effort clamps upward to the lowest supported level.
        let lowOpus = start.applying(.effort("low"))
        let clampedUp = lowOpus.applying(.model("high-only"))
        #expect(clampedUp.effort == "medium")

        // Model without efforts clears effort; switching back uses defaultEffort when valid, else last.
        let haiku = keptOnSonnet.applying(.model("haiku"))
        #expect(haiku.model == "haiku")
        #expect(haiku.effort == nil)
        #expect(haiku.chip == "Haiku 5.5")

        let backWithDefault = haiku.applying(.model("sonnet"), defaultEffort: "medium")
        #expect(backWithDefault.effort == "medium")

        let backWithoutDefault = haiku.applying(.model("sonnet"))
        #expect(backWithoutDefault.effort == "high")

        // Default effort is used when switching from unsupported effort if provided.
        let clampedWithDefault = start.applying(.model("sonnet"), defaultEffort: "medium")
        #expect(clampedWithDefault.effort == "medium")
    }

    @Test func applyingStrictlyEnforcesHarnessModelsAndEfforts() {
        let start = ModelReasoning(
            models: [
                .init(id: "sonnet", label: "Sonnet 5.5", efforts: Self.threeLevels),
                .init(id: "haiku", label: "Haiku 5.5", efforts: []),
            ],
            model: "sonnet", effort: "medium"
        )

        // Unlisted model is ignored.
        #expect(start.applying(.model("unknown-model")) == start)

        // Unlisted effort is ignored.
        #expect(start.applying(.effort("max")) == start)

        // Picking an effort on a model with empty efforts is ignored.
        let haiku = start.applying(.model("haiku"))
        #expect(haiku.applying(.effort("low")) == haiku)

        // Model with nil (unknown) efforts keeps or accepts effort directly.
        let unknownEfforts = Self.options("claude-opus-5-5", "high")
        #expect(unknownEfforts.applying(.effort("low")).effort == "low")
        #expect(Self.options("opus", "high").applying(.model("claude-opus-5-5")).effort == "high")
    }

    @Test func modelDetailIsOptionalAndBackwardCompatible() {
        let legacy = ModelReasoning.Model(id: "sonnet", label: "Claude Sonnet 5.5", short: "Sonnet 5.5", efforts: Self.threeLevels)
        #expect(legacy.detail == nil)

        let detailed = ModelReasoning.Model(
            id: "haiku", label: "Claude Haiku 5.5", short: "Haiku 5.5", detail: "Fastest", efforts: []
        )
        #expect(detailed.detail == "Fastest")
    }

    @Test @MainActor func modelPickerConvenienceInitializersApplyPicks() async throws {
        var received: [ModelReasoning.Pick] = []
        let options = Self.options("opus", "high")
        let syncPicker = ModelPicker(options: options) { received.append($0) }
        try await syncPicker.pick(.effort("medium"))
        #expect(received == [.effort("medium")])

        var bound = ModelReasoning(
            models: [
                .init(id: "opus", label: "Opus 5.5", efforts: Self.levels),
                .init(id: "sonnet", label: "Sonnet 5.5", efforts: Self.threeLevels),
            ],
            model: "opus", effort: "max"
        )
        let binding = Binding(get: { bound }, set: { bound = $0 })
        let boundPicker = ModelPicker(options: binding, defaultEffort: "medium")
        try await boundPicker.pick(.model("sonnet"))
        #expect(bound.model == "sonnet")
        #expect(bound.effort == "medium")
    }
}
