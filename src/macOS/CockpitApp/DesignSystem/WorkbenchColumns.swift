import SwiftUI

/// Moves the second child below the first on narrow windows without recreating either view.
/// Wrap multi-view content in a stack: this layout expects exactly two children.
/// With equal heights, both children must be able to fill the proposed row height.
package struct WorkbenchColumns: Layout {
  package var minimumPrimaryWidth: CGFloat
  package var secondaryWidth: CGFloat
  package var spacing: CGFloat
  package var primaryWidth: CGFloat?
  package var equalHeights: Bool
  package var equalWidths: Bool

  package init(
    minimumPrimaryWidth: CGFloat = 540, secondaryWidth: CGFloat = 300,
    spacing: CGFloat = 14, primaryWidth: CGFloat? = nil, equalHeights: Bool = false, equalWidths: Bool = false
  ) {
    self.minimumPrimaryWidth = minimumPrimaryWidth
    self.secondaryWidth = secondaryWidth
    self.spacing = spacing
    self.primaryWidth = primaryWidth
    self.equalHeights = equalHeights
    self.equalWidths = equalWidths
  }

  private func proposals(_ proposal: ProposedViewSize)
    -> (primary: ProposedViewSize, secondary: ProposedViewSize, horizontal: Bool, width: CGFloat)
  {
    let preferredWidth = (equalWidths ? 2 * max(minimumPrimaryWidth, secondaryWidth) : minimumPrimaryWidth + secondaryWidth)
      + spacing
    let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? preferredWidth
    let height = proposal.height.flatMap { $0.isFinite ? max(0, $0) : nil }
    let horizontal = width >= preferredWidth
    let firstWidth = horizontal
      ? (equalWidths ? (width - spacing) / 2 : primaryWidth ?? (width - secondaryWidth - spacing)) : width
    let secondWidth = horizontal ? width - firstWidth - spacing : width
    // Unbounded pages keep their natural height. Bounded directories share the
    // remaining height between their table and their stacked inspector.
    let firstHeight = horizontal ? height : height.map { max(0, $0 - spacing) * 0.6 }
    let secondHeight = horizontal ? height : height.map { max(0, $0 - spacing) * 0.4 }
    return (
      ProposedViewSize(width: firstWidth, height: firstHeight),
      ProposedViewSize(width: secondWidth, height: secondHeight), horizontal, width
    )
  }

  package func sizeThatFits(
    proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) -> CGSize {
    guard subviews.count == 2 else { return .zero }
    let layout = proposals(proposal)
    let first = subviews[0].sizeThatFits(layout.primary)
    let second = subviews[1].sizeThatFits(layout.secondary)
    return CGSize(
      width: layout.width,
      height: layout.horizontal
        ? max(first.height, second.height) : first.height + spacing + second.height)
  }

  package func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard subviews.count == 2 else { return }
    let layout = proposals(ProposedViewSize(width: bounds.width, height: proposal.height))
    let first = subviews[0].sizeThatFits(layout.primary)
    var primary = layout.primary
    var secondary = layout.secondary
    if layout.horizontal, equalHeights {
      primary.height = bounds.height
      secondary.height = bounds.height
    }
    subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: primary)
    subviews[1].place(
      at: CGPoint(
        x: layout.horizontal ? bounds.minX + (layout.primary.width ?? 0) + spacing : bounds.minX,
        y: layout.horizontal ? bounds.minY : bounds.minY + first.height + spacing),
      anchor: .topLeading, proposal: secondary)
  }
}
