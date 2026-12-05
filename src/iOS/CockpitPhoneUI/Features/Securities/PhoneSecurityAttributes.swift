import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneSecurityAttributeEditor: View {
  @Binding var draft: SecurityAttributeDraft
  let currency: String
  @State private var selected = ""
  @State private var name = ""
  @State private var kind = "limit"
  @State private var defining = false
  @State private var error: String?

  var body: some View {
    PhoneCard {
      DisclosureGroup(L10n.text("Price Limits and Reminders")) {
        VStack(alignment: .leading, spacing: 12) {
          if !draft.definitions.isEmpty {
            Picker(L10n.text("Attribute"), selection: $selected) {
              Text(L10n.text("Please select")).tag("")
              ForEach(draft.definitions) { item in Text(item.name).tag(item.id) }
            }.pickerStyle(.menu).accessibilityIdentifier("phone.security.attribute")
            if let definition = draft.definitions.first(where: { $0.id == selected }) {
              valueFields(definition)
            }
          }
          DisclosureGroup(L10n.text("Define New Attribute"), isExpanded: $defining) {
            PhoneField(label: L10n.text("Attribute Name"), value: $name)
            Picker(L10n.text("Type"), selection: $kind) {
              Text(L10n.text("Price Limit")).tag("limit")
              Text(L10n.text("Reminder")).tag("date")
            }.pickerStyle(.menu)
            PhoneAction(title: L10n.text("Add Attribute"), symbol: "plus", prominent: false, action: add)
              .disabled(WorkbenchFormat.trimmed(name).isEmpty)
          }
          if let error {
            Label(error, systemImage: "exclamationmark.circle").font(.footnote)
          }
        }.padding(.top, 10)
      }.padding(13)
    }
  }

  @ViewBuilder private func valueFields(_ definition: SecurityAttributeDefinition) -> some View {
    Toggle(L10n.text("Set Value for This Security"), isOn: field(definition.id, \.enabled))
    if draft.entry(definition.id).enabled {
      if definition.kind == "date" {
        DatePicker(L10n.text("Reminder"), selection: field(definition.id, \.date), displayedComponents: .date)
      } else {
        Picker(L10n.text("Price Condition"), selection: field(definition.id, \.operation)) {
          Text(L10n.text("Greater Than")).tag(DashboardLimitOperator.greater)
          Text(L10n.text("Greater Than or Equal To")).tag(DashboardLimitOperator.greaterOrEqual)
          Text(L10n.text("Less Than")).tag(DashboardLimitOperator.smaller)
          Text(L10n.text("Less Than or Equal To")).tag(DashboardLimitOperator.smallerOrEqual)
        }.pickerStyle(.menu)
        PhoneField(label: L10n.text("Price Limit in %@", currency),
          value: field(definition.id, \.limit), decimal: true, showsKeyboardDone: true)
      }
    }
  }

  private func field<Value>(_ id: String, _ key: WritableKeyPath<SecurityAttributeDraft.Entry, Value>) -> Binding<Value> {
    Binding(get: { draft.entry(id)[keyPath: key] }, set: { value in
      draft.update(id) { $0[keyPath: key] = value }
    })
  }

  private func add() {
    do {
      selected = try draft.addDefinition(name: name, kind: kind)
      error = nil
      name = ""
      defining = false
    } catch { self.error = error.localizedDescription }
  }
}

struct PhoneSecurityAttributeSummary: View {
  let security: Security
  let definitions: [SecurityAttributeDefinition]

  var body: some View {
    let configured = definitions.filter {
      let kind = security.typedAttributes?[$0.id]?.kind
      return kind == "limit" || kind == "date"
    }
    if !configured.isEmpty {
      PhoneSection(L10n.text("Price Limits and Reminders")) {
        PhoneCard {
          ForEach(configured) { definition in
            if let attribute = security.typedAttributes?[definition.id] {
              if attribute.kind == "date" {
                PhoneRow(title: definition.name, symbol: "calendar",
                  value: WorkbenchFormat.dayLabel(attribute.date))
              } else {
                let op = attribute.relationalOperator.flatMap(DashboardLimitOperator.init(rawValue:))
                PhoneRow(title: definition.name, symbol: "bell",
                  value: [op?.symbol, WorkbenchFormat.quote(attribute.limit, security.currency)]
                    .compactMap { $0 }.joined(separator: " "))
              }
            }
          }
        }
      }
    }
  }
}
