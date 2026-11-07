import ReferenceCases
@testable import VermoegenApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkChartProfileStyles() throws {
  struct Original: Decodable {
    struct Row: Decodable {
      let id: String
      let stroke: String
      let width: Int
      let showArea: Bool
      let visible: Bool
      let color: String
      let negativeColor: String
      let line: Bool
    }
    struct Sample: Decodable {
      let id: String
      let isReturn: Bool
      let wire: String
      let rows: [Row]?
      let error: String?
    }
    let lineStyles: [String]
    let cases: [Sample]
  }
  let original = try JSONDecoder().decode(
    Original.self, from: Data(contentsOf: ReferenceCase(id: "dashboards/chart-profile-style").file("oracle/chart-profile-style")))
  let originalStrokePatterns: [String: [Double]] = [
    "NONE": [], "SOLID": [], "DASH": [3, 1], "DOT": [1, 1],
    "DASHDOT": [3, 1, 1, 1], "DASHDOTDOT": [3, 1, 1, 1, 1, 1],
  ]
  try require(
    original.cases.count == 21
      && Set(original.lineStyles) == Set(DashboardChartStroke.allCases.map(\.rawValue)),
    "The 21 PP style cases cover all six original line types")
  let document = try parsePortfolioXML(
    String(contentsOf: ReferenceCase(id: "payments/payments-charges").file("input/payments-charges"), encoding: .utf8))
  let interval = DashboardInterval(start: "2024-12-31", end: "2025-06-30")
  func render(_ wire: String, isReturn: Bool) throws -> DashboardChartOutput {
    let kind: DashboardWidgetKind = isReturn ? .returnChart : .assetChart
    let profile = ChartProfile(
      id: "styles", set: isReturn ? .performance : .assets, name: "Stile", seriesWire: wire)
    var scoped = document
    scoped.chartProfiles = [profile]
    var cache = DashboardReportCache(document: scoped, costMethod: "fifo")
    let result = cache.evaluate(
      DashboardWidget(type: kind.rawValue, configuration: ["CONFIG_UUID": profile.id]),
      kind: kind, interval: interval)
    guard case .chart(let output, let rendersReturn) = result.report, rendersReturn == isReturn else {
      throw CheckFailure(description: "The saved style is missing from the chart")
    }
    try require(
      scoped.chartProfiles == [profile] && output.usesProfileStyles,
      "The renderer applies styles while preserving the original wire value")
    return output
  }
  func rgb(_ hex: String) -> UInt32? { UInt32(hex.dropFirst(), radix: 16) }

  for sample in original.cases {
    let output = try render(sample.wire, isReturn: sample.isReturn)
    if sample.error != nil {
      try require(
        !output.warnings.isEmpty && output.series.count == 1,
        "The original style issue in \(sample.id) remains visible and protected")
      continue
    }
    if sample.id == "defaults-unresolved-performance" {
      try require(
        output.series.isEmpty && !output.warnings.isEmpty,
        "An unresolved data series has no substitute return")
      continue
    }
    let visible = (sample.rows ?? []).filter(\.visible)
    try require(
      output.series.map(\.id) == visible.map(\.id),
      "Original visibility and legend order in \(sample.id)")
    for (series, row) in zip(output.series, visible) {
      let width = Double(max(1, row.width))
      try require(
        series.stroke.rawValue == row.stroke && series.width == width && series.bar == !row.line
          && series.area == (row.line && row.showArea && row.stroke != "NONE")
          && series.drawsMarks == (!series.points.isEmpty && (!row.line || row.stroke != "NONE"))
          && series.stroke.dashPattern(width: width)
            == originalStrokePatterns[row.stroke]?.map { $0 * width },
        "Dash, Cocoa pattern, width, fill, and marker follow PP in \(sample.id)")
      if row.color == "#336699" {
        try require(
          series.color == rgb(row.color)
            && series.negativeBarColor == (series.signedBars ? rgb(row.negativeColor) : nil),
          "Explicit colors and legacy negative color in \(sample.id)")
      } else if !sample.wire.isEmpty {
        try require(
          series.color == nil && series.negativeBarColor == nil,
          "A legacy style group uses theme colors for incomplete fields")
      }
    }
  }

  let signed = try render(
    "Client-delta_percentage;#336699;SOLID;false;2;true;#aa0022,Client-totals",
    isReturn: true)
  guard let daily = signed.series.first else {
    throw CheckFailure(description: "The period return with separate colors is missing")
  }
  try require(
    daily.signedBars && daily.points.contains(where: { $0.value < 0 })
      && daily.points.contains(where: { $0.value > 0 })
      && daily.points.contains(where: { $0.value == 0 })
      && daily.points.allSatisfy {
        daily.colorCode(for: $0.value, dark: false) == ($0.value < 0 ? 0xaa0022 : 0x336699)
      },
    "Sign colors apply to negative, positive, and zero points")
  let legacy = try render("Client-delta_percentage", isReturn: true)
  try require(
    legacy.series.first?.colorCode(for: 1, dark: false) == 0x3c97da
      && legacy.series.first?.colorCode(for: -1, dark: false) == 0xfd9c52
      && legacy.series.first?.colorCode(for: 1, dark: true) == 0x4da6ff
      && legacy.series.first?.colorCode(for: -1, dark: true) == 0xffb366
      && legacy.series.first?.points.map(\.value) == daily.points.map(\.value),
    "Legacy returns use theme colors and retain all financial points")
  let equalColors = try render(
    "Client-delta_percentage;#336699;SOLID;false;2;true", isReturn: true)
  try require(
    equalColors.series.first?.colorCode(for: -1, dark: false) == 0x336699,
    "The older complete style uses the primary color for negative values when field seven is absent")

  let layers = try render(
    "Client-totals,Client-interest;#336699;DOT;true;3;true;#aa0022,Client-invested_capital,"
      + "Client-fees,Client-dividends;#336699;SOLID;false;2;false,Client-absolute_delta",
    isReturn: false)
  let legend = layers.series.map(\.id)
  let plot = layers.plotLayers
  try require(
    legend == [
      "Client-totals", "Client-interest", "Client-invested_capital", "Client-fees",
      "Client-absolute_delta",
    ] && plot.map(\.id) == [
      "Client-fees", "Client-interest", "Client-absolute_delta", "Client-invested_capital",
      "Client-totals",
    ] && plot.map(\.paletteIndex) == [3, 1, 4, 2, 0]
      && plot.map(\.groupedBar) == [true, true, false, false, false]
      && plot.map(\.markZ) == [1, 3, 5, 7, 9] && plot[3].areaZ < plot[3].markZ,
    "Profile bars group behind reverse-drawn lines and preserve legend order")
  try require(
    layers.series[1].points.contains(where: { $0.value < 0 })
      && layers.series[1].colorCode(for: -1, dark: false) == 0x336699
      && !layers.series[1].area,
    "A negative payment bar uses a solid color and ignores the fill setting")

  let bounded = try render("Client-totals;#336699;DASHDOT;true;1000;true;", isReturn: false)
  try require(
    bounded.series.first?.width == DashboardProfileStyle.maximumLineWidth
      && bounded.warnings.contains { $0.contains("Linienbreite für die Anzeige begrenzt") },
    "An oversized original style is capped and flagged")
  let withoutStroke = try render("Client-totals;#336699;NONE;true;2;true", isReturn: false)
  let withStroke = try render("Client-totals;#336699;SOLID;true;2;true", isReturn: false)
  try require(
    withoutStroke.series.first?.points.map(\.value) == withStroke.series.first?.points.map(\.value)
      && withoutStroke.series.first?.drawsMarks == false && withStroke.series.first?.drawsMarks == true,
    "NONE retains axis values without drawing a line or fill")
}

struct CheckChartProfileStylesScenario: ViewCheckSuite {
  static let name = "dashboards.chartprofilestyles"
  static func run() throws { try checkChartProfileStyles() }
}
