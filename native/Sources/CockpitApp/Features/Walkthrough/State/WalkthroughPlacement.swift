import Foundation

/// Keep contextual help on screen and outside the control it explains.
package struct WalkthroughPlacement {
  package enum Edge { case top, bottom, leading, trailing }
  package let frame: CGRect
  package let arrow: Edge?
  package let arrowPoint: CGPoint?

  package static func resolve(target: CGRect?, viewport: CGSize, card: CGSize, centered: Bool) -> Self {
    let margin: CGFloat = 20
    let bounds = CGRect(origin: .zero, size: viewport).insetBy(dx: margin, dy: margin)
    let width = min(card.width, bounds.width)
    let height = min(card.height, bounds.height)
    func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
      max(low, min(value, max(low, high)))
    }
    if centered {
      return Self(frame: CGRect(x: (viewport.width - width) / 2,
        y: (viewport.height - height) / 2, width: width, height: height), arrow: nil, arrowPoint: nil)
    }
    if let target, !target.isEmpty, target.intersects(CGRect(origin: .zero, size: viewport)) {
      let gap: CGFloat = 18
      let x = clamp(target.midX - width / 2, bounds.minX, bounds.maxX - width)
      let y = clamp(target.midY - height / 3, bounds.minY, bounds.maxY - height)
      let below = (CGRect(x: x, y: target.maxY + gap, width: width, height: height), Edge.top)
      let above = (CGRect(x: x, y: target.minY - gap - height, width: width, height: height), Edge.bottom)
      let right = (CGRect(x: target.maxX + gap, y: y, width: width, height: height), Edge.leading)
      let left = (CGRect(x: target.minX - gap - width, y: y, width: width, height: height), Edge.trailing)
      let candidates = target.midX < 280 && target.width < 300
        ? [right, below, above, left] : [below, above, left, right]
      for (frame, edge) in candidates where bounds.contains(frame) && !frame.intersects(target) {
        let point: CGPoint
        switch edge {
        case .top, .bottom:
          point = CGPoint(x: clamp(target.midX, frame.minX + 24, frame.maxX - 24),
            y: edge == .top ? frame.minY - 4 : frame.maxY + 4)
        case .leading, .trailing:
          point = CGPoint(x: edge == .leading ? frame.minX - 4 : frame.maxX + 4,
            y: clamp(target.midY, frame.minY + 24, frame.maxY - 24))
        }
        return Self(frame: frame, arrow: edge, arrowPoint: point)
      }
    }
    return Self(frame: CGRect(x: bounds.maxX - width, y: bounds.maxY - height,
      width: width, height: height), arrow: nil, arrowPoint: nil)
  }
}
