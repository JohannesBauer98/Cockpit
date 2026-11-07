import AppContracts
import AppInterface
import Foundation

package struct DashboardMonthlyHeatmap: Sendable {
  package enum Cell: Sendable, Equatable {
    case outsidePeriod
    case unavailable
    case value(Double)

    package var number: Double? {
      if case .value(let value) = self { return value }
      return nil
    }

    package init(_ value: Double?) {
      if let value, value.isFinite { self = .value(value) } else { self = .unavailable }
    }
  }

  package struct Column: Identifiable, Sendable {
    package let id: String
    package let title: String
    package let help: String

    package init(id: String, title: String, help: String) {
      self.id = id
      self.title = title
      self.help = help
    }
  }

  package struct Row: Identifiable, Sendable {
    package let id: String
    package let title: String
    package let cells: [Cell]

    package init(id: String, title: String, cells: [Cell]) {
      self.id = id
      self.title = title
      self.cells = cells
    }
  }

  package let columns: [Column]
  package let rows: [Row]
  package let seriesDescription: String
  package let schema: DashboardYearlyHeatmapConfiguration.ColorSchema

  package init(
    columns: [Column], rows: [Row], seriesDescription: String,
    schema: DashboardYearlyHeatmapConfiguration.ColorSchema
  ) {
    self.columns = columns
    self.rows = rows
    self.seriesDescription = seriesDescription
    self.schema = schema
  }
}

package enum DashboardMonthlyHeatmapConfiguration {
  package static let primaryKey = "DATA_SERIES"
  package static let baselineKey = "SECONDARY_DATA_SERIES"
  package static let operatorKey = "CALCULATION_METHOD"

  package enum Operator: String, CaseIterable, Sendable {
    case alpha = "ALPHA"
    case relative = "RELATIVE"

    package var title: String {
      switch self {
      case .alpha: L10n.text("Difference in Percentage Points")
      case .relative: L10n.text("Ratio of Return Factors")
      }
    }

    package func apply(primary: Double, baseline: Double) -> Double? {
      switch self {
      case .alpha:
        return primary - baseline
      case .relative:
        let divisor = 1 + baseline / 100
        guard divisor != 0 else { return nil }
        return ((1 + primary / 100) / divisor - 1) * 100
      }
    }
  }

  package static func calculation(_ raw: String?) -> (value: Operator, valid: Bool) {
    guard let raw, !raw.isEmpty else { return (.alpha, true) }
    var tokens = raw.components(separatedBy: ",")
    while tokens.last?.isEmpty == true { tokens.removeLast() }
    var values: Set<Operator> = []
    for token in tokens {
      guard let value = Operator(rawValue: token) else {
        return (Operator.allCases.first(where: values.contains) ?? .alpha, false)
      }
      values.insert(value)
    }
    return (Operator.allCases.first(where: values.contains) ?? .alpha, values.count == 1)
  }
}

/// Accumulated return factors sampled from one daily index, matching PP's date windows.
package struct DashboardMonthlyHeatmapIndex {
  package let actual: DashboardInterval
  package let firstHolding: String
  private let returns: [String: Double]
  private let knownZero: Bool

  package init(
    points: [(date: String, value: Double, returnPercent: Double?)],
    fallback: DashboardInterval, knownZero: Bool
  ) {
    self.knownZero = knownZero
    actual = DashboardInterval(
      start: points.first?.date ?? fallback.start, end: points.last?.date ?? fallback.end)
    if let first = points.firstIndex(where: { $0.value != 0 }) {
      firstHolding = points[max(0, first - 1)].date
    } else {
      firstHolding = actual.end
    }
    returns = Dictionary(
      points.compactMap { point in
        point.returnPercent.map { (point.date, $0) }
      }, uniquingKeysWith: { first, _ in first })
  }

  package var isAvailable: Bool { knownZero || !returns.isEmpty }

  package func performance(_ interval: DashboardInterval) -> Double? {
    if knownZero { return 0 }
    guard interval.start <= interval.end else { return 0 }
    // An index with available data contributes zero outside its coverage. An
    // entirely unavailable index leaves the cell open, including FX failures.
    guard !returns.isEmpty else { return nil }
    guard interval.start <= actual.end, interval.end >= actual.start else { return 0 }
    let start = max(interval.start, actual.start)
    let end = min(interval.end, actual.end)
    guard let opening = returns[start], let closing = returns[end], opening != -100 else {
      return nil
    }
    return ((1 + closing / 100) / (1 + opening / 100) - 1) * 100
  }
}

extension DashboardInterval {
  package var isEmptyHeatmapPeriod: Bool { start >= end }

  package func heatmapYears() -> [Int] {
    guard !isEmptyHeatmapPeriod, let opening = WorkbenchFormat.day(start),
      let first = WorkbenchFormat.calendar.date(byAdding: .day, value: 1, to: opening),
      let endYear = Int(end.prefix(4))
    else { return [] }
    let startYear = WorkbenchFormat.calendar.component(.year, from: first)
    guard startYear <= endYear, endYear - startYear <= 137 else { return [] }
    return Array(startYear...endYear)
  }

  package static func heatmapMonth(year: Int, month: Int) -> Self? {
    let calendar = WorkbenchFormat.calendar
    guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
      let next = calendar.date(byAdding: .month, value: 1, to: first),
      let start = calendar.date(byAdding: .day, value: -1, to: first),
      let end = calendar.date(byAdding: .day, value: -1, to: next)
    else { return nil }
    return .init(start: WorkbenchFormat.iso(start), end: WorkbenchFormat.iso(end))
  }

  package func intersectsHeatmapPeriod(_ other: Self) -> Bool {
    start < other.end && other.start < end
  }
}

package func monthlyHeatmapStandardDeviation(_ cells: [DashboardMonthlyHeatmap.Cell])
  -> DashboardMonthlyHeatmap.Cell
{
  guard !cells.contains(.unavailable) else { return .unavailable }
  let values = cells.compactMap(\.number)
  guard !values.isEmpty else { return .outsidePeriod }
  let mean = values.reduce(0, +) / Double(values.count)
  let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count)
  return .init(sqrt(variance))
}

package func monthlyHeatmapGeometricMean(_ cells: [DashboardMonthlyHeatmap.Cell])
  -> DashboardMonthlyHeatmap.Cell
{
  guard !cells.contains(.unavailable) else { return .unavailable }
  let values = cells.compactMap(\.number)
  guard !values.isEmpty else { return .outsidePeriod }
  if values.count == 1 { return .init(values[0]) }
  let product = values.reduce(1.0) { $0 * (1 + $1 / 100) }
  return .init((pow(product, 1 / Double(values.count)) - 1) * 100)
}
