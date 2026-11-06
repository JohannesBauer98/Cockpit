import PortfolioCore

enum DashboardChartStroke: String, CaseIterable, Sendable {
  case solid = "SOLID"
  case dash = "DASH"
  case dot = "DOT"
  case dashDot = "DASHDOT"
  case dashDotDot = "DASHDOTDOT"
  case none = "NONE"

  func dashPattern(width: Double) -> [Double] {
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

struct DashboardProfileStyle {
  static let maximumLineWidth: Double = 12
  private static let areaDefaults: Set<String> = [
    "Client-transferals_accumulated", "Client-invested_capital", "Client-absolute_invested_capital",
  ]

  private(set) var stroke: DashboardChartStroke = .solid
  private(set) var color: UInt32?
  private(set) var negativeColor: UInt32?
  private(set) var width: Double = 2
  private(set) var showsArea: Bool
  private(set) var isVisible = true
  private(set) var issues: [String] = []

  init(_ row: ChartProfileSeries, isReturn: Bool) {
    showsArea = !isReturn && Self.areaDefaults.contains(row.id)
    var fields = row.fields
    // Java String.split drops trailing empty fields before applying the style groups.
    while fields.last?.isEmpty == true { fields.removeLast() }
    guard fields.count >= 4 else { return }

    color = Self.colorCode(fields[1])
    if color == nil { issues.append(L10n.text("ungültige Reihenfarbe")) }
    negativeColor = color
    if let parsed = DashboardChartStroke(rawValue: fields[2]) {
      stroke = parsed
    } else {
      issues.append(L10n.text("unbekannte Linienart"))
    }
    showsArea = fields[3].lowercased() == "true"
    if fields.indices.contains(4) {
      if let parsed = Int32(fields[4]) {
        width = max(1, Double(parsed))
        if width > Self.maximumLineWidth {
          width = Self.maximumLineWidth
          issues.append(L10n.text("Linienbreite für die Anzeige begrenzt"))
        }
      } else {
        issues.append(L10n.text("ungültige Linienbreite"))
      }
    }
    if fields.indices.contains(5) { isVisible = fields[5].lowercased() == "true" }
    if fields.indices.contains(6) {
      if let parsed = Self.colorCode(fields[6]) {
        negativeColor = parsed
      } else {
        issues.append(L10n.text("ungültige Negativfarbe"))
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
