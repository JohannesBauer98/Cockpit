import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct EditableItem<Row>: Identifiable {
  package let id = UUID()
  package let row: Row?

  package init(row: Row? = nil) {
    self.row = row
  }
}
