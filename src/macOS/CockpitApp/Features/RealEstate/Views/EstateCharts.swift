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
    let select: (String) -> Void

    var dates: [Date] { ends.compactMap { WorkbenchFormat.day($0) } }
    var selectedDate: Date? { WorkbenchFormat.day(selected) }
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
  @State private var hiddenSeries: Set<String> = []
  @State private var selection = ChartSelection<Date>()

  var body: some View {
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
        FinancialContent(minHeight: periods == nil ? 160 : 118) {
          if loading {
            ChartLoadingPlaceholder(height: periods == nil ? 165 : style == .bars ? 152 : 185)
          } else if let failure {
            ContentUnavailableView(L10n.text("Could not calculate report"), systemImage: "exclamationmark.triangle",
              description: Text(failure)).frame(minHeight: 160)
          } else if points.isEmpty && periods?.dates.isEmpty != false {
            ContentUnavailableView(incomplete ? L10n.text("Some values are unavailable") :
              L10n.text("No data for this period"), systemImage: "chart.xyaxis.line")
              .frame(minHeight: 160)
          } else {
            plot
            if periods != nil || style == .bars { forecastLegend }
            if periods == nil { detail }
          }
          if !loading && incomplete && periods == nil && !points.isEmpty {
            Label(L10n.text("Some values are unavailable"), systemImage: "exclamationmark.triangle")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
    .onChange(of: points) { _, _ in selection.reset() }
    .onChange(of: selection.pinnedValue) { _, date in
      if let date { periods?.select(WorkbenchFormat.iso(date)) }
    }
    .onChange(of: periods?.selected) { _, day in
      if let pinned = selection.pinnedValue, WorkbenchFormat.iso(pinned) != day { selection.reset() }
    }
  }

  @ViewBuilder private var plot: some View {
    let automaticDomain = dates.first.flatMap { first in
      dates.last.map { last in
        first.addingTimeInterval(-interval / 2)...last.addingTimeInterval(interval / 2)
      }
    }
    if let domain = dateDomain ?? ((style == .bars || periods != nil) ? automaticDomain : nil) {
      chart.chartXScale(domain: domain).overlay(alignment: .topTrailing) { forecastTooltip }
    } else { chart.overlay(alignment: .topTrailing) { forecastTooltip } }
  }

  private var series: [String] {
    if let periods, !periods.series.isEmpty { return periods.series }
    return points.map(\.series).reduce(into: []) {
      if !$0.contains($1) { $0.append($1) }
    }
  }

  private func color(for name: String) -> Color {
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
      let active = !hiddenSeries.contains(name)
      Button {
        if active { hiddenSeries.insert(name) } else { hiddenSeries.remove(name) }
      } label: {
        Label {
          Text(name).font(.caption)
        } icon: {
          Image(systemName: style == .bars ? "square.fill" : marker(for: name))
            .foregroundStyle(color(for: name))
        }
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(active ? WorkbenchStyle.teal.opacity(0.08) : .clear, in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityValue(L10n.text(active ? "Series shown" : "Series hidden"))
      .accessibilityAddTraits(active ? .isSelected : [])
      .fixedSize()
    }
    if style == .bars, points.contains(where: { $0.value < 0 && usesSignedColor($0.series) }) {
      Label(L10n.text("Negative cash flow"), systemImage: "square.fill")
        .font(.caption).foregroundStyle(WorkbenchStyle.negative).fixedSize()
    }
  }

  private var forecastLegend: some View {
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
    name == L10n.text("Cash flow before tax") ||
      (series.count == 1 && name == L10n.text("After estimated taxes"))
  }

  private var visiblePoints: [EstatePoint] { points.filter { !hiddenSeries.contains($0.series) } }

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
      ForEach(visiblePoints) { point in
        marks(for: point, selectedDate: selectedDate, names: names, colors: colors, spacing: spacing)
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
    .chartLegend(periods == nil && style != .bars ? .automatic : .hidden)
    .chartYAxis {
      AxisMarks(position: periods == nil ? .automatic : .leading) { value in
        AxisGridLine(stroke: StrokeStyle(dash: periods != nil && value.as(Double.self) == 0 ? [] : [3, 3]))
        AxisValueLabel {
          if let amount = value.as(Double.self) {
            if periods != nil {
              Text(L10n.text("%@k", (amount / 1000).formatted(
                .number.precision(.fractionLength(0...1)).locale(WorkbenchFormat.locale))))
            } else {
              Text(amount.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale)))
            }
          }
        }
      }
    }
    .chartYAxisLabel(periods == nil ? currency : "")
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
    .frame(height: periods == nil ? 165 : style == .bars ? 152 : 185)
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
    if style == .bars {
      let range = estateBarInterval(at: point.date, interval: spacing, index: index, count: names.count)
      RectangleMark(xStart: .value(L10n.text("Date"), range.lowerBound),
        xEnd: .value(L10n.text("Date"), range.upperBound),
        yStart: .value(L10n.text("Amount"), min(0, amount)),
        yEnd: .value(L10n.text("Amount"), max(0, amount)))
        .foregroundStyle(amount < 0 && usesSignedColor(point.series) ? WorkbenchStyle.negative : colors[index])
    } else {
      LineMark(x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Amount"), amount),
        series: .value(L10n.text("Type"), point.series + String(point.segment)))
        .interpolationMethod(style == .step ? .stepEnd : .linear)
        .lineStyle(StrokeStyle(lineWidth: 2, dash: index == 1 ? [5, 4] : []))
        .foregroundStyle(by: .value(L10n.text("Type"), point.series))
      PointMark(x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Amount"), amount))
        .foregroundStyle(by: .value(L10n.text("Type"), point.series))
        .symbol(index == 1 ? .square :
          index == 2 ? .diamond : .circle)
        .symbolSize(point.date == selectedDate ? 44 : 15)
    }
  }

  @ViewBuilder private var forecastTooltip: some View {
    if let periods, let date = selection.value {
      let dateLabel = periods.labels[WorkbenchFormat.iso(date)] ?? (periods.monthly
        ? date.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale))
        : L10n.text("Year end %@", WorkbenchFormat.iso(date).prefix(4).description))
      let visibleSeries = series.filter { !hiddenSeries.contains($0) }
      if !visibleSeries.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(dateLabel).fontWeight(.semibold)
            Spacer(minLength: 4)
            Text(L10n.text(selection.pinnedValue == nil ? "Forecast" : "Pinned")).foregroundStyle(.secondary)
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
          if let note = periods.note {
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

func estateForecast(_ entries: [RealEstateEntry], property: RealEstateProperty)
  -> (points: [EstatePoint], incomplete: Bool)
{
  let forecast = entries.filter { $0.kind == .annualPlan && $0.planned }.sorted { $0.day < $1.day }
  var incomplete = false
  var points: [EstatePoint] = []
  for (key, title) in [("value", L10n.text("Expected market value")),
    ("balance", L10n.text("Expected loan balance"))] {
    var segment = 0
    var previousYear: Int?
    for row in forecast {
      let year = Int(row.day.prefix(4))
      if let year, let previousYear, year - previousYear > 1 {
        segment += 1
        incomplete = true
      }
      previousYear = year
      let choice = key == "balance" ? EstateWorkbookDebtChoice.archived(for: row, in: property) : nil
      guard let value = row.number(key), choice?.source(for: row) != .unresolved else {
        segment += 1
        incomplete = true
        continue
      }
      guard let date = WorkbenchFormat.day(row.day) else { continue }
      points.append(EstatePoint(date: date, series: title, value: value, segment: segment, source: choice?.label(for: row)))
    }
  }
  return (points, incomplete)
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

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(title, subtitle)
        FinancialContent(minHeight: 126) {
          if loading {
            ChartLoadingPlaceholder(height: 126, showsDetails: false)
          } else if rows.isEmpty {
            Text(L10n.text("No data for this period")).foregroundStyle(.secondary)
          } else {
            let full = rows.map { $0.first + $0.second }.max() ?? 0
            ForEach(rows) { row in
              HStack {
                Text(row.name).lineLimit(1).help(row.name).frame(width: 125, alignment: .leading)
                GeometryReader { proxy in
                  HStack(spacing: 0) {
                    Rectangle().fill(WorkbenchStyle.teal).frame(width: width(row.first, full, proxy.size.width))
                    Rectangle().fill(WorkbenchStyle.blue).frame(width: width(row.second, full, proxy.size.width))
                  }
                }.frame(height: 8)
                  .background(.quaternary).clipShape(Capsule()).accessibilityHidden(true)
                Text(unit == "area"
                  ? (row.first + row.second).formatted(.number.locale(WorkbenchFormat.locale)) + " m²"
                  : estateMoney(row.first + row.second, unit))
                  .monospacedDigit()
              }
              .accessibilityElement(children: .combine)
              .help(secondLabel == nil ? row.name : firstLabel + " " + estateMoney(row.first, unit)
                + " · " + (secondLabel ?? "") + " " + estateMoney(row.second, unit))
            }
            HStack {
              legend(firstLabel, WorkbenchStyle.teal)
              if let secondLabel { legend(secondLabel, WorkbenchStyle.blue) }
            }
          }
        }
      }.padding(WorkbenchStyle.panelInset)
    }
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
