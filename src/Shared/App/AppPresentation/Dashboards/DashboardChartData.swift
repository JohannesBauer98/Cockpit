import AppContracts
import Foundation
import PortfolioCore

package struct DashboardChartRequest: Hashable, Sendable {
  package let isReturn: Bool
  package let configurationId: String?
  package let aggregation: DashboardChartAggregation?
  package let from: String

  package init(widget: DashboardWidget, from: String) {
    isReturn = widget.type == "CHART"
    configurationId = widget.configuration["CONFIG_UUID"].flatMap { $0.isEmpty ? nil : $0 }
    aggregation =
      isReturn
      ? widget.configuration["AGGREGATION"].flatMap(DashboardChartAggregation.init(rawValue:)) : nil
    self.from = from
  }
}

package struct DashboardChartOutput: Sendable {
  package struct Series: Identifiable, Sendable {
    package let id: String
    package let label: String
    package let points: [Point]
    package let color: UInt32?
    package let width: Double
    package var stroke: DashboardChartStroke = .solid
    package let bar: Bool
    package var area = false
    package var signedBars = false
    package var negativeBarColor: UInt32? = nil

    package var drawsMarks: Bool { !points.isEmpty && (bar || stroke != .none) }

    package func colorCode(for value: Double, dark: Bool) -> UInt32? {
      guard signedBars else { return color }
      if value < 0 { return negativeBarColor ?? color ?? (dark ? 0xffb366 : 0xfd9c52) }
      return color ?? (dark ? 0x4da6ff : 0x3c97da)
    }

    package init(
      id: String, label: String, points: [Point], color: UInt32? = nil, width: Double,
      stroke: DashboardChartStroke = .solid, bar: Bool, area: Bool = false,
      signedBars: Bool = false, negativeBarColor: UInt32? = nil
    ) {
      self.id = id
      self.label = label
      self.points = points
      self.color = color
      self.width = width
      self.stroke = stroke
      self.bar = bar
      self.area = area
      self.signedBars = signedBars
      self.negativeBarColor = negativeBarColor
    }
  }
  package struct Point: Identifiable, Sendable {
    package let id: String
    package let date: Date
    package let value: Double

    package init(id: String, date: Date, value: Double) {
      self.id = id
      self.date = date
      self.value = value
    }
  }

  package let series: [Series]
  package let warnings: [String]
  package var usesProfileStyles = false
  package var usesCountValues = false

  package struct PlotLayer: Identifiable {
    package let series: Series
    package let paletteIndex: Int
    package let areaZ: Double
    package let markZ: Double
    package let groupedBar: Bool
    package var id: String { series.id }

    package init(series: Series, paletteIndex: Int, areaZ: Double, markZ: Double, groupedBar: Bool)
    {
      self.series = series
      self.paletteIndex = paletteIndex
      self.areaZ = areaZ
      self.markZ = markZ
      self.groupedBar = groupedBar
    }
  }

  package var plotLayers: [PlotLayer] {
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

  package init(
    series: [Series], warnings: [String], usesProfileStyles: Bool = false,
    usesCountValues: Bool = false
  ) {
    self.series = series
    self.warnings = warnings
    self.usesProfileStyles = usesProfileStyles
    self.usesCountValues = usesCountValues
  }
}

package struct DashboardScopedLine {
  package let label: String
  package let points: [(String, Double)]
  package let warnings: [String]

  package init(label: String, points: [(String, Double)], warnings: [String]) {
    self.label = label
    self.points = points
    self.warnings = warnings
  }
}

package struct DashboardChartCatalog {
  package let profiles: [ChartProfile]

  package init(_ profiles: [ChartProfile]?) {
    self.profiles = profiles ?? []
  }

  package func profiles(isReturn: Bool) -> [ChartProfile] {
    profiles.filter { $0.set == (isReturn ? .performance : .assets) }
  }

  package func selectedProfile(isReturn: Bool, id: String?) -> ChartProfile? {
    let available = profiles(isReturn: isReturn)
    return available.first { $0.id == id } ?? available.first
  }

  package func render(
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
          "The referenced chart configuration could not be found. The default view is shown."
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
          L10n.text("The appearance of chart series %@ was adjusted (%@).", id, details))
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
        chartDate(day).map {
          DashboardChartOutput.Point(id: day, date: $0, value: value)
        }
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
          "This view does not yet calculate %@ imported data series.",
          String(unsupported)))
    }
    return DashboardChartOutput(
      series: series, warnings: warnings + clientSeries.warnings, usesProfileStyles: true)
  }
}

package func chartDate(_ value: String) -> Date? {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .current
  let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
  guard parts.count == 3 else { return nil }
  return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}

package struct ClientChartPoints {
  package let label: String
  package let points: [(String, Double)]
  package var bar = false
  package var incomplete = false

  package init(
    label: String, points: [(String, Double)], bar: Bool = false, incomplete: Bool = false
  ) {
    self.label = label
    self.points = points
    self.bar = bar
    self.incomplete = incomplete
  }
}

package struct ClientChartSeries {
  package let timeline: [TimelinePoint]
  package let openingPayments: (() throws -> [TimelinePoint])?
  private var enriched: [TimelinePoint]?
  private(set) package var warnings: [String] = []

  package init(timeline: [TimelinePoint], openingPayments: (() throws -> [TimelinePoint])?) {
    self.timeline = timeline
    self.openingPayments = openingPayments
  }

  package mutating func points(for aspect: DashboardClientSeries, isReturn: Bool)
    -> ClientChartPoints?
  {
    let selected = !isReturn && aspect.isPaymentSeries ? paymentTimeline() : timeline
    let data = clientChartPoints(aspect, timeline: selected, isReturn: isReturn)
    if data?.incomplete == true {
      let warning =
        L10n.text(
          "Payment values are incomplete because exchange rates or transaction data are missing.")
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
          "Payments on the first day of the interval could not be calculated: %@",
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

package func clientChartPoints(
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
      return ClientChartPoints(
        label: L10n.text("Daily Return"), points: points, bar: true)
    default: return nil
    }
  }

  func map(_ label: String, _ value: (TimelinePoint) -> Double?)
    -> ClientChartPoints
  {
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
  case .totals: return map(L10n.text("Portfolio and Accounts"), { $0.value })
  case .transfers, .accumulatedTransfers:
    let accumulated = aspect == .accumulatedTransfers
    return payments(
      accumulated ? L10n.text("Cumulative Net Inflows") : L10n.text("Net Inflows"),
      accumulated: accumulated
    ) { point in
      guard let inbound = point.inbound, let outbound = point.outbound else { return nil }
      return inbound - outbound
    }
  case .investedCapital: return map(L10n.text("Starting Value + Net Inflows"), { $0.invested })
  case .absoluteInvestedCapital:
    return map(L10n.text("Invested Capital since Inception"), { $0.absoluteInvested })
  case .delta: return map(L10n.text("Change in Value after Cash Flows"), { $0.value - $0.invested })
  case .allTimeDelta:
    return map(
      L10n.text("Change in Value since Inception"),
      { point in point.absoluteInvested.map { point.value - $0 } })
  case .dividends, .accumulatedDividends:
    return payments(
      L10n.text("Dividends"), accumulated: aspect == .accumulatedDividends, { $0.dividendsNet })
  case .interest, .accumulatedInterest:
    return payments(
      L10n.text("Interest"), accumulated: aspect == .accumulatedInterest, { $0.interestNet })
  case .interestCharge, .accumulatedInterestCharge:
    return payments(
      L10n.text("Interest Charges"), accumulated: aspect == .accumulatedInterestCharge,
      { $0.interestCharges })
  case .earnings, .accumulatedEarnings:
    return payments(
      L10n.text("Income"), accumulated: aspect == .accumulatedEarnings, { $0.earningsNet })
  case .fees, .accumulatedFees:
    return payments(L10n.text("Fees"), accumulated: aspect == .accumulatedFees, { $0.fees })
  case .taxes, .accumulatedTaxes:
    return payments(L10n.text("Taxes"), accumulated: aspect == .accumulatedTaxes, { $0.taxes })
  case .dailyReturn: return nil
  }
}

package func configuredClientChart(
  _ settings: String?, timeline: [TimelinePoint],
  openingPayments: (() throws -> [TimelinePoint])? = nil
) -> DashboardChartOutput {
  let selection = DashboardClientSeriesSelection(settings)
  var clientSeries = ClientChartSeries(
    timeline: timeline, openingPayments: openingPayments)
  let series = selection.chartSeries.compactMap {
    aspect -> DashboardChartOutput.Series? in
    guard let values = clientSeries.points(for: aspect, isReturn: false) else {
      return nil
    }
    let points = values.points.compactMap { day, value in
      chartDate(day).map {
        DashboardChartOutput.Point(id: day, date: $0, value: value)
      }
    }
    return DashboardChartOutput.Series(
      id: aspect.rawValue, label: aspect.selectionLabel, points: points, color: nil, width: 1.7,
      bar: values.bar)
  }
  let warnings =
    selection.isEditable
    ? [] : [L10n.text("Some imported chart series could not be loaded.")]
  return DashboardChartOutput(series: series, warnings: warnings + clientSeries.warnings)
}

package enum DashboardChartAggregation: String, CaseIterable, Identifiable, Sendable {
  case weekly = "WEEKLY"
  case monthly = "MONTHLY"
  case quarterly = "QUARTERLY"
  case yearly = "YEARLY"

  package var id: Self { self }

  package var label: String {
    switch self {
    case .weekly: L10n.text("Weekly")
    case .monthly: L10n.text("Monthly")
    case .quarterly: L10n.text("Quarterly")
    case .yearly: L10n.text("Yearly")
    }
  }

  package func aggregate(_ points: [(String, Double)], compounding: Bool) -> [(String, Double)] {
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
