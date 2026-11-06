import Charts
import Foundation
import PortfolioCore
import SwiftUI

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
    var stroke: DashboardChartStroke = .solid
    let bar: Bool
    var area = false
    var signedBars = false
    var negativeBarColor: UInt32? = nil

    var drawsMarks: Bool { !points.isEmpty && (bar || stroke != .none) }

    func colorCode(for value: Double, dark: Bool) -> UInt32? {
      guard signedBars else { return color }
      if value < 0 { return negativeBarColor ?? color ?? (dark ? 0xffb366 : 0xfd9c52) }
      return color ?? (dark ? 0x4da6ff : 0x3c97da)
    }
  }
  struct Point: Identifiable, Sendable {
    let id: String
    let date: Date
    let value: Double
  }

  let series: [Series]
  let warnings: [String]
  var usesProfileStyles = false
  var usesCountValues = false

  struct PlotLayer: Identifiable {
    let series: Series
    let paletteIndex: Int
    let areaZ: Double
    let markZ: Double
    let groupedBar: Bool
    var id: String { series.id }
  }

  var plotLayers: [PlotLayer] {
    let indexed = Array(series.enumerated())
    guard usesProfileStyles else {
      return indexed.map {
        PlotLayer(
          series: $0.element, paletteIndex: $0.offset, areaZ: 0, markZ: 0, groupedBar: false)
      }
    }
    let reverse = indexed.reversed()
    let bars = reverse.filter { $0.element.bar }
    let ordered = bars + reverse.filter { !$0.element.bar }
    let grouped = bars.filter { !$0.element.signedBars && $0.element.drawsMarks }.count > 1
    return ordered.enumerated().map { layer, item in
      PlotLayer(
        series: item.element, paletteIndex: item.offset, areaZ: Double(layer * 2),
        markZ: Double(layer * 2 + 1),
        groupedBar: grouped && item.element.bar
          && !item.element.signedBars)
    }
  }
}

struct DashboardScopedLine {
  let label: String
  let points: [(String, Double)]
  let warnings: [String]
}

struct DashboardChartCatalog {
  let profiles: [ChartProfile]

  init(_ profiles: [ChartProfile]?) {
    self.profiles = profiles ?? []
  }

  func profiles(isReturn: Bool) -> [ChartProfile] {
    profiles.filter { $0.set == (isReturn ? .performance : .assets) }
  }

  func selectedProfile(isReturn: Bool, id: String?) -> ChartProfile? {
    let available = profiles(isReturn: isReturn)
    return available.first { $0.id == id } ?? available.first
  }

  func render(
    _ request: DashboardChartRequest, document: PortfolioDocument, overview: Overview,
    openingPayments: (() throws -> [TimelinePoint])? = nil,
    benchmark: ((String) throws -> BenchmarkResult)? = nil,
    scopedLine: (String) throws -> DashboardScopedLine? = { _ in nil }
  ) -> DashboardChartOutput {
    let configuration = selectedProfile(isReturn: request.isReturn, id: request.configurationId)
    let profile =
      configuration.flatMap {
        $0.seriesWire.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
      } ?? ChartProfileDraft.create(request.isReturn ? .performance : .assets, name: "", id: "")
    var warnings: [String] = []
    var series: [DashboardChartOutput.Series] = []
    var clientSeries = ClientChartSeries(
      timeline: overview.timeline, openingPayments: openingPayments)
    if let id = request.configurationId, configuration?.id != id {
      warnings.append(
        L10n.text(
          "Die referenzierte Diagrammkonfiguration wurde nicht gefunden. Es wird die verfügbare Standardansicht angezeigt."
        )
      )
    }
    var unsupported = 0
    for row in chartProfileSeries(profile) {
      if Task.isCancelled { break }
      let id = row.id
      guard !id.isEmpty, !series.contains(where: { $0.id == id }) else {
        continue
      }
      let style = DashboardProfileStyle(row, isReturn: request.isReturn)
      if !style.issues.isEmpty {
        let details = style.issues.joined(separator: ", ")
        warnings.append(
          L10n.text("Die Darstellung der Diagrammreihe %@ wurde angepasst (%@).", id, details))
      }
      guard style.isVisible else { continue }
      let points: [(String, Double)]
      let label: String
      var bar = false
      if let identifier = DashboardDataSeriesKind.parse(id), identifier.kind == .client,
        let aspect = DashboardClientSeries(rawValue: identifier.value),
        let client = clientSeries.points(for: aspect, isReturn: request.isReturn)
      {
        label = request.isReturn ? client.label : aspect.selectionLabel
        points = client.points
        bar = client.bar
      } else if let identifier = DashboardDataSeriesKind.parse(id),
        identifier.kind == .securityBenchmark, request.isReturn,
        let security = document.securities.first(where: { $0.id == identifier.value })
      {
        label = "\(security.name) · Benchmark"
        do {
          let result =
            try benchmark?(security.id)
            ?? calculateBenchmark(
              document, securityId: security.id, from: request.from, date: overview.date,
              currency: overview.baseCurrency)
          warnings.append(contentsOf: result.warnings.map { "\(label): \($0)" })
          points = result.timeline.map { ($0.date, $0.returnPercent) }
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
          id: id, label: label, points: values, color: style.color, width: style.width,
          stroke: style.stroke, bar: bar, area: !bar && style.showsArea && style.stroke != .none,
          signedBars: request.isReturn && id == "Client-delta_percentage",
          negativeBarColor: request.isReturn && id == "Client-delta_percentage"
            ? style.negativeColor : nil
        ))
    }
    if unsupported > 0 {
      warnings.append(
        L10n.text(
          "%@ importierte Datenreihen werden in dieser Ansicht noch nicht berechnet.",
          String(unsupported)))
    }
    return DashboardChartOutput(
      series: series, warnings: warnings + clientSeries.warnings, usesProfileStyles: true)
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
  let currency: String
  let showYAxis: Bool
  let height: CGFloat
  let showsMonetaryTrend: Bool
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<Date>()

  private let dates: [Date]
  private let layers: [DashboardChartOutput.PlotLayer]
  private let pointsByDate: [Date: [SelectedValue]]

  private struct SelectedValue {
    let point: DashboardChartOutput.Point
    let layer: DashboardChartOutput.PlotLayer
  }

  init(
    output: DashboardChartOutput, isReturn: Bool, currency: String, showYAxis: Bool = true,
    height: CGFloat = 190, showsMonetaryTrend: Bool = false
  ) {
    self.output = output
    self.isReturn = isReturn
    self.currency = currency
    self.showsMonetaryTrend = showsMonetaryTrend
    self.showYAxis = showYAxis
    self.height = height
    let layers = output.plotLayers
    self.layers = layers
    let values = layers.sorted { $0.paletteIndex < $1.paletteIndex }.flatMap { layer in
      layer.series.drawsMarks
        ? layer.series.points.map { SelectedValue(point: $0, layer: layer) }
        : []
    }
    let grouped = Dictionary(grouping: values, by: { $0.point.date })
    pointsByDate = grouped
    dates = grouped.keys.sorted()
  }

  private var masksAmounts: Bool { hidesFinancialValues && !isReturn }

  var body: some View {
    if masksAmounts && !showsMonetaryTrend {
      FinancialPrivacyNotice(minHeight: height)
    } else {
      chartContent
    }
  }

  @ViewBuilder private var chartContent: some View {
    if dates.isEmpty {
      if output.series.contains(where: { !$0.points.isEmpty }) {
        EmptyPanel(
          L10n.text("Keine Linie sichtbar"),
          L10n.text("Das Profil unterdrückt die Striche und Flächen der Reihen."),
          symbol: "eye.slash")
      } else {
        EmptyPanel(
          L10n.text("Keine bewertbare Zeitreihe"),
          L10n.text("Für dieses Diagramm sind keine vollständigen Bewertungsdaten vorhanden."),
          symbol: "chart.xyaxis.line")
      }
    } else {
      let date = selection.value
      let selected = date.flatMap { pointsByDate[$0] } ?? []
      let scale = masksAmounts
        ? chartTrendScale(layers.lazy.flatMap { $0.series.points.lazy.map(\.value) })
        : 1
      let chart = Chart {
        ForEach(layers) { layer in
          let series = layer.series
          let stroke = output.usesProfileStyles
            ? StrokeStyle(
              lineWidth: series.width,
              dash: series.stroke.dashPattern(width: series.width).map { CGFloat($0) })
            : WorkbenchChartStyle.lineStroke
          ForEach(series.points) { point in
            if series.bar {
              barMark(point, layer: layer, scale: scale)
            } else if series.stroke == .none {
              // A visible NONE series still contributes to the original axis range.
              LineMark(
                x: .value(L10n.text("Datum"), point.date),
                y: .value(L10n.text("Wert"), point.value / scale),
                series: .value(L10n.text("Datenreihe"), series.id)
              )
              .opacity(0).accessibilityHidden(true)
            } else {
              if series.area || (!output.usesProfileStyles && layers.count == 1) {
                let area = AreaMark(
                  x: .value(L10n.text("Datum"), point.date),
                  y: .value(L10n.text("Wert"), point.value / scale),
                  series: .value(L10n.text("Datenreihe"), series.id), stacking: .unstacked
                ).zIndex(layer.areaZ)
                area.foregroundStyle(
                  WorkbenchChartStyle.areaGradient(color(series, index: layer.paletteIndex)))
              }
              LineMark(
                x: .value(L10n.text("Datum"), point.date),
                y: .value(L10n.text("Wert"), point.value / scale),
                series: .value(L10n.text("Datenreihe"), series.id)
              )
              .foregroundStyle(color(series, index: layer.paletteIndex))
              .lineStyle(stroke)
              .zIndex(layer.markZ)
              if series.points.count == 1 || point.date == date {
                PointMark(
                  x: .value(L10n.text("Datum"), point.date),
                  y: .value(L10n.text("Wert"), point.value / scale)
                )
                .foregroundStyle(color(series, index: layer.paletteIndex))
                .symbolSize(35)
                .zIndex(layer.markZ + 0.5)
                .accessibilityHidden(series.points.count != 1)
              }
            }
          }
        }
        if let date, !selected.isEmpty {
          ChartSelectionRule(date: date)
        }
      }
      .chartPointerSelection($selection) { proxy, location, _ in
        nearestChartValue(to: proxy.value(atX: location.x, as: Date.self), in: dates)
      }
      .workbenchDateAxis(spansYears: dates.first.map(year) != dates.last.map(year))
      .workbenchValueAxis(showLabels: showYAxis && !masksAmounts, format: axisLabel)
      .frame(height: height)
      .accessibilityLabel(
        isReturn ? L10n.text("Renditeentwicklung") : L10n.text("Vermögensentwicklung"))
      if output.usesProfileStyles && output.series.contains(where: { $0.bar && $0.drawsMarks }) {
        chart.chartXScale(range: .plotDimension(padding: 8))
      } else {
        chart
      }
      ChartDetailStrip(
        title: selected.isEmpty ? nil : date.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0)) },
        values: masksAmounts ? [] : selected.map { entry in
          let value = entry.point.value
          return ChartDetailValue(
            label: entry.layer.series.label,
            value: detailValue(value),
            color: color(entry.layer.series, index: entry.layer.paletteIndex, value: value))
        }
      )
      .onChange(of: dates.first) { _, _ in selection.reset() }
      .onChange(of: dates.last) { _, _ in selection.reset() }
      .onChange(of: masksAmounts) { _, _ in selection.reset() }
      .onChange(of: layers.map(\.id)) { _, _ in selection.reset() }
      .onChange(of: currency) { _, _ in selection.reset() }
    }
    if output.series.contains(where: { !$0.points.isEmpty }) {
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], alignment: .leading, spacing: 3
      ) {
        ForEach(Array(output.series.enumerated()), id: \.element.id) { index, series in
          legend(series, index: index)
        }
      }.font(.caption2)
    }
    DataWarnings(title: L10n.text("Diagrammhinweise"), messages: output.warnings)
  }

  private func axisLabel(_ value: Double) -> String {
    if isReturn { return WorkbenchFormat.percent(value) }
    return value.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale))
  }

  private func detailValue(_ value: Double) -> String {
    if isReturn { return WorkbenchFormat.percent(value, signed: true) }
    if output.usesCountValues {
      return value.formatted(.number.precision(.fractionLength(0)).locale(WorkbenchFormat.locale))
    }
    return WorkbenchFormat.money(value, currency)
  }

  private func year(_ date: Date) -> Int {
    WorkbenchFormat.calendar.component(.year, from: date)
  }

  @ChartContentBuilder private func barMark(
    _ point: DashboardChartOutput.Point, layer: DashboardChartOutput.PlotLayer, scale: Double
  ) -> some ChartContent {
    let mark = BarMark(
      x: .value(L10n.text("Datum"), point.date), y: .value(L10n.text("Wert"), point.value / scale),
      stacking: output.usesProfileStyles ? .unstacked : .standard
    )
    .foregroundStyle(
      WorkbenchChartStyle.barGradient(
        color(layer.series, index: layer.paletteIndex, value: point.value),
        isNegative: point.value < 0)
    )
    .cornerRadius(3)
    .opacity(selection.value == nil || selection.value == point.date ? 1 : 0.48)
    .zIndex(layer.markZ)
    if layer.groupedBar {
      mark.position(by: .value(L10n.text("Zahlungsreihe"), layer.id))
    } else {
      mark
    }
  }

  @ViewBuilder private func legend(_ series: DashboardChartOutput.Series, index: Int) -> some View {
    let primary = color(series, index: index)
    let negative = color(series, index: index, value: -1)
    if series.signedBars && primary != negative {
      Label {
        Text(series.label).lineLimit(1)
      } icon: {
        HStack(spacing: 2) {
          Image(systemName: "plus.square.fill").foregroundStyle(primary)
          Image(systemName: "minus.square.fill").foregroundStyle(negative)
        }
        .accessibilityHidden(true)
      }
      .help(
        L10n.text("%@ mit getrennten Farben für nichtnegative und negative Werte", series.label)
      )
      .accessibilityHint(L10n.text("Zwei Farben für nichtnegative und negative Werte"))
    } else if !series.bar && series.stroke == .none {
      Label(series.label, systemImage: "eye.slash")
        .foregroundStyle(.secondary).lineLimit(1)
        .help(L10n.text("Linie ausgeblendet")).accessibilityHint(L10n.text("Linie ausgeblendet"))
    } else {
      Label(series.label, systemImage: series.bar ? "chart.bar" : "minus")
        .foregroundStyle(primary).lineLimit(1).help(series.label)
    }
  }

  private func color(
    _ series: DashboardChartOutput.Series, index: Int, value: Double = 0
  ) -> Color {
    let positive = WorkbenchChartStyle.seriesColor(at: index)
    guard series.signedBars && value < 0 else { return positive }
    return positive == WorkbenchChartStyle.muted
      ? WorkbenchChartStyle.primary : WorkbenchChartStyle.muted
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
        L10n.text(
          "Zahlungswerte sind wegen fehlender Wechselkurse oder Buchungsdaten unvollständig.")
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
        L10n.text(
          "Zahlungen am ersten Intervalltag konnten nicht berechnet werden: %@",
          error.localizedDescription)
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
      return ClientChartPoints(label: L10n.text("Tagesrendite"), points: points, bar: true)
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
  case .totals: return map(L10n.text("Depot und Konten"), { $0.value })
  case .transfers, .accumulatedTransfers:
    let accumulated = aspect == .accumulatedTransfers
    return payments(
      accumulated ? L10n.text("Kumulierte Nettozuflüsse") : L10n.text("Nettozuflüsse"),
      accumulated: accumulated
    ) { point in
      guard let inbound = point.inbound, let outbound = point.outbound else { return nil }
      return inbound - outbound
    }
  case .investedCapital: return map(L10n.text("Anfangswert + Nettozuflüsse"), { $0.invested })
  case .absoluteInvestedCapital:
    return map(L10n.text("Investiertes Kapital seit Beginn"), { $0.absoluteInvested })
  case .delta: return map(L10n.text("Wertänderung nach Kapitalflüssen"), { $0.value - $0.invested })
  case .allTimeDelta:
    return map(
      L10n.text("Wertänderung seit Beginn"),
      { point in point.absoluteInvested.map { point.value - $0 } })
  case .dividends, .accumulatedDividends:
    return payments(
      L10n.text("Dividenden"), accumulated: aspect == .accumulatedDividends, { $0.dividendsNet })
  case .interest, .accumulatedInterest:
    return payments(
      L10n.text("Zinsen"), accumulated: aspect == .accumulatedInterest, { $0.interestNet })
  case .interestCharge, .accumulatedInterestCharge:
    return payments(
      L10n.text("Zinsbelastungen"), accumulated: aspect == .accumulatedInterestCharge,
      { $0.interestCharges })
  case .earnings, .accumulatedEarnings:
    return payments(
      L10n.text("Erträge"), accumulated: aspect == .accumulatedEarnings, { $0.earningsNet })
  case .fees, .accumulatedFees:
    return payments(L10n.text("Gebühren"), accumulated: aspect == .accumulatedFees, { $0.fees })
  case .taxes, .accumulatedTaxes:
    return payments(L10n.text("Steuern"), accumulated: aspect == .accumulatedTaxes, { $0.taxes })
  case .dailyReturn: return nil
  }
}

func configuredClientChart(
  _ settings: String?, timeline: [TimelinePoint],
  openingPayments: (() throws -> [TimelinePoint])? = nil
) -> DashboardChartOutput {
  let selection = DashboardClientSeriesSelection(settings)
  var clientSeries = ClientChartSeries(timeline: timeline, openingPayments: openingPayments)
  let series = selection.chartSeries.compactMap {
    aspect -> DashboardChartOutput.Series? in
    guard let values = clientSeries.points(for: aspect, isReturn: false) else {
      return nil
    }
    let points = values.points.compactMap { day, value in
      chartDate(day).map { DashboardChartOutput.Point(id: day, date: $0, value: value) }
    }
    return DashboardChartOutput.Series(
      id: aspect.rawValue, label: aspect.selectionLabel, points: points, color: nil, width: 1.7,
      bar: values.bar)
  }
  let warnings =
    selection.isEditable
    ? [] : [L10n.text("Einige importierte Diagrammreihen konnten nicht geladen werden.")]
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
    case .weekly: L10n.text("Wöchentlich")
    case .monthly: L10n.text("Monatlich")
    case .quarterly: L10n.text("Quartalsweise")
    case .yearly: L10n.text("Jährlich")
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
