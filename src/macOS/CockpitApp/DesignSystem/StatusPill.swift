import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct StatusPill: View {
  package let active: Bool
  private let title: String
  private let tint: Color

  package var body: some View {
    Text(title).font(.caption2.weight(.medium))
      .foregroundStyle(tint)
      .padding(.horizontal, 5).padding(.vertical, 2)
      .background(
        tint.opacity(0.11),
        in: RoundedRectangle(cornerRadius: 4))
  }

  package init(active: Bool, title: String? = nil, tint: Color? = nil) {
    self.active = active
    self.title = title ?? (active ? L10n.text("Active") : L10n.text("Inactive"))
    self.tint = tint ?? (active ? WorkbenchStyle.teal : .secondary)
  }
}
