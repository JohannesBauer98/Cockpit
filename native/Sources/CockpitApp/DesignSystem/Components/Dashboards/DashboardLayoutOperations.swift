import AppContracts
import AppInterface
import PortfolioCore

package struct DashboardPosition: Hashable, Sendable {
  package let column: Int
  package let widget: Int

  package init(column: Int, widget: Int) {
    self.column = column
    self.widget = widget
  }
}
