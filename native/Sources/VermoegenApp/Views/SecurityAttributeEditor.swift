import Foundation
import PortfolioCore
import SwiftUI

struct SecurityAttributeDraft {
  struct Entry {
    var enabled: Bool
    var date: Date
    var limit: String
    var operation: DashboardLimitOperator
    var changed = false
  }

  private(set) var definitions: [SecurityAttributeDefinition]
  private(set) var additions: [SecurityAttributeDefinition] = []
  private var entries: [String: Entry]

  init(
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

  func entry(_ id: String) -> Entry {
    entries[id] ?? Entry(enabled: false, date: Date.now, limit: "", operation: .greaterOrEqual)
  }

  mutating func update(_ id: String, _ edit: (inout Entry) -> Void) {
    var entry = entry(id)
    edit(&entry)
    entry.changed = true
    entries[id] = entry
  }

  mutating func addDefinition(name: String, kind: String) throws -> String {
    let name = try WorkbenchFormat.validatedName(name, label: L10n.text("Attributname"))
    if definitions.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    ) {
      throw ViewInputError(L10n.text("Ein Attribut mit diesem Namen ist bereits vorhanden."))
    }
    let definition = SecurityAttributeDefinition(
      id: UUID().uuidString.lowercased(), name: name, kind: kind,
      target: "name.abuchen.portfolio.model.Security")
    definitions.append(definition)
    additions.append(definition)
    update(definition.id) { $0.enabled = true }
    return definition.id
  }

  func apply(to security: inout Security, definitions current: inout [SecurityAttributeDefinition]?)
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
          throw ViewInputError(L10n.text("Ein Kurslimit muss größer als null sein."))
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
        throw ViewInputError(L10n.text("Das Attribut „%@“ wurde inzwischen angelegt.", item.name))
      }
      current = existing + additions
    }
  }
}

struct SecurityAttributeEditor: View {
  @Binding var draft: SecurityAttributeDraft
  let currency: String
  @State private var selected = ""
  @State private var name = ""
  @State private var kind = "limit"
  @State private var error: String?

  var body: some View {
    Section(L10n.text("Kurslimits und Wiedervorlagen")) {
      if !draft.definitions.isEmpty {
        Picker(L10n.text("Attribut"), selection: $selected) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(draft.definitions) { item in Text(item.name).tag(item.id) }
        }
        if let definition = draft.definitions.first(where: { $0.id == selected }) {
          Toggle(L10n.text("Wert für dieses Wertpapier setzen"), isOn: field(definition.id, \.enabled))
          if draft.entry(definition.id).enabled {
            if definition.kind == "date" {
              DatePicker(
                L10n.text("Wiedervorlage"), selection: field(definition.id, \.date), displayedComponents: .date
              )
            } else {
              Picker(L10n.text("Kursbedingung"), selection: field(definition.id, \.operation)) {
                Text(L10n.text("Größer als")).tag(DashboardLimitOperator.greater)
                Text(L10n.text("Größer oder gleich")).tag(DashboardLimitOperator.greaterOrEqual)
                Text(L10n.text("Kleiner als")).tag(DashboardLimitOperator.smaller)
                Text(L10n.text("Kleiner oder gleich")).tag(DashboardLimitOperator.smallerOrEqual)
              }
              TextField(L10n.text("Kurslimit in %@", currency), text: field(definition.id, \.limit))
            }
          }
        }
      }
      DisclosureGroup(L10n.text("Neues Attribut definieren")) {
        TextField(L10n.text("Attributname"), text: $name)
        Picker(L10n.text("Art"), selection: $kind) {
          Text(L10n.text("Kurslimit")).tag("limit")
          Text(L10n.text("Wiedervorlage")).tag("date")
        }
        Button(L10n.text("Attribut hinzufügen"), action: add).disabled(WorkbenchFormat.trimmed(name).isEmpty)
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
}
