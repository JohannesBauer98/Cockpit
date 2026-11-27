import SwiftUI

package struct AllocationRingLayout<Ring: View, Legend: View>: View {
  private let minimumHeight: CGFloat?
  private let minimumLegendWidth: CGFloat
  @ViewBuilder private let ring: () -> Ring
  @ViewBuilder private let legend: () -> Legend

  package init(
    minimumHeight: CGFloat? = nil, minimumLegendWidth: CGFloat = 170,
    @ViewBuilder ring: @escaping () -> Ring, @ViewBuilder legend: @escaping () -> Legend
  ) {
    self.minimumHeight = minimumHeight
    self.minimumLegendWidth = minimumLegendWidth
    self.ring = ring
    self.legend = legend
  }

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 18) {
        ring().frame(width: 210)
        legend().frame(minWidth: minimumLegendWidth)
      }
      .frame(minHeight: minimumHeight)
      VStack(spacing: 16) {
        ring().frame(maxWidth: 224)
        legend()
      }
    }
  }
}
