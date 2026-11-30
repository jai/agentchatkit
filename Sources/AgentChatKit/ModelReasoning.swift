import SwiftUI

/// A chat's model and reasoning as the host holds them, and the models it can run: what `ModelReasoningChip` shows.
public struct ModelReasoning: Equatable, Sendable {
    public struct Model: Equatable, Sendable, Identifiable {
        public var id: String
        /// Its name in the Model picker.
        public var label: String
        /// Its name on the chip, where shorter than `label` ("Opus 5.5" for "Claude Opus 5.5").
        public var short: String?
        /// Optional short hint shown under `label` in the Model picker (for example, speed or capability).
        public var detail: String?
        /// Its reasoning levels: empty for a model without them (Haiku); `nil` where the host doesn't know them.
        public var efforts: [Effort]?

        public init(id: String, label: String, short: String? = nil, efforts: [Effort]?) {
            self.id = id
            self.label = label
            self.short = short
            detail = nil
            self.efforts = efforts
        }

        public init(id: String, label: String, short: String? = nil, detail: String?, efforts: [Effort]?) {
            self.id = id
            self.label = label
            self.short = short
            self.detail = detail
            self.efforts = efforts
        }
    }

    public struct Effort: Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String

        public init(id: String, label: String) {
            self.id = id
            self.label = label
        }
    }

    /// A pick in the chip's menu, for the host to set.
    public enum Pick: Equatable, Sendable {
        case model(String)
        case effort(String)
    }

    public var models: [Model]
    public var model: String?
    public var effort: String?
    public var fast: Bool

    public init(models: [Model], model: String?, effort: String?, fast: Bool = false) {
        self.models = models
        self.model = model
        self.effort = effort
        self.fast = fast
    }

    public var current: Model? {
        models.first { $0.id == model }
    }

    /// The current model's levels: empty where it has none or the host doesn't know them, and the Reasoning picker
    /// isn't shown.
    public var efforts: [Effort] {
        current?.efforts ?? []
    }

    /// Whether the harness offers more than one model to switch between.
    public var canPickModel: Bool {
        models.count > 1
    }

    /// Whether the current model offers more than one reasoning level to switch between.
    public var canPickEffort: Bool {
        efforts.count > 1
    }

    /// Whether the chip has at least one model or reasoning choice the user can change.
    public var canPick: Bool {
        canPickModel || canPickEffort
    }

    /// The chip's words: "Opus · high", with "fast" after them while fast mode is on, and no level for a model
    /// without them. `nil`, and no chip, with no model choices or no current model.
    public var chip: String? {
        guard !models.isEmpty, let model else {
            return nil
        }
        let name = current.map { $0.short ?? $0.label } ?? model
        let level: String? = switch current?.efforts {
        case let .some(levels): levels.first { $0.id == effort }?.label.lowercased()
        case .none: effort
        }
        return [name, level, fast ? "fast" : nil].compactMap(\.self).joined(separator: " · ")
    }

    /// Returns a copy with `pick` applied within the harness's offered models and reasoning levels. Switching to a
    /// model that doesn't support the previous effort clears it when the model has no levels, uses `defaultEffort` when
    /// valid for the new model, clamps along the previous model's ordered effort scale, or falls back to the last level.
    public func applying(_ pick: Pick, defaultEffort: String? = nil) -> ModelReasoning {
        var copy = self
        copy.apply(pick, defaultEffort: defaultEffort)
        return copy
    }

    /// Applies `pick` in place within the harness's offered models and reasoning levels.
    public mutating func apply(_ pick: Pick, defaultEffort: String? = nil) {
        switch pick {
        case let .model(id):
            guard let nextModel = models.first(where: { $0.id == id }) else {
                return
            }
            let previousEfforts = current?.efforts
            let previousEffort = effort
            model = id
            switch nextModel.efforts {
            case .none:
                break
            case let .some(levels) where levels.isEmpty:
                effort = nil
            case let .some(levels):
                if let previousEffort, levels.contains(where: { $0.id == previousEffort }) {
                    effort = previousEffort
                } else if let defaultEffort, levels.contains(where: { $0.id == defaultEffort }) {
                    effort = defaultEffort
                } else if let previousEffort,
                          let previousIndex = previousEfforts?.firstIndex(where: { $0.id == previousEffort }) {
                    effort = levels[min(previousIndex, levels.count - 1)].id
                } else {
                    effort = levels.last?.id
                }
            }
        case let .effort(id):
            if let levels = current?.efforts {
                guard levels.contains(where: { $0.id == id }) else {
                    return
                }
            }
            effort = id
        }
    }
}

/// The model and reasoning a reply box offers (`SessionComposer`'s `modelPicker`): the host's `options` as it holds
/// them, and `pick`, which sets a pick and returns once the host holds the answer. The chip never shows a pick before
/// the host does: it shows the `options` passed after `pick` returns. A thrown error shows beside the chip until the
/// next pick.
public struct ModelPicker {
    public let options: ModelReasoning
    public let pick: @MainActor (ModelReasoning.Pick) async throws -> Void

    public init(options: ModelReasoning, pick: @escaping @MainActor (ModelReasoning.Pick) async throws -> Void) {
        self.options = options
        self.pick = pick
    }

    /// A picker whose host handles picks synchronously without failing.
    public init(options: ModelReasoning, onPick: @escaping @MainActor (ModelReasoning.Pick) -> Void) {
        self.options = options
        pick = { onPick($0) }
    }

    /// A picker backed by a host binding: picks apply immediately through `ModelReasoning.applying(_:defaultEffort:)`.
    public init(options: Binding<ModelReasoning>, defaultEffort: String? = nil) {
        self.options = options.wrappedValue
        pick = { choice in
            options.wrappedValue = options.wrappedValue.applying(choice, defaultEffort: defaultEffort)
        }
    }
}

/// A chat's model and reasoning by its reply box: "Opus · high", with "fast" while fast mode is on. A tap opens the
/// Model and Reasoning pickers; a model with at most one level has no Reasoning section, and a single fixed model with
/// at most one level renders as a quiet non-interactive label. While a pick is on its way the chip waits, with a
/// spinner, for the host's answer. No model choices, no chip.
public struct ModelReasoningChip: View {
    @Environment(\.chatTheme) private var theme
    public let picker: ModelPicker
    @State private var isSetting = false
    @State private var failure: String?

    public init(picker: ModelPicker) {
        self.picker = picker
    }

    public var body: some View {
        if let chip = picker.options.chip {
            HStack(spacing: ChatSpace.sm) {
                if picker.options.canPick {
                    SteadyMenu(
                        picker.options,
                        look: ChipFace.Look(words: chip, isSetting: isSetting, isInteractive: true),
                        perform: { pick in Task { await set(pick) } },
                        rows: { ModelReasoningRows(options: $0, choose: $1) },
                        face: { ChipFace(look: $0) }
                    )
                    .modifier(ChipStyle())
                    .disabled(isSetting)
                    .accessibilityLabel("Model and reasoning: \(chip)")
                    .accessibilityIdentifier("modelReasoningChip")
                } else {
                    ChipFace(look: ChipFace.Look(words: chip, isSetting: false, isInteractive: false))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Model and reasoning: \(chip)")
                        .accessibilityIdentifier("modelReasoningChip")
                }
                if let failure {
                    Text(failure)
                        .font(theme.font(.caption))
                        .foregroundStyle(theme.toneBad)
                        .lineLimit(1)
                }
            }
        }
    }

    private func set(_ pick: ModelReasoning.Pick) async {
        isSetting = true
        failure = nil
        defer { isSetting = false }
        do {
            try await picker.pick(pick)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Empty, so the same at each redraw (`AttachStyle`).
private struct ChipStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

/// The chip itself: its words, a subtle chevron when interactive, and a spinner while a pick is on its way.
private struct ChipFace: View {
    struct Look: Equatable {
        let words: String
        let isSetting: Bool
        let isInteractive: Bool
    }

    @Environment(\.chatTheme) private var theme
    let look: Look

    var body: some View {
        HStack(spacing: ChatSpace.xs) {
            Text(look.words)
                .multilineTextAlignment(.leading)
            if look.isSetting {
                ProgressView()
                    .controlSize(.mini)
            } else if look.isInteractive {
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
        }
        .font(theme.font(.caption2).weight(.semibold))
        .foregroundStyle(theme.inkQuiet)
        .padding(.horizontal, ChatSpace.sm)
        .padding(.vertical, ChatSpace.xs)
        .background(theme.groundFill, in: .capsule)
        .contentShape(.capsule)
    }
}

/// The chip's menu: the models (when more than one), and the model's levels (when more than one).
private struct ModelReasoningRows: View {
    let options: ModelReasoning
    let choose: (ModelReasoning.Pick) -> Void

    var body: some View {
        if options.canPickModel {
            Section("Model") {
                ForEach(options.models) { model in
                    Toggle(isOn: selected(model.id, held: options.model, pick: ModelReasoning.Pick.model)) {
                        Text(model.label)
                        if let detail = model.detail, !detail.isEmpty {
                            Text(detail)
                        }
                    }
                }
            }
        }
        if options.canPickEffort {
            Section("Reasoning") {
                ForEach(options.efforts) { effort in
                    Toggle(isOn: selected(effort.id, held: options.effort, pick: ModelReasoning.Pick.effort)) {
                        Text(effort.label)
                    }
                }
            }
        }
    }

    private func selected(
        _ id: String, held: String?, pick: @escaping (String) -> ModelReasoning.Pick
    ) -> Binding<Bool> {
        Binding(get: { held == id }, set: { isOn in
            if isOn, held != id {
                choose(pick(id))
            }
        })
    }
}
