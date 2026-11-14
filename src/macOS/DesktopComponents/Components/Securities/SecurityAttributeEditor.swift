import DesignSystem
import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct SecurityAttributeEditor: View {
  @Binding package var draft: SecurityAttributeDraft
  package let currency: String
  @State private var selected = ""
  @State private var name = ""
  @State private var kind = "limit"
  @State private var error: String?

  package var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(L10n.text("Price Limits and Reminders"))
        .font(.headline).accessibilityAddTraits(.isHeader)
      if !draft.definitions.isEmpty {
        Picker(L10n.text("Attribute"), selection: $selected) {
          Text(L10n.text("Please select")).tag("")
          ForEach(draft.definitions) { item in Text(item.name).tag(item.id) }
        }
        if let definition = draft.definitions.first(where: { $0.id == selected }) {
          Toggle(L10n.text("Set Value for This Security"), isOn: field(definition.id, \.enabled))
          if draft.entry(definition.id).enabled {
            if definition.kind == "date" {
              DatePicker(
                L10n.text("Reminder"), selection: field(definition.id, \.date),
                displayedComponents: .date
              )
            } else {
              Picker(L10n.text("Price Condition"), selection: field(definition.id, \.operation)) {
                Text(L10n.text("Greater Than")).tag(DashboardLimitOperator.greater)
                Text(L10n.text("Greater Than or Equal To")).tag(
                  DashboardLimitOperator.greaterOrEqual)
                Text(L10n.text("Less Than")).tag(DashboardLimitOperator.smaller)
                Text(L10n.text("Less Than or Equal To")).tag(DashboardLimitOperator.smallerOrEqual)
              }
              TextField(
                L10n.text("Price Limit in %@", currency), text: field(definition.id, \.limit))
            }
          }
        }
      }
      DisclosureGroup(L10n.text("Define New Attribute")) {
        TextField(L10n.text("Attribute Name"), text: $name)
        Picker(L10n.text("Type"), selection: $kind) {
          Text(L10n.text("Price Limit")).tag("limit")
          Text(L10n.text("Reminder")).tag("date")
        }
        Button(L10n.text("Add Attribute"), action: add).disabled(
          WorkbenchFormat.trimmed(name).isEmpty)
      }
      if let error { Text(error).foregroundStyle(.red).font(.caption) }
    }
  }

  private func field<Value>(
    _ id: String, _ key: WritableKeyPath<SecurityAttributeDraft.Entry, Value>
  ) -> Binding<Value> {
    Binding(
      get: { draft.entry(id)[keyPath: key] },
      set: { value in
        draft.update(id) { $0[keyPath: key] = value }
      })
  }

  private func add() {
    do {
      selected = try draft.addDefinition(name: name, kind: kind)
      error = nil
      name = ""
    } catch let failure { error = failure.localizedDescription }
  }

  package init(draft: Binding<SecurityAttributeDraft>, currency: String) {
    self._draft = draft
    self.currency = currency
  }
}
