import AgentChatKit
import SwiftUI

/// A test-only reconstruction of the PR description's measured geometry on a landscape iPad.
/// Each placement adds one real ancestor, with the same Markdown, dynamic type, width and screen position.
struct DemoMarkdownSelectionDiagnostic: View {
    enum Placement: Equatable {
        case bareLeading, bareOffset
        case paddingOnly, paddingBackground, paddingBackgroundClip, paddingBackgroundStroke, paddingClip
        case card, scroll, scrollOffset, lazy, lazyOffset

        var hasCard: Bool {
            self != .bareLeading && self != .bareOffset
        }

        var initialOffset: CGFloat {
            self == .scrollOffset || self == .lazyOffset ? 400 : 0
        }
    }

    let placement: Placement
    @Environment(\.chatTheme) private var theme
    @State private var copied = ""
    @State private var scrollPosition = ScrollPosition()
    private let textWidth: CGFloat = 754
    private let textTop: CGFloat = 620
    private let headingHeight: CGFloat = 36
    private let spacing: CGFloat = 8
    private let cardInset: CGFloat = 12

    private static let markdown = "When a payment fails, checkout now shows **Try again** instead of a dead end. "
        + "The retry calls `retryPayment`, which the server treats as the same payment.\n\n"
        + "- ☑︎ Tested with a declined test card\n- ☐ Tested on a slow network\n\nFixes WEB-31"

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let frame = geometry.frame(in: .global)
                let inset = placement.hasCard ? cardInset : 0
                let textLeft: CGFloat = placement == .bareLeading ? 24 : 466
                let left = max(0, textLeft - frame.minX - inset)
                let top = max(0, textTop - frame.minY - headingHeight - spacing - inset)
                content(top: top, left: left)
            }
            TextField("Paste copied text", text: $copied)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 754)
                .padding(12)
                .accessibilityIdentifier("markdown-selection-paste")
        }
        .background(theme.groundPage)
        .navigationTitle("Markdown selection")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .dynamicTypeSize(.accessibility1)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text("What this does")
                .font(.footnote.weight(.semibold))
                .frame(height: headingHeight, alignment: .leading)
            MarkdownText(Self.markdown, headingFont: .footnote.weight(.semibold), onCheckbox: { _, _ in })
                .font(.footnote)
                .lineSpacing(3)
        }
        .frame(width: textWidth, alignment: .leading)
    }

    @ViewBuilder private var descriptionCard: some View {
        switch placement {
        case .bareLeading, .bareOffset:
            description
        case .paddingOnly:
            description.padding(cardInset)
        case .paddingBackground:
            description.padding(cardInset)
                .background(theme.groundCard)
        case .paddingBackgroundClip:
            description.padding(cardInset)
                .background(theme.groundCard)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
        case .paddingBackgroundStroke:
            description.padding(cardInset)
                .background(theme.groundCard)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 0.5))
        case .paddingClip:
            description.padding(cardInset)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
        case .card, .scroll, .scrollOffset, .lazy, .lazyOffset:
            description
                .padding(cardInset)
                .background(theme.groundCard)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 0.5))
        }
    }

    @ViewBuilder private func content(top: CGFloat, left: CGFloat) -> some View {
        switch placement {
        case .scroll, .scrollOffset:
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: top + placement.initialOffset)
                    descriptionCard.padding(.leading, left)
                    Color.clear.frame(height: 500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .onAppear { scrollPosition.scrollTo(y: placement.initialOffset) }
        case .lazy, .lazyOffset:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: top + placement.initialOffset)
                        descriptionCard.padding(.leading, left)
                    }
                    Color.clear.frame(height: 500)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scrollPosition)
            .onAppear { scrollPosition.scrollTo(y: placement.initialOffset) }
        case .bareLeading, .bareOffset, .card, .paddingOnly, .paddingBackground, .paddingBackgroundClip,
             .paddingBackgroundStroke, .paddingClip:
            descriptionCard
                .padding(.top, top)
                .padding(.leading, left)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
