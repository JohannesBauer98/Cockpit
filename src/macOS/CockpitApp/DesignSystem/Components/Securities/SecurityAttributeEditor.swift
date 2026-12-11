import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct SecurityAttributeEditor: View {
  @Binding package var draft: SecurityAttributeDraft
  package let currency: String
  struct FormState {
    var selected = ""
    var name = ""
    var kind = "limit"
    var defining = false
    var error: String?
  }

  @Binding var form: FormState

  package var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(L10n.text("Price Limits and Reminders"))
        .font(.headline).accessibilityAddTraits(.isHeader)
      if !draft.definitions.isEmpty {
        Picker(L10n.text("Attribute"), selection: $form.selected) {
          Text(L10n.text("Please select")).tag("")
          ForEach(draft.definitions) { item in Text(item.name).tag(item.id) }
        }
        if let definition = draft.definitions.first(where: { $0.id == form.selected }) {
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
      DisclosureGroup(L10n.text("Define New Attribute"), isExpanded: $form.defining) {
        TextField(L10n.text("Attribute Name"), text: $form.name)
        Picker(L10n.text("Type"), selection: $form.kind) {
          Text(L10n.text("Price Limit")).tag("limit")
          Text(L10n.text("Reminder")).tag("date")
        }
        Button(L10n.text("Add Attribute"), action: add).disabled(
          WorkbenchFormat.trimmed(form.name).isEmpty)
      }
      if let error = form.error { Text(error).foregroundStyle(.red).font(.caption) }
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
      form.selected = try draft.addDefinition(name: form.name, kind: form.kind)
      form.error = nil
      form.name = ""
    } catch let failure { form.error = failure.localizedDescription }
  }

  init(draft: Binding<SecurityAttributeDraft>, currency: String, form: Binding<FormState>) {
    self._form = form
    self._draft = draft
    self.currency = currency
  }
}
