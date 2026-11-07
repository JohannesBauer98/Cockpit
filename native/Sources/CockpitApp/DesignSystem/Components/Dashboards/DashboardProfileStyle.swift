import AppContracts
import AppInterface
import PortfolioCore

package enum DashboardChartStroke: String, CaseIterable, Sendable {
  case solid = "SOLID"
  case dash = "DASH"
  case dot = "DOT"
  case dashDot = "DASHDOT"
  case dashDotDot = "DASHDOTDOT"
  case none = "NONE"

  package func dashPattern(width: Double) -> [Double] {
    let pattern: [Double]
    switch self {
    case .solid, .none: pattern = []
    case .dash: pattern = [3, 1]
    case .dot: pattern = [1, 1]
    case .dashDot: pattern = [3, 1, 1, 1]
    case .dashDotDot: pattern = [3, 1, 1, 1, 1, 1]
    }
    return pattern.map { $0 * width }
  }
}

package struct DashboardProfileStyle {
  package static let maximumLineWidth: Double = 12
  private static let areaDefaults: Set<String> = [
    "Client-transferals_accumulated", "Client-invested_capital", "Client-absolute_invested_capital",
  ]

  private(set) package var stroke: DashboardChartStroke = .solid
  private(set) package var color: UInt32?
  private(set) package var negativeColor: UInt32?
  private(set) package var width: Double = 2
  private(set) package var showsArea: Bool
  private(set) package var isVisible = true
  private(set) package var issues: [String] = []

  package init(_ row: ChartProfileSeries, isReturn: Bool) {
    showsArea = !isReturn && Self.areaDefaults.contains(row.id)
    var fields = row.fields
    // Java String.split drops trailing empty fields before applying the style groups.
    while fields.last?.isEmpty == true { fields.removeLast() }
    guard fields.count >= 4 else { return }

    color = Self.colorCode(fields[1])
    if color == nil { issues.append(L10n.text("invalid series colour")) }
    negativeColor = color
    if let parsed = DashboardChartStroke(rawValue: fields[2]) {
      stroke = parsed
    } else {
      issues.append(L10n.text("unknown line style"))
    }
    showsArea = fields[3].lowercased() == "true"
    if fields.indices.contains(4) {
      if let parsed = Int32(fields[4]) {
        width = max(1, Double(parsed))
        if width > Self.maximumLineWidth {
          width = Self.maximumLineWidth
          issues.append(L10n.text("line width limited for display"))
        }
      } else {
        issues.append(L10n.text("invalid line width"))
      }
    }
    if fields.indices.contains(5) { isVisible = fields[5].lowercased() == "true" }
    if fields.indices.contains(6) {
      if let parsed = Self.colorCode(fields[6]) {
        negativeColor = parsed
      } else {
        issues.append(L10n.text("invalid colour for negative values"))
      }
    }
  }

  private static func colorCode(_ value: String) -> UInt32? {
    guard value.hasPrefix("#") else { return nil }
    let hex = value.dropFirst()
    guard hex.count == 6,
      hex.utf8.allSatisfy({
        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
      })
    else { return nil }
    return UInt32(hex, radix: 16)
  }
}
