import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import SwiftUI

package struct SecurityAttributeDraft {
  package struct Entry {
    package var enabled: Bool
    package var date: Date
    package var limit: String
    package var operation: DashboardLimitOperator
    package var changed = false

    package init(
      enabled: Bool, date: Date, limit: String, operation: DashboardLimitOperator,
      changed: Bool = false
    ) {
      self.enabled = enabled
      self.date = date
      self.limit = limit
      self.operation = operation
      self.changed = changed
    }
  }

  private(set) package var definitions: [SecurityAttributeDefinition]
  private(set) package var additions: [SecurityAttributeDefinition] = []
  private var entries: [String: Entry]

  package init(
    definitions: [SecurityAttributeDefinition] = [], values: [String: SecurityAttributeValue]? = nil
  ) {
    self.definitions = definitions.filter { ["date", "limit"].contains($0.kind) }
    entries = (values ?? [:]).reduce(into: [:]) { result, item in
      let attribute = item.value
      guard attribute.kind == "date" || attribute.kind == "limit" else { return }
      result[item.key] = Entry(
        enabled: true,
        date: WorkbenchFormat.day(attribute.date) ?? Date.now,
        limit: attribute.limit ?? "",
        operation: attribute.relationalOperator.flatMap(DashboardLimitOperator.init(rawValue:))
          ?? .greaterOrEqual)
    }
  }

  package func entry(_ id: String) -> Entry {
    entries[id] ?? Entry(enabled: false, date: Date.now, limit: "", operation: .greaterOrEqual)
  }

  package mutating func update(_ id: String, _ edit: (inout Entry) -> Void) {
    var entry = entry(id)
    edit(&entry)
    entry.changed = true
    entries[id] = entry
  }

  package mutating func addDefinition(name: String, kind: String) throws -> String {
    let name = try WorkbenchFormat.validatedName(name, label: L10n.text("Attribute Name"))
    if definitions.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    ) {
      throw ViewInputError(L10n.text("An attribute with this name already exists."))
    }
    let definition = SecurityAttributeDefinition(
      id: UUID().uuidString.lowercased(), name: name, kind: kind,
      target: "name.abuchen.portfolio.model.Security")
    definitions.append(definition)
    additions.append(definition)
    update(definition.id) { $0.enabled = true }
    return definition.id
  }

  package func apply(
    to security: inout Security, definitions current: inout [SecurityAttributeDefinition]?
  )
    throws
  {
    var values = security.typedAttributes ?? [:]
    let changed = definitions.filter { entries[$0.id]?.changed == true }
    for definition in changed {
      guard let entry = entries[definition.id] else { continue }
      if !entry.enabled {
        values.removeValue(forKey: definition.id)
      } else if definition.kind == "date" {
        values[definition.id] = SecurityAttributeValue(
          kind: "date", date: WorkbenchFormat.iso(entry.date),
          sourcePath: values[definition.id]?.sourcePath)
      } else {
        let limit = try WorkbenchFormat.localizedDecimal(entry.limit, label: definition.name)
        guard (WorkbenchFormat.decimal(limit) ?? 0) > 0 else {
          throw ViewInputError(L10n.text("A price limit must be greater than zero."))
        }
        values[definition.id] = SecurityAttributeValue(
          kind: "limit", limit: limit, relationalOperator: entry.operation.rawValue,
          sourcePath: values[definition.id]?.sourcePath)
      }
    }
    if !changed.isEmpty { security.typedAttributes = values }
    if !additions.isEmpty {
      let existing = current ?? []
      for item in additions
      where existing.contains(where: {
        $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame
      }) {
        throw ViewInputError(L10n.text("The attribute “%@” has already been created.", item.name))
      }
      current = existing + additions
    }
  }
}

package struct SecurityAttributeEditor: View {
  @Binding package var draft: SecurityAttributeDraft
  package let currency: String
  @State private var selected = ""
  @State private var name = ""
  @State private var kind = "limit"
  @State private var error: String?

  package var body: some View {
    Section(L10n.text("Price Limits and Reminders")) {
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
