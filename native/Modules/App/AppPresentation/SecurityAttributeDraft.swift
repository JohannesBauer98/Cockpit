import AppContracts
import Foundation
import PortfolioCore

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
