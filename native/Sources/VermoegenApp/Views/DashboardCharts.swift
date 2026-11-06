import Charts
import Foundation
import PortfolioCore
import SwiftUI

#if canImport(FoundationXML)
  import FoundationXML
#endif

struct DashboardChartRequest: Hashable, Sendable {
  let isReturn: Bool
  let configurationId: String?
  let aggregation: DashboardChartAggregation?
  let from: String

  init(widget: DashboardWidget, from: String) {
    isReturn = widget.type == "CHART"
    configurationId = widget.configuration["CONFIG_UUID"].flatMap { $0.isEmpty ? nil : $0 }
    aggregation =
      isReturn
      ? widget.configuration["AGGREGATION"].flatMap(DashboardChartAggregation.init(rawValue:)) : nil
    self.from = from
  }
}

struct DashboardChartOutput: Sendable {
  struct Series: Identifiable, Sendable {
    let id: String
    let label: String
    let points: [Point]
    let color: UInt32?
    let width: Double
    let dashed: Bool
    let bar: Bool
    var area = false
  }
  struct Point: Identifiable, Sendable {
    let id: String
    let date: Date
    let value: Double
  }

  let series: [Series]
  let warnings: [String]
}

struct DashboardScopedLine {
  let label: String
  let points: [(String, Double)]
  let warnings: [String]
}

struct DashboardChartProfile: Identifiable, Equatable {
  let id: String
  let name: String
}

struct DashboardChartCatalog {
  private struct Configuration {
    let profile: DashboardChartProfile
    let data: String
  }
  private var sets: [String: [Configuration]] = [:]

  init(rawXML: String?) {
    guard let rawXML, let start = rawXML.range(of: "<configurationSets>"),
      let end = rawXML.range(of: "</configurationSets>", range: start.upperBound..<rawXML.endIndex),
      let document = try? XMLDocument(
        xmlString: String(rawXML[start.lowerBound..<end.upperBound]),
        options: [.nodeLoadExternalEntitiesNever]),
      let entries = document.rootElement()?.elements(forName: "entry")
    else { return }
    for entry in entries {
      guard let key = entry.elements(forName: "string").first?.stringValue,
        ["PerformanceChartView-PICKER", "StatementOfAssetsHistoryView-PICKER"].contains(key),
        let configurations = entry.elements(forName: "config-set").first?.elements(
          forName: "configurations"
        ).first
      else { continue }
      var seen = Set<String>()
      sets[key] = configurations.elements(forName: "config").compactMap { config in
        guard let id = config.elements(forName: "uuid").first?.stringValue,
          !id.isEmpty, seen.insert(id).inserted
        else { return nil }
        let name = config.elements(forName: "name").first?.stringValue ?? ""
        let data = config.elements(forName: "data").first?.stringValue ?? ""
        return Configuration(
          profile: DashboardChartProfile(id: id, name: name.isEmpty ? "Unbenannt" : name),
          data: data)
      }
    }
  }

  func profiles(isReturn: Bool) -> [DashboardChartProfile] {
    configurations(isReturn: isReturn).map(\.profile)
  }

  private func configurations(isReturn: Bool) -> [Configuration] {
    let key = isReturn ? "PerformanceChartView-PICKER" : "StatementOfAssetsHistoryView-PICKER"
    return sets[key] ?? []
  }

  func render(
    _ request: DashboardChartRequest, document: PortfolioDocument, overview: Overview,
    openingPayments: (() throws -> [TimelinePoint])? = nil,
    scopedLine: (String) throws -> DashboardScopedLine? = { _ in nil }
  ) -> DashboardChartOutput {
    let available = configurations(isReturn: request.isReturn)
    let configuration =
      available.first { $0.profile.id == request.configurationId } ?? available.first
    let setting = configuration?.data ?? ""
    let specs =
      setting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? (request.isReturn ? ["Client-totals"] : ["Client-totals", "Client-transferals"])
      : setting.split(separator: ",").map(String.init)
    var warnings: [String] = []
    var series: [DashboardChartOutput.Series] = []
    var clientSeries = ClientChartSeries(
      timeline: overview.timeline, openingPayments: openingPayments)
    if let id = request.configurationId, configuration?.profile.id != id {
      warnings.append(
        "Die referenzierte Diagrammkonfiguration wurde nicht gefunden. Es wird die verfügbare Standardansicht angezeigt."
      )
    }
    var unsupported = 0
    for spec in specs {
      let fields = spec.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
      guard let id = fields.first, !id.isEmpty, !series.contains(where: { $0.id == id }) else {
        continue
      }
      if fields.indices.contains(5), fields[5].lowercased() == "false" { continue }
      let color = fields.indices.contains(1) ? parseColor(fields[1]) : nil
      let width = fields.indices.contains(4) ? min(4, max(0.5, Double(fields[4]) ?? 1.5)) : 1.8
      let dashed = fields.indices.contains(2) && fields[2].contains("DASH")
      let area = fields.indices.contains(3) && fields[3].lowercased() == "true"
      let points: [(String, Double)]
      let label: String
      var bar = false
      if let identifier = DashboardDataSeriesKind.parse(id), identifier.kind == .client,
        let aspect = DashboardClientSeries(rawValue: identifier.value),
        let client = clientSeries.points(for: aspect, isReturn: request.isReturn)
      {
        label = client.label
        points = client.points
        bar = client.bar
      } else if let identifier = DashboardDataSeriesKind.parse(id),
        identifier.kind == .securityBenchmark, request.isReturn,
        let security = document.securities.first(where: { $0.id == identifier.value })
      {
        label = security.name
        do {
          let benchmark = try calculateBenchmark(
            document, securityId: security.id, from: request.from, date: overview.date,
            currency: overview.baseCurrency)
          warnings.append(contentsOf: benchmark.warnings.map { "\(label): \($0)" })
          points = benchmark.timeline.map { ($0.date, $0.returnPercent) }
        } catch {
          warnings.append("\(label): \(error.localizedDescription)")
          continue
        }
      } else {
        do {
          guard let scoped = try scopedLine(id) else {
            unsupported += 1
            continue
          }
          label = scoped.label
          points = scoped.points
          warnings.append(contentsOf: scoped.warnings.map { "\(label): \($0)" })
        } catch {
          warnings.append("\(id): \(error.localizedDescription)")
          continue
        }
      }
      let displayed = request.aggregation.map { $0.aggregate(points, compounding: bar) } ?? points
      let values = displayed.compactMap { day, value in
        chartDate(day).map { DashboardChartOutput.Point(id: day, date: $0, value: value) }
      }
      series.append(
        DashboardChartOutput.Series(
          id: id, label: label, points: values, color: color, width: width, dashed: dashed,
          bar: bar, area: area
        ))
    }
    if unsupported > 0 {
      warnings.append(
        "\(unsupported) importierte Datenreihen werden in dieser Ansicht noch nicht berechnet.")
    }
    return DashboardChartOutput(series: series, warnings: warnings + clientSeries.warnings)
  }

  private func parseColor(_ value: String) -> UInt32? {
    let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
    guard hex.count == 6 else { return nil }
    return UInt32(hex, radix: 16)
  }
}

private func chartDate(_ value: String) -> Date? {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .current
  let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
  guard parts.count == 3 else { return nil }
  return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}

struct DashboardSeriesChart: View {
  let output: DashboardChartOutput
  let isReturn: Bool
  var showYAxis = true
  var height: CGFloat = 190

  var body: some View {
    if output.series.allSatisfy({ $0.points.isEmpty }) {
      EmptyPanel(
        "Keine bewertbare Zeitreihe",
        "Für dieses Diagramm sind keine vollständigen Bewertungsdaten vorhanden.",
        symbol: "chart.xyaxis.line")
    } else {
      Chart {
        ForEach(Array(output.series.enumerated()), id: \.element.id) { index, series in
          ForEach(series.points) { point in
            if series.bar {
              BarMark(x: .value("Datum", point.date), y: .value("Wert", point.value))
                .foregroundStyle(color(series, index: index).opacity(0.75))
            } else {
              if series.area {
                AreaMark(
                  x: .value("Datum", point.date), y: .value("Wert", point.value),
                  series: .value("Datenreihe", series.id), stacking: .unstacked
                ).foregroundStyle(color(series, index: index).opacity(0.18))
              }
              LineMark(
                x: .value("Datum", point.date), y: .value("Wert", point.value),
                series: .value("Datenreihe", series.id)
              )
              .foregroundStyle(color(series, index: index))
              .lineStyle(StrokeStyle(lineWidth: series.width, dash: series.dashed ? [4, 3] : []))
            }
          }
        }
      }.chartYAxis {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
          if showYAxis {
            AxisValueLabel {
              if let number = value.as(Double.self) {
                Text(
                  isReturn
                    ? WorkbenchFormat.percent(number)
                    : number.formatted(
                      .number.notation(.compactName).locale(WorkbenchFormat.locale)))
              }
            }
          }
        }
      }.frame(height: height).accessibilityLabel(
        isReturn ? "Renditeentwicklung" : "Vermögensentwicklung")
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], alignment: .leading, spacing: 3
      ) {
        ForEach(Array(output.series.enumerated()), id: \.element.id) { index, series in
          Label(series.label, systemImage: series.bar ? "chart.bar" : "minus")
            .foregroundStyle(color(series, index: index)).lineLimit(1).help(series.label)
        }
      }.font(.caption2)
    }
    DataWarnings(title: "Diagrammhinweise", messages: output.warnings)
  }

  private func color(_ series: DashboardChartOutput.Series, index: Int) -> Color {
    series.color.map(dashboardColor) ?? WorkbenchStyle.palette[index % WorkbenchStyle.palette.count]
  }
}

private struct ClientChartPoints {
  let label: String
  let points: [(String, Double)]
  var bar = false
  var incomplete = false
}

private struct ClientChartSeries {
  let timeline: [TimelinePoint]
  let openingPayments: (() throws -> [TimelinePoint])?
  private var enriched: [TimelinePoint]?
  private(set) var warnings: [String] = []

  init(timeline: [TimelinePoint], openingPayments: (() throws -> [TimelinePoint])?) {
    self.timeline = timeline
    self.openingPayments = openingPayments
  }

  mutating func points(for aspect: DashboardClientSeries, isReturn: Bool) -> ClientChartPoints? {
    let selected = !isReturn && aspect.isPaymentSeries ? paymentTimeline() : timeline
    let data = clientChartPoints(aspect, timeline: selected, isReturn: isReturn)
    if data?.incomplete == true {
      let warning =
        "Zahlungswerte sind wegen fehlender Wechselkurse oder Buchungsdaten unvollständig."
      if !warnings.contains(warning) { warnings.append(warning) }
    }
    return data
  }

  private mutating func paymentTimeline() -> [TimelinePoint] {
    guard let openingPayments else { return timeline }
    if let enriched { return enriched }
    do {
      let points = try openingPayments()
      enriched = points
      return points
    } catch {
      warnings.append(
        "Zahlungen am ersten Intervalltag konnten nicht berechnet werden: \(error.localizedDescription)"
      )
      enriched = []
      return []
    }
  }
}

extension DashboardClientSeries {
  fileprivate var isPaymentSeries: Bool {
    switch self {
    case .totals, .investedCapital, .absoluteInvestedCapital, .delta, .allTimeDelta, .dailyReturn:
      return false
    default: return true
    }
  }
}

private func clientChartPoints(
  _ aspect: DashboardClientSeries, timeline: [TimelinePoint], isReturn: Bool
) -> ClientChartPoints? {
  if isReturn {
    switch aspect {
    case .totals:
      return ClientChartPoints(
        label: "Portfolio",
        points: timeline.compactMap { point in point.returnPercent.map { (point.date, $0) } })
    case .dailyReturn:
      var previous: Double?
      let points = timeline.compactMap { point -> (String, Double)? in
        defer { previous = point.returnPercent }
        guard let previous, let value = point.returnPercent, previous > -100 else { return nil }
        return (point.date, ((100 + value) / (100 + previous) - 1) * 100)
      }
      return ClientChartPoints(label: "Tagesrendite", points: points, bar: true)
    default: return nil
    }
  }

  func map(_ label: String, _ value: (TimelinePoint) -> Double?) -> ClientChartPoints {
    ClientChartPoints(
      label: label, points: timeline.compactMap { point in value(point).map { (point.date, $0) } })
  }
  func payments(_ label: String, accumulated: Bool, _ value: (TimelinePoint) -> Double?)
    -> ClientChartPoints
  {
    var running: Double? = 0
    var incomplete = false
    let points = timeline.compactMap { point -> (String, Double)? in
      guard let amount = value(point) else {
        incomplete = true
        running = nil
        return nil
      }
      if !accumulated { return (point.date, amount) }
      guard let total = running else { return nil }
      let next = total + amount
      running = next
      return (point.date, next)
    }
    return ClientChartPoints(
      label: label, points: points, bar: !accumulated, incomplete: incomplete)
  }
  switch aspect {
  case .totals: return map("Depot und Konten", { $0.value })
  case .transfers, .accumulatedTransfers:
    let accumulated = aspect == .accumulatedTransfers
    return payments(
      accumulated ? "Kumulierte Nettozuflüsse" : "Nettozuflüsse", accumulated: accumulated
    ) { point in
      guard let inbound = point.inbound, let outbound = point.outbound else { return nil }
      return inbound - outbound
    }
  case .investedCapital: return map("Anfangswert + Nettozuflüsse", { $0.invested })
  case .absoluteInvestedCapital:
    return map("Investiertes Kapital seit Beginn", { $0.absoluteInvested })
  case .delta: return map("Wertänderung nach Kapitalflüssen", { $0.value - $0.invested })
  case .allTimeDelta:
    return map(
      "Wertänderung seit Beginn", { point in point.absoluteInvested.map { point.value - $0 } })
  case .dividends, .accumulatedDividends:
    return payments("Dividenden", accumulated: aspect == .accumulatedDividends, { $0.dividendsNet })
  case .interest, .accumulatedInterest:
    return payments(
      "Zinsen", accumulated: aspect == .accumulatedInterest, { $0.interestNet })
  case .interestCharge, .accumulatedInterestCharge:
    return payments(
      "Zinsbelastungen", accumulated: aspect == .accumulatedInterestCharge, { $0.interestCharges })
  case .earnings, .accumulatedEarnings:
    return payments("Erträge", accumulated: aspect == .accumulatedEarnings, { $0.earningsNet })
  case .fees, .accumulatedFees:
    return payments("Gebühren", accumulated: aspect == .accumulatedFees, { $0.fees })
  case .taxes, .accumulatedTaxes:
    return payments("Steuern", accumulated: aspect == .accumulatedTaxes, { $0.taxes })
  case .dailyReturn: return nil
  }
}

func configuredClientChart(
  _ settings: String?, timeline: [TimelinePoint],
  openingPayments: (() throws -> [TimelinePoint])? = nil
) -> DashboardChartOutput {
  let raw =
    settings?.split(separator: ",").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    } ?? []
  let aspects: [DashboardClientSeries] =
    raw.isEmpty
    ? [.totals, .investedCapital, .delta] : raw.compactMap(DashboardClientSeries.init(rawValue:))
  var unique: Set<DashboardClientSeries> = []
  var clientSeries = ClientChartSeries(timeline: timeline, openingPayments: openingPayments)
  let series = aspects.filter { unique.insert($0).inserted }.compactMap {
    aspect -> DashboardChartOutput.Series? in
    guard let values = clientSeries.points(for: aspect, isReturn: false) else {
      return nil
    }
    let points = values.points.compactMap { day, value in
      chartDate(day).map { DashboardChartOutput.Point(id: day, date: $0, value: value) }
    }
    return DashboardChartOutput.Series(
      id: aspect.rawValue, label: values.label, points: points, color: nil, width: 1.7,
      dashed: false, bar: values.bar)
  }
  let warnings =
    !raw.isEmpty && series.count < Set(raw).count
    ? ["Einige konfigurierte Datenreihen werden in dieser Ansicht noch nicht ausgewertet."] : []
  return DashboardChartOutput(series: series, warnings: warnings + clientSeries.warnings)
}

enum DashboardChartAggregation: String, CaseIterable, Identifiable, Sendable {
  case weekly = "WEEKLY"
  case monthly = "MONTHLY"
  case quarterly = "QUARTERLY"
  case yearly = "YEARLY"

  var id: Self { self }

  var label: String {
    switch self {
    case .weekly: "Wöchentlich"
    case .monthly: "Monatlich"
    case .quarterly: "Quartalsweise"
    case .yearly: "Jährlich"
    }
  }

  func aggregate(_ points: [(String, Double)], compounding: Bool) -> [(String, Double)] {
    var calendar = WorkbenchFormat.calendar
    calendar.firstWeekday = 2
    var result: [(String, Double)] = []
    var bucket: String?
    for (day, value) in points {
      guard let date = WorkbenchFormat.day(day) else { continue }
      let key: String =
        switch self {
        case .weekly:
          calendar.dateInterval(of: .weekOfYear, for: date).map { WorkbenchFormat.iso($0.start) }
            ?? day
        case .monthly: String(day.prefix(7))
        case .quarterly:
          String(day.prefix(4)) + "-" + String((calendar.component(.month, from: date) - 1) / 3)
        case .yearly: String(day.prefix(4))
        }
      if bucket != key || result.isEmpty {
        result.append((day, value))
      } else {
        let prior = result.removeLast().1
        let combined = compounding ? ((1 + prior / 100) * (1 + value / 100) - 1) * 100 : value
        result.append((day, combined))
      }
      bucket = key
    }
    return result
  }
}

func dashboardColor(_ code: UInt32) -> Color {
  Color(
    red: Double(code >> 16 & 0xff) / 255,
    green: Double(code >> 8 & 0xff) / 255,
    blue: Double(code & 0xff) / 255)
}

func dashboardChartHeight(_ raw: String?) -> CGFloat {
  switch raw {
  case "SMALLER": 70
  case "NORMAL": 140
  case "BIGGER": 210
  case "TWOX": 280
  case "THREEX": 420
  case "FOURX": 560
  case "FIVEX": 700
  default: 190
  }
}
