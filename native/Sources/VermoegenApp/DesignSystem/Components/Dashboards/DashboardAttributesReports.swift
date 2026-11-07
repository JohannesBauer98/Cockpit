import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package enum DashboardLimitOperator: String, CaseIterable, Identifiable {
  case greater = "GREATER"
  case greaterOrEqual = "GREATER_OR_EQUAL"
  case smaller = "SMALLER"
  case smallerOrEqual = "SMALLER_OR_EQUAL"

  package var id: Self { self }

  package var symbol: String {
    switch self {
    case .greater: ">"
    case .greaterOrEqual: "≥"
    case .smaller: "<"
    case .smallerOrEqual: "≤"
    }
  }

  package func matches(price: Decimal, limit: Decimal) -> Bool {
    switch self {
    case .greater: price > limit
    case .greaterOrEqual: price >= limit
    case .smaller: price < limit
    case .smallerOrEqual: price <= limit
    }
  }
}

extension DashboardReportCache {
  package func attributeReport(
    _ widget: DashboardWidget, kind: DashboardWidgetKind, date: String
  ) -> DashboardReportResult {
    let type = kind == .limitExceeded ? "limit" : "date"
    let available = (document.securityAttributeDefinitions ?? []).filter { $0.kind == type }
    guard !available.isEmpty else {
      return DashboardReportResult(
        report: .unavailable(
          kind == .limitExceeded
            ? L10n.text("There are no quote limit attributes.")
            : L10n.text("There are no date attributes for reminders.")))
    }
    let requested = available.first { $0.id == widget.configuration["ATTRIBUTE_UUID"] }
    let definitions = requested.map { [$0] } ?? available
    if kind == .limitExceeded {
      return limitReport(definitions: definitions, date: date)
    }
    return followUpReport(widget, definitions: definitions, date: date)
  }

  private func limitReport(definitions: [SecurityAttributeDefinition], date: String)
    -> DashboardReportResult
  {
    var matches: [(distance: Double, row: DashboardReportRow)] = []
    for security in document.securities where !hiddenSecurities.contains(security.id) {
      let quotes = mergedQuotes(security)
      guard let current = quotes.last(where: { $0.date <= date }) ?? quotes.first,
        let price = WorkbenchFormat.decimal(current.value), price > 0
      else { continue }
      for definition in definitions {
        guard let attribute = security.typedAttributes?[definition.id], attribute.kind == "limit",
          let limit = WorkbenchFormat.decimal(attribute.limit),
          let code = attribute.relationalOperator,
          let operation = DashboardLimitOperator(rawValue: code),
          operation.matches(price: price, limit: limit)
        else { continue }
        let distance = NSDecimalNumber(decimal: abs(limit / price - 1)).doubleValue
        let limitLabel = WorkbenchFormat.number(attribute.limit)
        matches.append(
          (
            distance,
            DashboardReportRow(
              title: security.name + " · " + definition.name,
              value: DashboardNumber(
                value: NSDecimalNumber(decimal: price).doubleValue,
                style: .quote(security.currency),
                detail:
                  "Limit \(operation.symbol) \(limitLabel) \(security.currency) · \(WorkbenchFormat.dayLabel(current.date))"
              ), securityId: security.id)
          ))
      }
    }
    matches.sort { lhs, rhs in
      lhs.distance == rhs.distance ? lhs.row.title < rhs.row.title : lhs.distance > rhs.distance
    }
    return DashboardReportResult(report: .rows(matches.map(\.row)))
  }

  private func followUpReport(
    _ widget: DashboardWidget, definitions: [SecurityAttributeDefinition], date: String
  ) -> DashboardReportResult {
    let future = widget.configuration["REPORTING_PERIOD"] == "FUTURE"
    let descending = widget.configuration["SORT_DIRECTION"] == "DESCENDING"
    var matches: [(date: String, definition: String, security: Security)] = []
    for security in document.securities where !hiddenSecurities.contains(security.id) {
      for definition in definitions {
        guard let attribute = security.typedAttributes?[definition.id], attribute.kind == "date",
          let due = attribute.date,
          future ? due >= date : due <= date
        else { continue }
        matches.append((due, definition.name, security))
      }
    }
    matches.sort { lhs, rhs in
      if lhs.date != rhs.date { return descending ? lhs.date > rhs.date : lhs.date < rhs.date }
      if lhs.definition != rhs.definition { return lhs.definition < rhs.definition }
      return lhs.security.name < rhs.security.name
    }
    let rows = matches.map { item in
      DashboardReportRow(
        title: item.security.name + " · " + item.definition,
        value: DashboardNumber(value: nil, style: .text(WorkbenchFormat.dayLabel(item.date))),
        securityId: item.security.id)
    }
    return DashboardReportResult(report: .rows(rows))
  }
}
