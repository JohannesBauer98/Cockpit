import Foundation

package struct EditableItem<Row>: Identifiable {
  package let id = UUID()
  package let row: Row?

  package init(row: Row? = nil) {
    self.row = row
  }
}
