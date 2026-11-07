import AppContracts
import AppInterface
import Foundation
import PortfolioCore

package struct DashboardYearlyHeatmap: Sendable {
  package struct Column: Identifiable, Sendable {
    package let id: String
    package let title: String

    package init(id: String, title: String) {
      self.id = id
      self.title = title
    }
  }
  package struct Row: Identifiable, Sendable {
    package let id: String
    package let title: String
    package let values: [Double?]

    package init(id: String, title: String, values: [Double?]) {
      self.id = id
      self.title = title
      self.values = values
    }
  }
  package let columns: [Column]
  package let rows: [Row]
  package let schema: DashboardYearlyHeatmapConfiguration.ColorSchema

  package init(
    columns: [Column], rows: [Row], schema: DashboardYearlyHeatmapConfiguration.ColorSchema
  ) {
    self.columns = columns
    self.rows = rows
    self.schema = schema
  }
}

package enum DashboardYearlyHeatmapConfiguration {
  package struct Series {
    package let id: String
    package let raw: String

    package init(id: String, raw: String) {
      self.id = id
      self.raw = raw
    }
  }

  package enum Ornament: String, CaseIterable, Sendable {
    case sum = "SUM"
    case geometricMean = "GEOMETRIC_MEAN"
    case standardDeviation = "STANDARD_DEVIATION"

    package var title: String {
      switch self {
      case .sum: L10n.text("Total Return")
      case .geometricMean: L10n.text("Geometric Mean")
      case .standardDeviation: L10n.text("Standard Deviation")
      }
    }
  }

  package enum ColorSchema: String, CaseIterable, Sendable {
    case greenYellowRed = "GREEN_YELLOW_RED"
    case greenWhiteRed = "GREEN_WHITE_RED"
    case greenGrayRed = "GREEN_GRAY_RED"
    case blueGrayOrange = "BLUE_GRAY_ORANGE"
    case yellowWhiteBlack = "YELLOW_WHITE_BLACK"

    package var title: String {
      switch self {
      case .greenYellowRed: L10n.text("Green, Yellow, Red")
      case .greenWhiteRed: L10n.text("Green, White, Red")
      case .greenGrayRed: L10n.text("Green, Grey, Red")
      case .blueGrayOrange: L10n.text("Blue, Grey, Orange")
      case .yellowWhiteBlack: L10n.text("Yellow, White, Black")
      }
    }

    package func rgb(_ percent: Double, background: UInt32) -> UInt32 {
      let normalized = min(1, max(0, (percent + 7) / 14))
      switch self {
      case .greenYellowRed:
        let hue = normalized * 2
        let middle = 0.9 * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        if hue < 1 { return pack(1, middle + 0.1, 0.1) }
        return pack(middle + 0.1, 1, 0.1)
      case .greenWhiteRed:
        return gradient(normalized, [0xff0000, background, 0x68e517])
      case .greenGrayRed:
        return gradient(
          normalized,
          [
            0xc92e25, 0xfd7f76, 0xfd9a93, 0xfcbbb7, 0xe8e8e8, 0xbbe491, 0xa1d771, 0x80c25e,
            0x397b27,
          ])
      case .blueGrayOrange:
        return gradient(
          normalized, [0xb36e3a, 0xfd9c52, 0xffceaa, 0xdddddd, 0x9ecbec, 0x3c97da, 0x2a6999])
      case .yellowWhiteBlack:
        let cutover = 12.0 / 14
        if normalized <= cutover { return gradient(normalized / cutover, [background, 0xffff00]) }
        return gradient((normalized - cutover) / (1 - cutover), [0x5b5b00, 0x000000])
      }
    }

    package static func usesDarkText(on background: UInt32) -> Bool {
      func linearChannel(_ value: UInt32) -> Double {
        let srgb = Double(value & 0xff) / 255
        return srgb <= 0.04045 ? srgb / 12.92 : pow((srgb + 0.055) / 1.055, 2.4)
      }
      let luminance =
        0.2126 * linearChannel(background >> 16) + 0.7152 * linearChannel(background >> 8)
        + 0.0722 * linearChannel(background)
      let contrastWithBlack = (luminance + 0.05) / 0.05
      let contrastWithWhite = 1.05 / (luminance + 0.05)
      return contrastWithBlack >= contrastWithWhite
    }

    private func gradient(_ fraction: Double, _ colors: [UInt32]) -> UInt32 {
      let position = fraction * Double(colors.count - 1)
      let start = min(colors.count - 2, Int(position))
      let remainder = position - Double(start)
      let channels = [16, 8, 0].map { shift -> UInt32 in
        let a = Double((colors[start] >> shift) & 0xff)
        let b = Double((colors[start + 1] >> shift) & 0xff)
        return UInt32((a + (b - a) * remainder).rounded()) << shift
      }
      return channels.reduce(0, |)
    }

    private func pack(_ red: Double, _ green: Double, _ blue: Double) -> UInt32 {
      UInt32((red * 255).rounded()) << 16 | UInt32((green * 255).rounded()) << 8
        | UInt32((blue * 255).rounded())
    }
  }

  package static let seriesKey = "DATA_SERIES"
  package static let layoutKey = "LAYOUT"
  package static let schemaKey = "COLOR_SCHEMA"

  package static func series(_ raw: String?) -> [Series] {
    guard let raw, !raw.isEmpty else { return [Series(id: "Client-totals", raw: "Client-totals")] }
    return raw.components(separatedBy: ",").map {
      Series(id: String($0.prefix(while: { $0 != ";" })), raw: $0)
    }
  }

  package static func ornaments(_ raw: String?) -> (values: Set<Ornament>, valid: Bool) {
    guard let raw, !raw.isEmpty else { return ([], true) }
    var tokens = raw.components(separatedBy: ",")
    while tokens.last?.isEmpty == true { tokens.removeLast() }
    var values: Set<Ornament> = []
    for token in tokens {
      guard let ornament = Ornament(rawValue: token) else { return (values, false) }
      values.insert(ornament)
    }
    return (values, true)
  }

  package static func set(_ ornament: Ornament, enabled: Bool, in widget: inout DashboardWidget) {
    let layout = ornaments(widget.configuration[layoutKey])
    guard layout.valid else { return }
    var values = layout.values
    if enabled { values.insert(ornament) } else { values.remove(ornament) }
    widget.configuration[layoutKey] = Ornament.allCases.filter(values.contains)
      .map(\.rawValue).joined(separator: ",")
  }

  package static func options(_ document: PortfolioDocument) -> [DashboardYearlyHeatmap.Column] {
    var columns = [
      DashboardYearlyHeatmap.Column(id: "Client-totals", title: L10n.text("Entire Portfolio"))
    ]
    for row in document.accounts {
      columns.append(.init(id: "Account" + row.id, title: L10n.text("Account · ") + row.name))
    }
    for row in document.portfolios {
      columns.append(.init(id: "Portfolio" + row.id, title: L10n.text("Portfolio · ") + row.name))
      if row.referenceAccountId != nil {
        columns.append(
          .init(id: "[+]Portfolio" + row.id, title: L10n.text("Portfolio + Account · ") + row.name))
      }
    }
    for row in document.securities {
      columns.append(.init(id: "Security" + row.id, title: L10n.text("Security · ") + row.name))
      columns.append(.init(id: "[b]Security" + row.id, title: "Benchmark · " + row.name))
    }
    let names = Dictionary(grouping: columns, by: \.title)
    return columns.map {
      names[$0.title, default: []].count > 1
        ? .init(id: $0.id, title: "\($0.title) · \($0.id)") : $0
    }
  }

  package static func editable(_ rows: [Series], in document: PortfolioDocument) -> Bool {
    let known = Set(options(document).map(\.id))
    let ids = rows.map(\.id)
    return Set(ids).count == ids.count && ids.allSatisfy(known.contains)
  }

  package static func add(
    _ id: String, to widget: inout DashboardWidget, document: PortfolioDocument
  ) {
    let rows = series(widget.configuration[seriesKey])
    guard editable(rows, in: document), rows.count < 24,
      options(document).contains(where: { $0.id == id }),
      !rows.contains(where: { $0.id == id })
    else { return }
    let new = [id, "#147d73", "SOLID", "false", "2", "true", "#147d73"].joined(separator: ";")
    widget.configuration[seriesKey] = (rows.map(\.raw) + [new]).joined(separator: ",")
  }

  package static func move(
    _ index: Int, offset: Int, in widget: inout DashboardWidget, document: PortfolioDocument
  ) {
    let rows = series(widget.configuration[seriesKey])
    let target = index + offset
    guard editable(rows, in: document), rows.indices.contains(index), rows.indices.contains(target),
      index != target
    else { return }
    var raw = rows.map(\.raw)
    raw.insert(raw.remove(at: index), at: target)
    widget.configuration[seriesKey] = raw.joined(separator: ",")
  }

  package static func remove(
    _ index: Int, from widget: inout DashboardWidget, document: PortfolioDocument
  ) {
    let rows = series(widget.configuration[seriesKey])
    guard editable(rows, in: document), rows.indices.contains(index), rows.count > 1 else { return }
    var raw = rows.map(\.raw)
    raw.remove(at: index)
    widget.configuration[seriesKey] = raw.joined(separator: ",")
  }
}

extension DashboardInterval {
  package func calendarYears() -> [Int]? {
    guard let firstDay = WorkbenchFormat.day(start), WorkbenchFormat.iso(firstDay) == start,
      let lastDay = WorkbenchFormat.day(end), WorkbenchFormat.iso(lastDay) == end,
      start <= end,
      let first = Int(start.prefix(4)), let last = Int(end.prefix(4)),
      (2...9999).contains(first), (2...9999).contains(last), last - first <= 101
    else { return nil }
    let firstYear = start.hasSuffix("-12-31") ? first + 1 : first
    return firstYear > last ? [] : Array(firstYear...last)
  }

  package static func calendarYears(_ first: Int, _ last: Int) -> Self {
    Self(
      start: String(format: "%04d-12-31", first - 1),
      end: String(format: "%04d-12-31", last))
  }
}
