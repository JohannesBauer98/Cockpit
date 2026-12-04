import AppCharts
import AppContracts
import AppPresentation
import Charts
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstatePoint: Equatable, Identifiable {
  let date: Date
  let series: String
  let value: Decimal
  var segment = 0
  var source: String?
  var showsMarker = true
  var barBase: Decimal = 0
  var id: String { "\(series)-\(segment)-\(date.timeIntervalSinceReferenceDate)" }
}

struct EstateTimeChart: View {
  enum MarkStyle { case line, step, bars }

  struct Periods {
    let ends: [String]
    let selected: String?
    var monthly = false
    var badge: String?
    var labels: [String: String] = [:]
    var series: [String] = []
    var unavailable: Set<String> = []
    var note: String?
    var gapLegend: String?
    var seriesColors: [String: Color] = [:]
    var inspectionLabel: String?
    var stackedBars = false
    var pointSeries: String?
    var empty: Set<String> = []
    let select: (String) -> Void

    var dates: [Date] { ends.compactMap { WorkbenchFormat.day($0) } }
    var selectedDate: Date? { WorkbenchFormat.day(selected) }
  }

  struct ReferenceLine {
    let title: String
    let amount: Decimal
  }

  let title: String
  let subtitle: String
  let currency: String
  let points: [EstatePoint]
  var style: MarkStyle = .line
  var shortDates = false
  var yearDates = false
  var incomplete = false
  var dateDomain: ClosedRange<Date>?
  var periods: Periods?
  var barSpacing: TimeInterval?
  var loading = false
  var failure: String?
  var loadingLegendItems = 0
  var seriesOrder: [String] = []
  var fillsHeight = false
  var overlaysHistoryInspection = false
  var emptyTitle: String?
  var embedded = false
  var referenceLine: ReferenceLine?
  @State private var hiddenSeries: Set<String> = []
  @State private var selection = ChartSelection<Date>()

  private var usesReportAxes: Bool { periods != nil || overlaysHistoryInspection }
  private var plotHeight: CGFloat { usesReportAxes ? (style == .bars ? 152 : 185) : 165 }
  private var showsLegend: Bool { usesReportAxes || style == .bars || referenceLine != nil }
  private var showsInlineInspection: Bool { !usesReportAxes }
  private var legendHeight: CGFloat { 22 }
  private var detailHeight: CGFloat { 28 }
  private var referenceStroke: StrokeStyle { StrokeStyle(lineWidth: 1.5, dash: [6, 4]) }
  private var contentHeight: CGFloat {
    plotHeight + (showsLegend ? legendHeight + 10 : 0) + (showsInlineInspection ? detailHeight + 10 : 0)
  }

  var body: some View {
    Group {
      if embedded {
        VStack(alignment: .leading, spacing: 10) { chartContent }
          .padding([.horizontal, .bottom], WorkbenchStyle.panelInset)
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 10) {
            PanelTitle(title: title, subtitle: subtitle) {
              if let badge = periods?.badge {
                Text(badge).font(.caption.weight(.semibold))
                  .foregroundStyle(WorkbenchStyle.blue)
                  .padding(.horizontal, 8).padding(.vertical, 4)
                  .background(WorkbenchStyle.blue.opacity(0.10), in: Capsule())
              }
            }
            chartContent
          }
          .padding(WorkbenchStyle.panelInset)
          .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        }
      }
    }
    .onChange(of: points) { _, _ in selection.reset() }
    .onChange(of: selection.pinnedValue) { _, date in
      if let date { periods?.select(WorkbenchFormat.iso(date)) }
    }
    .onChange(of: periods?.selected) { _, day in
      if let pinned = selection.pinnedValue, WorkbenchFormat.iso(pinned) != day { selection.reset() }
    }
  }

  private var chartContent: some View {
    FinancialContent(minHeight: contentHeight) {
      if loading {
        ChartLoadingPlaceholder(height: plotHeight, showsDetails: showsInlineInspection,
          legendItems: min(4, max(series.count, loadingLegendItems)), legendHeight: legendHeight,
          legendWithinPlot: !showsLegend)
          .frame(minHeight: contentHeight, alignment: .topLeading)
      } else if let failure {
        ContentUnavailableView(L10n.text("Could not calculate report"), systemImage: "exclamationmark.triangle",
          description: Text(failure)).frame(minHeight: contentHeight)
      } else if points.isEmpty && periods?.dates.isEmpty != false {
        ContentUnavailableView(emptyTitle ?? (incomplete ? L10n.text("Some values are unavailable") :
          L10n.text("No data for this period")), systemImage: "chart.xyaxis.line")
          .frame(minHeight: contentHeight)
      } else {
        plot
        if showsLegend { chartLegend.frame(minHeight: legendHeight, alignment: .leading) }
        if showsInlineInspection {
          VStack(alignment: .leading, spacing: 4) { detail }
            .frame(minHeight: detailHeight, alignment: .topLeading)
        }
      }
      if !loading && incomplete && periods == nil && !points.isEmpty {
        Label(L10n.text("Some values are unavailable"), systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder private var plot: some View {
    let automaticDomain = dates.first.flatMap { first in
      dates.last.map { last in
        first.addingTimeInterval(-interval / 2)...last.addingTimeInterval(interval / 2)
      }
    }
    if let domain = dateDomain ?? ((style == .bars || periods != nil) ? automaticDomain : nil) {
      chart.chartXScale(domain: domain).overlay(alignment: .topTrailing) { inspectionTooltip }
    } else { chart.overlay(alignment: .topTrailing) { inspectionTooltip } }
  }

  private var series: [String] {
    if let periods, !periods.series.isEmpty { return periods.series }
    if !seriesOrder.isEmpty { return seriesOrder }
    return points.map(\.series).reduce(into: []) {
      if !$0.contains($1) { $0.append($1) }
    }
  }

  private func color(for name: String) -> Color {
    if let color = periods?.seriesColors[name] { return color }
    if name == L10n.text("After estimated taxes") || name == L10n.text("Net property value") {
      return WorkbenchStyle.purple
    }
    let palette: [Color] = periods == nil
      ? [WorkbenchStyle.teal, WorkbenchStyle.blue, WorkbenchStyle.gold, .indigo, .pink, .mint]
      : [WorkbenchStyle.teal, WorkbenchStyle.blue, WorkbenchStyle.purple, WorkbenchStyle.gold]
    return palette[(series.firstIndex(of: name) ?? 0) % palette.count]
  }

  @ViewBuilder private var legendItems: some View {
    ForEach(series, id: \.self) { name in
      if periods?.stackedBars == true {
        seriesLabel(name)
      } else {
        let active = !hiddenSeries.contains(name)
        Button {
          if active { hiddenSeries.insert(name) } else { hiddenSeries.remove(name) }
        } label: {
          seriesLabel(name)
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(active ? WorkbenchStyle.teal.opacity(0.08) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(L10n.text(active ? "Series shown" : "Series hidden"))
        .accessibilityAddTraits(active ? .isSelected : [])
        .fixedSize()
      }
    }
    if periods?.stackedBars != true, style == .bars, points.contains(where: { $0.value < 0 && usesSignedColor($0.series) }) {
      Label(L10n.text("Negative cash flow"), systemImage: "square.fill")
        .font(.caption).foregroundStyle(WorkbenchStyle.negative).fixedSize()
    }
    if let gapLegend = periods?.gapLegend {
      Label(gapLegend, systemImage: "square.slash")
        .font(.caption).foregroundStyle(.secondary)
    }
    if periods?.empty.isEmpty == false {
      Label(L10n.text("No operating bookings"), systemImage: "minus")
        .font(.caption).foregroundStyle(.secondary).fixedSize()
    }
    if let referenceLine { referenceLegend(referenceLine) }
  }

  private func seriesLabel(_ name: String) -> some View {
    Label {
      Text(name).font(.caption)
    } icon: {
      Image(systemName: name == periods?.pointSeries ? "diamond.fill" :
        style == .bars ? "square.fill" : marker(for: name))
        .foregroundStyle(color(for: name))
    }.fixedSize()
  }

  private func referenceLegend(_ reference: ReferenceLine) -> some View {
    HStack(spacing: 6) {
      Path { path in
        path.move(to: CGPoint(x: 0, y: 5))
        path.addLine(to: CGPoint(x: 20, y: 5))
      }
      .stroke(WorkbenchStyle.gold, style: referenceStroke)
      .frame(width: 20, height: 10)
      .accessibilityHidden(true)
      Text(reference.title)
      FinancialValue(estateMoney(reference.amount, currency)).monospacedDigit().fontWeight(.medium)
    }
    .font(.caption)
    .fixedSize()
    .accessibilityElement(children: .combine)
  }

  private var chartLegend: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 8) { legendItems }
      VStack(alignment: .leading, spacing: 3) { legendItems }
    }
  }

  private func marker(for name: String) -> String {
    switch series.firstIndex(of: name) {
    case 1: "square.fill"
    case 2: "diamond.fill"
    default: "circle.fill"
    }
  }

  private func usesSignedColor(_ name: String) -> Bool {
    name == L10n.text("Cash flow before tax") || name == L10n.text("Running cash flow") ||
      (series.count == 1 && name == L10n.text("After estimated taxes"))
  }

  private var visiblePoints: [EstatePoint] { points.filter { !hiddenSeries.contains($0.series) } }
  private var usesThousands: Bool { (visiblePoints.map { abs($0.value) }.max() ?? 0) >= 1_000 }

  private var dates: [Date] { periods?.dates ?? Set(points.map(\.date)).sorted() }

  private var interval: TimeInterval {
    barSpacing ?? zip(dates, dates.dropFirst()).map { $1.timeIntervalSince($0) }.min()
      ?? 30 * 86400
  }

  private var chart: some View {
    let names = series
    let colors = names.map(color(for:))
    let selectedDate = periods?.selectedDate
    let spacing = interval
    return Chart {
      if let referenceLine {
        RuleMark(y: .value(referenceLine.title, NSDecimalNumber(decimal: referenceLine.amount).doubleValue))
          .foregroundStyle(WorkbenchStyle.gold)
          .lineStyle(referenceStroke)
          .accessibilityHidden(true)
      }
      ForEach(visiblePoints) { point in
        marks(for: point, selectedDate: selectedDate, names: names, colors: colors, spacing: spacing)
      }
      if let periods, !periods.empty.isEmpty {
        ForEach(periods.empty.sorted(), id: \.self) { day in
          if let date = WorkbenchFormat.day(day) {
            RuleMark(xStart: .value(L10n.text("Date"), date.addingTimeInterval(-spacing * 0.045)),
              xEnd: .value(L10n.text("Date"), date.addingTimeInterval(spacing * 0.045)),
              y: .value(L10n.text("Amount"), 0.0))
              .lineStyle(StrokeStyle(lineWidth: 2)).foregroundStyle(Color.secondary).accessibilityHidden(true)
          }
        }
      }
      if style == .bars {
        RuleMark(y: .value(L10n.text("Amount"), 0.0))
          .foregroundStyle(WorkbenchStyle.panelBorder).accessibilityHidden(true)
      }
      if let date = selection.value {
        RuleMark(x: .value(L10n.text("Date"), date)).foregroundStyle(Color.secondary.opacity(0.5))
      }
    }
    .chartForegroundStyleScale(domain: names, range: colors)
    .chartLegend(showsLegend ? .hidden : .automatic)
    .chartYAxis {
      AxisMarks(position: usesReportAxes ? .leading : .automatic) { value in
        AxisGridLine(stroke: StrokeStyle(dash: usesReportAxes && value.as(Double.self) == 0 ? [] : [3, 3]))
        AxisValueLabel {
          if let amount = value.as(Double.self) {
            if usesReportAxes && usesThousands {
              Text(L10n.text("%@k", (amount / 1000).formatted(
                .number.precision(.fractionLength(0...1)).locale(WorkbenchFormat.locale))))
            } else if usesReportAxes {
              Text(amount.formatted(.number.precision(.fractionLength(0...2)).locale(WorkbenchFormat.locale)))
            } else {
              Text(amount.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale)))
            }
          }
        }
      }
    }
    .chartYAxisLabel(!usesReportAxes || !usesThousands ? currency : "")
    .chartXAxis {
      if let periods {
        let dates = periods.dates
        let stride = max(1, (dates.count + 9) / 10)
        let ticks = dates.enumerated().filter { $0.offset % stride == 0 || $0.offset == dates.count - 1 }.map(\.element)
        AxisMarks(values: ticks) { value in
          AxisValueLabel {
            if let date = value.as(Date.self) {
              Text(periods.labels[WorkbenchFormat.iso(date)] ?? (periods.monthly
                ? date.formatted(.dateTime.month(.abbreviated).locale(AppLanguage.current.locale))
                : date.formatted(.dateTime.year().locale(AppLanguage.current.locale))))
            }
          }
        }
      } else {
        AxisMarks(values: .automatic(desiredCount: 5)) { value in
          AxisValueLabel {
            if let date = value.as(Date.self) {
              if yearDates {
                Text(date.formatted(.dateTime.year().locale(AppLanguage.current.locale)))
              } else {
                Text(shortDates ? date.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))
                  : date.formatted(.dateTime.month(.abbreviated).year(.twoDigits).locale(AppLanguage.current.locale)))
              }
            }
          }
        }
      }
    }
    .chartBackground { proxy in
      if let periods, let origin = proxy.plotFrame {
        GeometryReader { geometry in
          let frame = geometry[origin]
          Canvas { context, _ in
            for date in periods.dates {
              guard let x = proxy.position(forX: date) else { continue }
              let width = min(66, frame.width / CGFloat(max(1, dates.count)) * 0.84)
              let rect = CGRect(x: frame.minX + x - width / 2, y: frame.minY,
                width: width, height: frame.height).intersection(frame)
              if periods.unavailable.contains(WorkbenchFormat.iso(date)) {
                var hatch = context
                hatch.clip(to: Path(rect))
                let strokes = Path { path in
                  for offset in stride(from: -rect.height, through: rect.width, by: 7) {
                    path.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
                    path.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
                  }
                }
                hatch.stroke(strokes, with: .color(WorkbenchStyle.gold.opacity(0.24)), lineWidth: 1)
              }
              if selectedDate == date {
                context.fill(Path(rect), with: .color(WorkbenchStyle.teal.opacity(0.10)))
              }
            }
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
      }
    }
    .chartPointerSelection($selection) { proxy, point, _ in
      nearestChartValue(to: proxy.value(atX: point.x, as: Date.self), in: dates)
    }
    .frame(height: plotHeight)
    .focusable(periods != nil)
    .onMoveCommand { direction in
      guard let periods, let index = periods.dates.firstIndex(where: { $0 == (selection.value ?? selectedDate) }) else { return }
      let offset = direction == .left ? -1 : direction == .right ? 1 : 0
      if offset != 0, periods.dates.indices.contains(index + offset) {
        selection.reset()
        periods.select(WorkbenchFormat.iso(periods.dates[index + offset]))
      }
    }
    .accessibilityLabel(title)
  }

  @ChartContentBuilder private func marks(for point: EstatePoint, selectedDate: Date?,
    names: [String], colors: [Color], spacing: TimeInterval
  ) -> some ChartContent {
    let index = names.firstIndex(of: point.series) ?? 0
    let amount = NSDecimalNumber(decimal: point.value).doubleValue
    if point.series == periods?.pointSeries {
      PointMark(x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Amount"), amount))
        .symbol(.diamond).symbolSize(point.date == selectedDate ? 44 : 30).foregroundStyle(colors[index])
    } else if style == .bars {
      let stacked = periods?.stackedBars == true
      let range = estateBarInterval(at: point.date, interval: spacing, index: stacked ? 0 : index,
        count: stacked ? 1 : names.count)
      let base = NSDecimalNumber(decimal: point.barBase).doubleValue
      RectangleMark(xStart: .value(L10n.text("Date"), range.lowerBound),
        xEnd: .value(L10n.text("Date"), range.upperBound),
        yStart: .value(L10n.text("Amount"), min(base, base + amount)),
        yEnd: .value(L10n.text("Amount"), max(base, base + amount)))
        .foregroundStyle(!stacked && amount < 0 && usesSignedColor(point.series) ? WorkbenchStyle.negative : colors[index])
    } else {
      let isTotal = overlaysHistoryInspection && seriesOrder.count > 1 && point.series == seriesOrder.last
      let dashed: [CGFloat] = index == 1 ? [5, 4] : []
      let dash = isTotal ? [2, 3] : dashed
      LineMark(x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Amount"), amount),
        series: .value(L10n.text("Type"), point.series + String(point.segment)))
        .interpolationMethod(style == .step ? .stepEnd : .linear)
        .lineStyle(StrokeStyle(lineWidth: 2, dash: dash))
        .foregroundStyle(by: .value(L10n.text("Type"), point.series))
      if point.showsMarker {
        PointMark(x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Amount"), amount))
          .foregroundStyle(by: .value(L10n.text("Type"), point.series))
          .symbol(index == 1 ? .square :
            index == 2 ? .diamond : .circle)
          .symbolSize(point.date == selectedDate ? 44 : 15)
      }
    }
  }

  @ViewBuilder private var inspectionTooltip: some View {
    if usesReportAxes, let date = selection.value {
      let day = WorkbenchFormat.iso(date)
      let dateLabel = periods.map { periods in
        periods.labels[day] ?? (periods.monthly
          ? date.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale))
          : L10n.text("Year end %@", String(day.prefix(4))))
      } ?? WorkbenchFormat.dayLabel(day)
      let sourceLabel = periods == nil ? "Confirmed" : periods?.inspectionLabel ?? "Forecast"
      let visibleSeries = series.filter { !hiddenSeries.contains($0) }
      if !visibleSeries.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(dateLabel).fontWeight(.semibold)
            Spacer(minLength: 4)
            Text(L10n.text(selection.pinnedValue == nil ? sourceLabel : "Pinned")).foregroundStyle(.secondary)
          }
          ForEach(visibleSeries, id: \.self) { name in
            let value = visiblePoints.first { $0.date == date && $0.series == name }?.value
            HStack(spacing: 8) {
              Image(systemName: style == .bars ? "square.fill" : marker(for: name)).foregroundStyle(color(for: name))
              Text(name)
              Spacer(minLength: 0)
              FinancialValue(estateMoney(value, currency)).monospacedDigit()
            }
          }
          if let note = periods?.note {
            Divider()
            Text(note).foregroundStyle(.secondary)
          }
        }
        .font(.caption)
        .frame(width: 260)
        .padding(10)
        .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(WorkbenchStyle.panelBorder) }
        .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
        .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
  }

  @ViewBuilder private var detail: some View {
    if let date = selection.value {
      Text(WorkbenchFormat.dayLabel(WorkbenchFormat.iso(date))).font(.caption.weight(.medium))
      ForEach(visiblePoints.filter { $0.date == date }) { point in
        LabeledContent(point.series) {
          VStack(alignment: .trailing, spacing: 2) {
            FinancialValue(estateMoney(point.value, currency))
            if let source = point.source { Text(source).foregroundStyle(.secondary) }
          }
        }
          .font(.caption).monospacedDigit()
      }
    } else {
      Text(L10n.text("Move over the chart to inspect. Click to pin."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}

package func estateBarInterval(at date: Date, interval: TimeInterval, index: Int, count: Int) -> ClosedRange<Date> {
  let group = max(1, interval) * 0.60
  let width = group / Double(max(1, count))
  let start = -group / 2 + width * Double(index)
  return date.addingTimeInterval(start + width * 0.08)...date.addingTimeInterval(start + width * 0.92)
}

func estatePoints(day: String, values: [(String, Decimal?)], segment: Int = 0) -> [EstatePoint] {
  guard let date = WorkbenchFormat.day(day) else { return [] }
  return values.compactMap { title, amount in
    amount.map { EstatePoint(date: date, series: title, value: $0, segment: segment) }
  }
}

struct EstateBreakdownChart: View {
  struct Row: Identifiable {
    let id: String
    let name: String
    let first: Decimal
    let second: Decimal
  }
  let title: String
  let subtitle: String
  let firstLabel: String
  var secondLabel: String?
  var unit = ""
  let rows: [Row]
  var loading = false
  var failure: String?

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(title, subtitle)
        FinancialContent(minHeight: EstateBreakdownLoading.height) {
          if loading {
            EstateBreakdownLoading(legendItems: secondLabel == nil ? 1 : 2)
          } else if let failure {
            ContentUnavailableView(L10n.text("Could not calculate report"), systemImage: "exclamationmark.triangle",
              description: Text(failure)).frame(minHeight: EstateBreakdownLoading.height)
          } else if rows.isEmpty {
            Text(L10n.text("No data for this period")).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, minHeight: EstateBreakdownLoading.height)
          } else {
            breakdownRows.frame(minHeight: EstateBreakdownLoading.height, alignment: .topLeading)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
  }

  private var breakdownRows: some View {
    let full = rows.map { $0.first + $0.second }.max() ?? 0
    return VStack(alignment: .leading, spacing: 14) {
      ForEach(rows) { row in
        breakdownRow(row, full: full)
      }
      HStack {
        legend(firstLabel, WorkbenchStyle.teal)
        if let secondLabel { legend(secondLabel, WorkbenchStyle.blue) }
      }
    }
  }

  private func breakdownRow(_ row: Row, full: Decimal) -> some View {
    let total = row.first + row.second
    let amount = unit == "area"
      ? total.formatted(.number.locale(WorkbenchFormat.locale)) + " m²"
      : estateMoney(total, unit)
    let tooltip: String
    if let secondLabel {
      tooltip = "\(firstLabel) \(estateMoney(row.first, unit)) · \(secondLabel) \(estateMoney(row.second, unit))"
    } else {
      tooltip = row.name
    }
    return HStack {
      Text(row.name).lineLimit(1).help(row.name).frame(width: 125, alignment: .leading)
      GeometryReader { proxy in
        HStack(spacing: 0) {
          Rectangle().fill(WorkbenchStyle.teal).frame(width: width(row.first, full, proxy.size.width))
          Rectangle().fill(WorkbenchStyle.blue).frame(width: width(row.second, full, proxy.size.width))
        }
      }.frame(height: 8)
        .background(.quaternary).clipShape(Capsule()).accessibilityHidden(true)
      Text(amount).monospacedDigit()
    }
    .accessibilityElement(children: .combine)
    .help(tooltip)
  }

  private func legend(_ name: String, _ color: Color) -> some View {
    Label { Text(name) } icon: { Circle().fill(color).frame(width: 6, height: 6) }
      .font(.caption).foregroundStyle(.secondary)
  }

  private func width(_ amount: Decimal, _ total: Decimal, _ width: CGFloat) -> CGFloat {
    guard total > 0 else { return 0 }
    let ratio = NSDecimalNumber(decimal: max(0, amount) / total).doubleValue
    return ratio.isFinite ? width * min(1, CGFloat(ratio)) : 0
  }
}

struct EstateBreakdownLoading: View {
  static let height: CGFloat = 126
  var legendItems = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(spacing: 12) {
        ForEach(0..<3) { _ in
          HStack(spacing: 8) {
            LoadingBar(width: 76, height: 8)
            RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.19)).frame(height: 8)
            LoadingBar(width: 46, height: 8)
          }
        }
      }
      .frame(maxHeight: .infinity)
      .accessibilityHidden(true)
      .overlay { ChartLoadingCaption() }
      if legendItems > 0 {
        HStack(spacing: 14) { ForEach(0..<legendItems, id: \.self) { _ in LoadingBar(width: 78) } }
      }
    }
    .frame(height: Self.height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.text("Calculating Chart"))
  }
}
