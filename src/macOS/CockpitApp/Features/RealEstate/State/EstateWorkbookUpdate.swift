import AppPresentation
import Foundation
import PortfolioCore

package struct EstateWorkbookUpdate {
  struct Change: Identifiable {
    let key: String
    let before: RealEstateEntry?
    let after: RealEstateEntry?
    var beforeBalanceSource: EstateWorkbookDebtSource?
    var afterBalanceSource: EstateWorkbookDebtSource?
    var knownLegacyCashFlow = false

    var id: String { key }
    var isUpdate: Bool { before != nil && after != nil }
    var dayChanged: Bool { before?.day != after?.day }
    var nameChanged: Bool { isUpdate && before?.name != after?.name }

    var changedFields: [EstateField] {
      guard let entry = after ?? before else { return [] }
      return entry.kind.fields.filter { field in
        let old = previousValue(field)
        let new = after?.values[field.id]
        if field.style == .number || field.style == .signed {
          return WorkbenchFormat.decimal(old) != WorkbenchFormat.decimal(new)
        }
        return old != new
      }
    }

    func previousValue(_ field: EstateField) -> String? {
      if let value = before?.values[field.id] { return value }
      if knownLegacyCashFlow {
        if field.id == "cashFlowBasis" { return RealEstateCashFlowBasis.afterTaxes.rawValue }
        if field.id == "principalBasis" { return RealEstatePrincipalBasis.included.rawValue }
      }
      return nil
    }

    var balanceSourceChanged: Bool { beforeBalanceSource != afterBalanceSource }

    var linkedFinancingYearChanged: Bool {
      guard beforeBalanceSource == .cashFlow, afterBalanceSource == .cashFlow,
        let before = before?.values["balanceLookupYear"], let after = after?.values["balanceLookupYear"]
      else { return false }
      return before != after
    }

    var cashFlowSourceChanges: [String] {
      guard before?.values["source"] == after?.values["source"] else { return [] }
      return ["amount", "beforeTaxForecast"].filter { field in
        before?.number(field) != nil && after?.number(field) != nil &&
          before?.cashFlowSource(for: field) != after?.cashFlowSource(for: field)
      }
    }

    var datesChanged: Bool { dayChanged || changedFields.contains { $0.style == .date } }
    var quantitiesChanged: Bool { changedFields.contains { $0.style == .number || $0.style == .signed } }
    var sourcesChanged: Bool {
      balanceSourceChanged || linkedFinancingYearChanged || !cashFlowSourceChanges.isEmpty ||
        changedFields.contains { $0.id == "source" }
    }
    var hasBusinessChange: Bool {
      !isUpdate || dayChanged || nameChanged || sourcesChanged || !changedFields.isEmpty
    }
  }

  package let property: RealEstateProperty
  let changes: [Change]
  let protectedCount: Int
  package let metadataOnlyCount: Int
  let archivedSourceChanged: Bool
  package var businessChangeCount: Int { changes.count }

  package init(incoming: RealEstateProperty, target original: RealEstateProperty, includeMapped: Bool = true) {
    var target = original
    let baseline = target.sourceSheets.flatMap {
      try? RealEstateWorkbook.map(sheets: $0, filename: target.sourceName ?? "", legacy: true)
    }
    target.sourceName = incoming.sourceName
    target.sourceSheets = incoming.sourceSheets
    archivedSourceChanged = target.sourceName != original.sourceName || target.sourceSheets != original.sourceSheets
    guard includeMapped else {
      self.property = target
      self.changes = []
      self.protectedCount = target.entries.filter { !$0.planned }.count
      metadataOnlyCount = 0
      return
    }
    if target.status == .planning && (target.constructionCompletionDay == nil ||
      target.constructionCompletionDay == baseline?.constructionCompletionDay) {
      target.constructionCompletionDay = incoming.constructionCompletionDay
    }

    let baselineByKey: [String: RealEstateEntry] = Dictionary(uniqueKeysWithValues: (baseline?.entries ?? []).compactMap { entry in
      entry.values["workbookKey"].map { ($0, entry) }
    })
    let linked = Set(target.entries.flatMap { entry in
      [entry.relatedID] + ["contactID", "milestoneID", "expenseID", "recordID"].map {
        entry.values[$0].flatMap(UUID.init(uuidString:))
      }
    }.compactMap { $0 })
    var available = target.entries
    var additions: [RealEstateEntry] = []
    var changes: [Change] = []
    var metadataOnlyCount = 0
    let incomingKeys = Set(incoming.entries.compactMap { $0.values["workbookKey"] })
    let untouched = target.entries.filter { !$0.planned }.count
    func summary(_ key: String, before: RealEstateEntry?, after: RealEstateEntry?) -> Change {
      let beforeSource = before.flatMap { entry in
        EstateWorkbookDebtChoice.archived(for: entry, in: original)?.source(for: entry)
      }
      let afterSource = after.flatMap { entry in
        EstateWorkbookDebtChoice.archived(for: entry, in: incoming)?.source(for: entry)
      }
      return Change(key: key, before: before, after: after,
        beforeBalanceSource: beforeSource, afterBalanceSource: afterSource,
        knownLegacyCashFlow: before.map { Self.knownLegacyCashFlow($0, in: original) } ?? false)
    }
    for var entry in incoming.entries {
      guard let key = entry.values["workbookKey"] else { continue }
      let prior = baselineByKey[key]
      let index = available.firstIndex { $0.values["workbookKey"] == key }
        ?? Self.legacyIndex(in: available, matching: prior)
      if let index {
        let current = available[index]
        guard current.planned, current.transactionID == nil else { continue }
        if current.kind == .milestone, current.name != entry.name, linked.contains(current.id) {
          available[index].values["workbookKey"] = nil
          additions.append(entry)
          changes.append(summary(key, before: nil, after: entry))
          continue
        }
        entry.id = current.id
        entry.relatedID = current.relatedID
        var custom = current.values
        // Only update fields owned by the template. Leave app-only edits and
        // references attached to the original record.
        for field in Set(prior?.values.keys.map { $0 } ?? []).union(Self.fields(for: entry)) {
          custom[field] = nil
        }
        let importedValues = entry.values
        entry.values = custom.merging(importedValues) { _, workbook in workbook }
        if entry.kind == .tax {
          let terms = ["depreciationMode", "depreciationRate", "depreciationStart", "depreciationArea",
            "parkingBasis", "parkingAfARate", "specialBasis", "specialRate", "specialYears"]
          if ["linear", "declining"].contains(current.values["depreciationMode"] ?? ""),
            current.values["method"] == entry.values["method"] {
            for field in terms { entry.values[field] = current.values[field] }
          } else if current.workbookDepreciation != nil {
            // Remove preset terms that the replacement template no longer supplies.
            for field in terms { entry.values[field] = importedValues[field] }
          }
        }
        if entry.kind == .tax, current.values["taxReviewed"] == "yes",
          entry.kind.fields.contains(where: { $0.id != "taxReviewed" && current.values[$0.id] != entry.values[$0.id] }) {
          entry.values["taxReviewed"] = "no"
        }
        if let prior, current.name != prior.name && current.name != entry.name
          && entry.kind != .milestone { entry.name = current.name }
        available[index] = entry
        if entry != current {
          let change = summary(key, before: current, after: entry)
          if change.hasBusinessChange { changes.append(change) }
          else { metadataOnlyCount += 1 }
        }
      } else {
        additions.append(entry)
        changes.append(summary(key, before: nil, after: entry))
      }
    }
    available.removeAll { entry in
      guard entry.planned, entry.transactionID == nil, !linked.contains(entry.id),
        let key = entry.values["workbookKey"], !incomingKeys.contains(key) else { return false }
      changes.append(summary(key, before: entry, after: nil))
      return true
    }
    target.entries = available + additions
    self.property = target
    self.changes = changes
    self.protectedCount = untouched
    self.metadataOnlyCount = metadataOnlyCount
  }

  private static func knownLegacyCashFlow(_ entry: RealEstateEntry, in property: RealEstateProperty) -> Bool {
    entry.kind == .annualPlan && entry.values["workbookKey"] == nil && entry.values["source"] == "Jahres-Cashflow" &&
      property.sourceSheets?.first(where: { $0.id == "Jahres-Cashflow" })?.rows
        .first(where: { $0.id == 31 })?.cells["B31"]?.contains("nach Steuern & Tilgung") == true
  }

  private static func legacyIndex(in entries: [RealEstateEntry], matching prior: RealEstateEntry?) -> Int? {
    guard let prior else { return nil }
    let candidates = entries.indices.filter { index in
      let current = entries[index]
      guard current.kind == prior.kind, current.day == prior.day, current.values["workbookKey"] == nil
      else { return false }
      if current.kind == .annualPlan {
        return current.values["source"] == "Jahres-Cashflow" && current.name == prior.name
      }
      if current.kind == .milestone && current.name != prior.name { return false }
      return prior.values.allSatisfy { key, value in
        key == "workbookKey" || current.values[key] == value
      }
    }
    return candidates.count == 1 ? candidates.first : nil
  }

  private static func fields(for entry: RealEstateEntry) -> Set<String> {
    var fields = Set(entry.values.keys)
    if entry.kind == .annualPlan {
      fields.formUnion(["amount", "rent", "value", "balance", "cashFlowBasis", "principalBasis",
        "beforeTaxForecast", "balanceLookupYear", "balanceOutsideSchedule", "balanceSource",
        "cashFlowSource", "beforeTaxSource"])
    }
    return fields
  }
}

extension RealEstateProperty {
  func matchesWorkbookProperty(_ incoming: RealEstateProperty) -> Bool {
    let archived = sourceSheets?.first(where: { $0.id == "Eingaben" })
    let archivedName = archived?.rows.first(where: { $0.id == 4 })?.cells["C4"]
    let archivedAddress = archived?.rows.first(where: { $0.id == 5 })?.cells["C5"]
    func key(_ raw: String) -> String {
      raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: WorkbenchFormat.locale)
    }
    return key(archivedName ?? name) == key(incoming.name) &&
      key(archivedAddress ?? address) == key(incoming.address)
  }
}
