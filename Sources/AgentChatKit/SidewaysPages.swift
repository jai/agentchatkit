import SwiftUI

/// Its content on pages as wide as the place it has, read sideways. The content is offered that width, as in any other
/// place, and says how many pages it takes by how wide it is.
///
/// A scroll view alone offers its content no width along its own axis, and tells it only once it has its place. That is
/// too late for a table, which has to say before how tall it is. The height it is offered does get to the content. So
/// while it is asked for its size, the width goes in as a height that nothing has.
struct SidewaysPages<Content: View>: View {
    @ViewBuilder let content: Content
    /// How wide its place is, once it has one.
    @State private var width: CGFloat?

    var body: some View {
        AsksWithItsWidth {
            ScrollView(.horizontal, showsIndicators: false) {
                OffersThatWidth(width: width) { content }
            }
            .scrollTargetBehavior(.paging)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .contentMargins(.all, 0, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        }
    }
}

/// Taller than anything there is.
private let beyond: CGFloat = 1_000_000

/// Around the scroll view.
private struct AsksWithItsWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = beyond + (proposal.width ?? .infinity)
        return subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// In the scroll view.
private struct OffersThatWidth: Layout {
    /// `nil` until the scroll view has its place: then it is as wide as it was last asked.
    let width: CGFloat?

    func makeCache(subviews: Subviews) -> CGFloat { 0 }
    func updateCache(_ lastAsked: inout CGFloat, subviews: Subviews) {}

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache lastAsked: inout CGFloat) -> CGSize {
        subviews[0].sizeThatFits(offer(proposal, &lastAsked))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache lastAsked: inout CGFloat
    ) {
        subviews[0].place(at: bounds.origin, proposal: offer(proposal, &lastAsked))
    }

    private func offer(_ proposal: ProposedViewSize, _ lastAsked: inout CGFloat) -> ProposedViewSize {
        if let height = proposal.height, height >= beyond {
            lastAsked = height - beyond
            return ProposedViewSize(width: lastAsked, height: nil)
        }
        return ProposedViewSize(width: width ?? lastAsked, height: nil)
    }
}
