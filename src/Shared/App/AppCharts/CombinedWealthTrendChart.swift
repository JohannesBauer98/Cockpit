import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct CombinedWealthTrendChart: View {
  package static let netHeight: CGFloat = 178
  package static let componentHeight: CGFloat = 112

  private let history: [CombinedWealth.Point]
  private let showsComponents: Bool
  private let currency: String
  private let from: String?
  private let through: String
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<Date>()

  private enum Measure {
    case net, securities, property

    var title: String {
      switch self {
      case .net: L10n.text("Net worth")
      case .securities: L10n.text("Securities and accounts")
      case .property: L10n.text("Property contribution including construction debt")
      }
    }

    var color: Color { self == .property ? WorkbenchStyle.gold : WorkbenchStyle.teal }

    func amount(_ point: CombinedWealth.Point) -> Decimal? {
      switch self {
      case .net: point.netWorth
      case .securities: point.financialAssets
      case .property: point.propertyEquity
      }
    }
  }

  private struct Sample {
    let date: Date
    let point: CombinedWealth.Point
    var recordedDebt: Decimal? { point.constructionDebtOnRecordedDate }
  }

  private struct Mark: Identifiable {
    let date: Date
    let amount: Decimal
    let segment: Int
    let isolated: Bool

    var id: Date { date }
    var value: Double { NSDecimalNumber(decimal: amount).doubleValue }
  }

  package init(history: [CombinedWealth.Point], showsComponents: Bool, currency: String, from: String?, through: String) {
    self.history = history
    self.showsComponents = showsComponents
    self.currency = currency
    self.from = from
    self.through = through
  }

  package var body: some View {
    FinancialContent(minHeight: showsComponents ? Self.componentHeight * 2 : Self.netHeight) {
      let samples = history.compactMap { point in
        WorkbenchFormat.day(point.day).map { Sample(date: $0, point: point) }
      }
      let measures: [Measure] = showsComponents ? [.securities, .property] : [.net]
      let incomplete = measures.contains { measure in samples.contains { measure.amount($0.point) == nil } }
      if let domain = domain(for: samples),
        measures.contains(where: { measure in samples.contains { measure.amount($0.point) != nil } })
      {
        VStack(alignment: .leading, spacing: 9) {
          ForEach(measures, id: \.self) { measure in
            if showsComponents {
              Text(measure.title).font(.caption.weight(.semibold))
            }
            plot(measure, samples: samples, domain: domain, showsDates: measure == measures.last)
          }
          details(samples, measures: measures)
          if incomplete {
            Label(L10n.text("Some values are unavailable"), systemImage: "exclamationmark.triangle")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      } else {
        ContentUnavailableView(incomplete ? L10n.text("Some values are unavailable") : L10n.text("No data for this period"),
          systemImage: "chart.xyaxis.line")
          .frame(minHeight: Self.netHeight)
      }
    }
    .onChange(of: history) { _, _ in selection.reset() }
    .onChange(of: currency) { _, _ in selection.reset() }
    .onChange(of: hidesFinancialValues) { _, _ in selection.reset() }
  }

  private func domain(for samples: [Sample]) -> ClosedRange<Date>? {
    guard let first = samples.first?.date, let last = samples.last?.date else { return nil }
    let start = min(first, WorkbenchFormat.day(from) ?? first)
    let end = max(last, WorkbenchFormat.day(through) ?? last)
    if start == end { return start.addingTimeInterval(-43_200)...end.addingTimeInterval(43_200) }
    return start...end
  }

  private func marks(for measure: Measure, samples: [Sample]) -> [Mark] {
    let values = samples.map { measure.amount($0.point) }
    var segment = 0
    return samples.indices.compactMap { index in
      guard let value = values[index] else {
        segment += 1
        return nil
      }
      let starts = index == 0 || values[index - 1] == nil
      let ends = index == samples.count - 1 || values[index + 1] == nil
      return Mark(date: samples[index].date, amount: value, segment: segment, isolated: starts && ends)
    }
  }

  private func plot(_ measure: Measure, samples: [Sample], domain: ClosedRange<Date>, showsDates: Bool) -> some View {
    let chart = chart(measure, samples: samples, domain: domain)
    return Group {
      if showsDates {
        chart.workbenchDateAxis(spansYears: domain.upperBound.timeIntervalSince(domain.lowerBound) > 93 * 86_400)
      } else {
        chart.chartXAxis(.hidden)
      }
    }
  }

  private func chart(_ measure: Measure, samples: [Sample], domain: ClosedRange<Date>) -> some View {
    let dates = samples.map(\.date)
    let points = marks(for: measure, samples: samples)
    let events = samples.filter { $0.recordedDebt != nil }
    let eventDates = Set(events.map(\.date))
    let color = measure.color
    let chart = Chart {
      if measure != .securities {
        RuleMark(y: .value(measure.title, 0.0))
          .foregroundStyle(WorkbenchStyle.panelBorder).accessibilityHidden(true)
      }
      ForEach(events, id: \.date) { event in
        RuleMark(x: .value(L10n.text("Date"), event.date))
          .foregroundStyle(WorkbenchStyle.gold.opacity(0.7))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
          .accessibilityHidden(true)
      }
      ForEach(points) { point in
        let value = point.value
        if measure == .net {
          AreaMark(x: .value(L10n.text("Date"), point.date),
            yStart: .value(measure.title, min(0, value)),
            yEnd: .value(measure.title, max(0, value)),
            series: .value("Segment", point.segment))
            .foregroundStyle(WorkbenchChartStyle.areaGradient(color))
            .accessibilityHidden(true)
        }
        LineMark(x: .value(L10n.text("Date"), point.date), y: .value(measure.title, value),
          series: .value("Segment", point.segment))
          .foregroundStyle(color)
          .interpolationMethod(measure == .property ? .stepEnd : .linear)
          .lineStyle(WorkbenchChartStyle.lineStroke)
          .accessibilityLabel(WorkbenchFormat.dayLabel(WorkbenchFormat.iso(point.date)))
          .accessibilityValue(money(point.amount))
        let event = measure != .securities && eventDates.contains(point.date)
        if point.isolated || selection.value == point.date || event {
          PointMark(x: .value(L10n.text("Date"), point.date), y: .value(measure.title, value))
            .foregroundStyle(event ? WorkbenchStyle.gold : color)
            .accessibilityHidden(true)
        }
      }
      if let date = selection.value { ChartSelectionRule(date: date) }
    }
    .chartXScale(domain: domain)
    .chartYAxis {
      AxisMarks(position: .trailing, values: .automatic(desiredCount: showsComponents ? 3 : 5)) { value in
        AxisGridLine()
        AxisValueLabel {
          if let number = value.as(Double.self) {
            let compact = number.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale))
            Text(compact + " " + currency)
              .font(.caption).frame(width: 88, alignment: .leading)
          }
        }
      }
    }
    .chartPointerSelection($selection, allowsTouchScrubbing: true) { proxy, pointer, _ in
      nearestChartValue(to: proxy.value(atX: pointer.x, as: Date.self), in: dates)
    }
    .overlay {
      if points.isEmpty {
        Text(L10n.text("Some values are unavailable"))
          .font(.caption).foregroundStyle(.secondary).allowsHitTesting(false)
      }
    }
    .frame(height: showsComponents ? Self.componentHeight : Self.netHeight)
    .accessibilityLabel(measure.title)
    .accessibilityIdentifier("estate.overview.trend." + String(describing: measure))
    #if os(macOS)
    return chart.focusable()
      .onMoveCommand { direction in
        switch direction {
        case .left: inspect(adjacentTo: selection.value, offset: -1, in: dates)
        case .right: inspect(adjacentTo: selection.value, offset: 1, in: dates)
        default: break
        }
      }
      .onExitCommand { selection.reset() }
    #else
    return chart
    #endif
  }

  private func inspect(adjacentTo date: Date?, offset: Int, in dates: [Date]) {
    guard !dates.isEmpty else { return }
    let index = date.flatMap { dates.firstIndex(of: $0) } ?? (offset < 0 ? dates.count : -1)
    selection = ChartSelection(pinned: dates[min(dates.count - 1, max(0, index + offset))])
  }

  private func details(_ samples: [Sample], measures: [Measure]) -> some View {
    let selected = samples.first { $0.date == selection.value }
    let visible = selected ?? samples.last { $0.recordedDebt != nil }
    var values = selected.map { sample in
      measures.map { measure in
        ChartDetailValue(label: measure.title, value: money(measure.amount(sample.point)), color: measure.color)
      }
    } ?? []
    if let amount = visible?.recordedDebt {
      values.append(ChartDetailValue(label: L10n.text("Confirmed construction debt"),
        value: money(amount), color: WorkbenchStyle.gold))
    }
    return ChartDetailStrip(title: visible.map { WorkbenchFormat.dayLabel($0.point.day) },
      values: values, allowsTouchScrubbing: true)
  }

  private func money(_ value: Decimal?) -> String {
    value?.formatted(.currency(code: currency).locale(WorkbenchFormat.locale)) ?? "—"
  }

}
