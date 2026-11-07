import AppContracts
import AppInterface
import DesignSystem
import Foundation

package enum PaymentGrouping: String, CaseIterable, Identifiable {
  case month = "Monat"
  case quarter = "Quartal"
  case year = "Jahr"
  package var id: Self { self }

  package var component: Calendar.Component {
    switch self {
    case .month: .month
    case .quarter: .quarter
    case .year: .year
    }
  }

  package func label(_ start: Date, locale: Locale = AppLanguage.current.locale) -> String {
    let calendar = WorkbenchFormat.calendar
    switch self {
    case .month:
      return start.formatted(.dateTime.month(.abbreviated).year().locale(locale))
    case .quarter:
      return
        "Q\(calendar.component(.quarter, from: start)) \(calendar.component(.year, from: start))"
    case .year:
      return String(calendar.component(.year, from: start))
    }
  }
}

package struct PaymentPeriod: Identifiable {
  package let id: String
  package let start: Date
  package let grouping: PaymentGrouping
  package var label: String { grouping.label(start) }
  package var csvLabel: String { grouping.label(start, locale: WorkbenchFormat.locale) }

  package init(id: String, start: Date, grouping: PaymentGrouping) {
    self.id = id
    self.start = start
    self.grouping = grouping
  }
}

package enum PaymentCell: Equatable {
  case known(Decimal)
  case unknown

  package static let zero = Self.known(0)

  package init(_ raw: String?) {
    if let value = WorkbenchFormat.decimal(raw) { self = .known(value) } else { self = .unknown }
  }

  package var decimal: Decimal? {
    if case .known(let value) = self { value } else { nil }
  }

  package func adding(_ other: Self) -> Self {
    guard let left = decimal, let right = other.decimal else { return .unknown }
    return .known(left + right)
  }

  package func formatted(_ currency: String) -> String {
    guard let decimal else { return L10n.text("Unknown") }
    return WorkbenchFormat.money(NSDecimalNumber(decimal: decimal).stringValue, currency)
  }

  package var csv: String {
    guard let decimal else { return "Unbekannt" }
    return NSDecimalNumber(decimal: decimal).stringValue
  }
}

package struct PaymentSample {
  package let vehicleId: String
  package let date: String
  package let amount: String?
  package let transactionId: String?

  package init(vehicleId: String, date: String, amount: String? = nil, transactionId: String? = nil)
  {
    self.vehicleId = vehicleId
    self.date = date
    self.amount = amount
    self.transactionId = transactionId
  }
}

package struct PaymentMatrix {
  package enum Vehicle: Hashable {
    case asset(String)
    case retired
  }

  package struct Row: Identifiable {
    package let id: Vehicle
    package let name: String
    package let displayName: String
    package let cells: [String: PaymentCell]
    package var total: PaymentCell { cells.values.reduce(.zero) { $0.adding($1) } }

    package init(id: Vehicle, name: String, displayName: String, cells: [String: PaymentCell]) {
      self.id = id
      self.name = name
      self.displayName = displayName
      self.cells = cells
    }
  }

  package let periods: [PaymentPeriod]
  package let rows: [Row]
  package let totals: [String: PaymentCell]
  package let transactionIds: Set<String>
  package let hasHiddenRows: Bool

  package var total: PaymentCell { totals.values.reduce(.zero) { $0.adding($1) } }

  package init(
    _ entries: [PaymentSample], from exclusive: String, to inclusive: String,
    grouping: PaymentGrouping, names: [String: String], retired: Set<String> = [],
    hidden: Set<String> = []
  ) {
    let calendar = WorkbenchFormat.calendar
    var periods: [PaymentPeriod] = []
    if let boundary = WorkbenchFormat.day(exclusive), let last = WorkbenchFormat.day(inclusive),
      let first = calendar.date(byAdding: .day, value: 1, to: boundary), first <= last,
      var cursor = calendar.dateInterval(of: grouping.component, for: first)?.start
    {
      while cursor <= last {
        periods.append(
          PaymentPeriod(
            id: WorkbenchFormat.iso(cursor), start: cursor, grouping: grouping))
        guard let next = calendar.date(byAdding: grouping.component, value: 1, to: cursor),
          next > cursor
        else { break }
        cursor = next
      }
    }
    var byVehicle: [Vehicle: [String: PaymentCell]] = [:]
    var totals: [String: PaymentCell] = [:]
    var transactionIds: Set<String> = []
    var periodKeys: [String: String] = [:]
    var hasHiddenRows = false
    for entry in entries where entry.date > exclusive && entry.date <= inclusive {
      let key: String
      if let cached = periodKeys[entry.date] {
        key = cached
      } else {
        guard let date = WorkbenchFormat.day(entry.date),
          let interval = calendar.dateInterval(of: grouping.component, for: date)
        else { continue }
        key = WorkbenchFormat.iso(interval.start)
        periodKeys[entry.date] = key
      }
      let cell = PaymentCell(entry.amount)
      totals[key] = (totals[key] ?? .zero).adding(cell)
      if let id = entry.transactionId { transactionIds.insert(id) }
      if hidden.contains(entry.vehicleId) {
        hasHiddenRows = true
        continue
      }
      let vehicle: Vehicle = retired.contains(entry.vehicleId) ? .retired : .asset(entry.vehicleId)
      byVehicle[vehicle, default: [:]][key] = (byVehicle[vehicle]?[key] ?? .zero).adding(cell)
    }
    rows = byVehicle.map { vehicle, cells in
      switch vehicle {
      case .asset(let id):
        if let name = names[id] {
          return Row(id: vehicle, name: name, displayName: name, cells: cells)
        }
        return Row(
          id: vehicle, name: "Unbekannte Anlage", displayName: L10n.text("Unknown Asset"),
          cells: cells)
      case .retired:
        return Row(
          id: vehicle, name: "Inaktive Anlagen", displayName: L10n.text("Inactive Assets"),
          cells: cells)
      }
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    self.periods = periods
    self.totals = totals
    self.transactionIds = transactionIds
    self.hasHiddenRows = hasHiddenRows
  }

  package func csv(_ currency: String) -> String {
    func text(_ value: String) -> String {
      let first = value.drop(while: \.isWhitespace).first
      let safe = first.map { "=+-@".contains($0) } == true ? "'" + value : value
      return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    func line(_ label: String, _ cells: [String: PaymentCell], _ total: PaymentCell) -> String {
      ([text(label)] + periods.map { (cells[$0.id] ?? .zero).csv } + [total.csv]).joined(
        separator: ";")
    }
    let headers = ["Anlage (\(currency))"] + periods.map(\.csvLabel) + ["Summe"]
    let lines =
      [headers.map(text).joined(separator: ";"), line("Gesamt", totals, total)]
      + rows.map { line($0.name, $0.cells, $0.total) }
    return "\u{feff}" + lines.joined(separator: "\r\n")
  }
}
