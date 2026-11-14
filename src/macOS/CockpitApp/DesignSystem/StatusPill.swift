import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct StatusPill: View {
  package let active: Bool
  private let title: String

  package var body: some View {
    Text(title).font(.caption2.weight(.medium))
      .foregroundStyle(active ? WorkbenchStyle.teal : Color.secondary)
      .padding(.horizontal, 5).padding(.vertical, 2)
      .background(
        (active ? WorkbenchStyle.teal : Color.secondary).opacity(0.11),
        in: RoundedRectangle(cornerRadius: 4))
  }

  package init(active: Bool, title: String? = nil) {
    self.active = active
    self.title = title ?? (active ? L10n.text("Active") : L10n.text("Inactive"))
  }
}
