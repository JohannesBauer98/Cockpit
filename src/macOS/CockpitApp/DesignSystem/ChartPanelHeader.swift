import SwiftUI

/// A chart card's summary on the leading edge and controls on the trailing edge.
/// When they no longer fit together, the same controls sit directly under the summary.
package struct ChartPanelHeader<Heading: View, Controls: View>: View {
  @ViewBuilder private let heading: () -> Heading
  @ViewBuilder private let controls: () -> Controls

  package init(
    @ViewBuilder heading: @escaping () -> Heading,
    @ViewBuilder controls: @escaping () -> Controls
  ) {
    self.heading = heading
    self.controls = controls
  }

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 14) {
        heading().fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 4)
        controls().fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: 10) {
        heading()
        controls()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
