import SwiftUI

/// The parts of the panel from top to bottom. When they are higher than the screen allows, the middle one gives way, and
/// scrolls, so that the status at the top and Quit at the bottom are always there.
struct PanelStack: Layout {
    let mostHeight: CGFloat
    let spacing: CGFloat

    private static let middle = 1

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: heights(of: subviews, width: width).reduce(0, +) + gaps(between: subviews))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var y = bounds.minY
        for (subview, height) in zip(subviews, heights(of: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }

    private func gaps(between subviews: Subviews) -> CGFloat { spacing * CGFloat(max(subviews.count - 1, 0)) }

    private func heights(of subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let whole = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let excess = max(whole.reduce(0, +) + gaps(between: subviews) - mostHeight, 0)
        return whole.enumerated().map { $0 == Self.middle ? max($1 - excess, 0) : $1 }
    }
}
