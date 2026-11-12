import AppContracts
import Foundation
import PortfolioCore

package struct CurrencyPair: Hashable, Sendable {
  package let base: String
  package let quote: String

  package var label: String { "\(base) / \(quote)" }

  package init(base: String, quote: String) {
    self.base = base
    self.quote = quote
  }
}

package struct CurrencyRateObservation: Identifiable, Sendable {
  package let id: String
  package let rate: String
  package let value: Double

  package init(id: String, rate: String, value: Double) {
    self.id = id
    self.rate = rate
    self.value = value
  }
}

package enum CurrencyHistoryWindow: Int, CaseIterable, Identifiable {
  case quarter = 3
  case year = 12
  case fiveYears = 60
  case all = 0

  package var id: Int { rawValue }
  package var title: String {
    switch self {
    case .quarter: L10n.text("3 months")
    case .year: L10n.text("1 year")
    case .fiveYears: L10n.text("5 years")
    case .all: L10n.text("All Time", key: "period.all")
    }
  }
}

package struct CurrencyRateSeries: Identifiable, Sendable {
  package let id: CurrencyPair
  package let observations: [CurrencyRateObservation]

  package static func index(_ rates: [ExchangeRate]) -> [Self] {
    var groups: [CurrencyPair: [String: CurrencyRateObservation]] = [:]
    var validatedDates: [String: Bool] = [:]
    for row in rates {
      guard row.baseCurrency != row.currency,
        currencyCode(row.baseCurrency), currencyCode(row.currency),
        let value = Double(row.rate), value.isFinite, value > 0
      else { continue }
      let validDate: Bool
      if let cached = validatedDates[row.date] {
        validDate = cached
      } else {
        validDate = WorkbenchFormat.day(row.date).map(WorkbenchFormat.iso) == row.date
        validatedDates[row.date] = validDate
      }
      guard validDate else { continue }
      let pair = CurrencyPair(base: row.baseCurrency, quote: row.currency)
      groups[pair, default: [:]][row.date] = CurrencyRateObservation(
        id: row.date, rate: row.rate, value: value)
    }
    return groups.map { pair, observations in
      Self(id: pair, observations: observations.values.sorted { $0.id < $1.id })
    }.sorted { $0.id.label < $1.id.label }
  }

  package static func preferred(in series: [Self], base: String) -> CurrencyPair? {
    series.first { $0.id == CurrencyPair(base: base, quote: "USD") }?.id
      ?? series.first { $0.id.base == base }?.id ?? series.first?.id
  }

  package func rows(in window: CurrencyHistoryWindow) -> [CurrencyRateObservation] {
    guard window != .all, let latest = WorkbenchFormat.day(observations.last?.id),
      let start = WorkbenchFormat.calendar.date(
        byAdding: .month, value: -window.rawValue, to: latest)
    else { return observations }
    let firstDay = WorkbenchFormat.iso(start)
    return Array(observations.drop(while: { $0.id < firstDay }))
  }

  package static func chartSamples(_ rows: [CurrencyRateObservation]) -> [CurrencyRateObservation] {
    let binCount = 400
    guard rows.count > 2 * binCount + 2, let first = rows.first, let last = rows.last else {
      return rows
    }
    var sampled = [first]
    let interior = rows.count - 2
    for bin in 0..<binCount {
      let start = 1 + bin * interior / binCount
      let end = 1 + (bin + 1) * interior / binCount
      let indices = start..<end
      if let low = indices.min(by: { rows[$0].value < rows[$1].value }),
        let high = indices.max(by: { rows[$0].value < rows[$1].value })
      {
        sampled.append(rows[min(low, high)])
        if low != high { sampled.append(rows[max(low, high)]) }
      }
    }
    sampled.append(last)
    return sampled
  }

  package func csv(_ rows: [CurrencyRateObservation]) -> String {
    "\u{feff}Datum;Basiswährung;Kurswährung;Wechselkurs\r\n"
      + rows.map { "\($0.id);\(id.base);\(id.quote);\"\($0.rate)\"" }.joined(separator: "\r\n")
  }

  private static func currencyCode(_ value: String) -> Bool {
    value.utf8.count == 3 && value.utf8.allSatisfy { (65...90).contains($0) }
  }

  package init(id: CurrencyPair, observations: [CurrencyRateObservation]) {
    self.id = id
    self.observations = observations
  }
}

package enum CurrencyConversionInput {
  package static func amount(_ input: String) throws -> String {
    let value = WorkbenchFormat.trimmed(input)
    let negative = value.first == "-"
    let absolute = try WorkbenchFormat.localizedDecimal(
      negative ? String(value.dropFirst()) : value, label: L10n.text("Amount"))
    if let fraction = absolute.split(separator: ".").dropFirst().first, fraction.count > 2 {
      throw ViewInputError(L10n.text("Enter an amount with up to two decimal places."))
    }
    return negative && absolute != "0" ? "-" + absolute : absolute
  }
}

package func formattedReferenceRate(_ rate: String?) -> String {
  WorkbenchFormat.decimal(rate)?.formatted(
    .number.precision(.fractionLength(0...10)).locale(WorkbenchFormat.locale)) ?? "—"
}

package func evaluateCurrencyConversion(
  _ input: String, from source: String, to target: String, on date: String, using fx: PortfolioFX
) -> (amount: Decimal?, rate: String?, message: String?) {
  do {
    let value = try CurrencyConversionInput.amount(input)
    let rate = try fx.rate(from: source, to: target, date: date)
    let converted = try fx.convert(value, from: source, to: target, date: date)
    return (
      WorkbenchFormat.decimal(converted), rate,
      rate == nil
        ? L10n.text("No rate is saved for this currency pair on or before the selected date.")
        : nil
    )
  } catch {
    return (nil, nil, error.localizedDescription)
  }
}
