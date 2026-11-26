import AppContracts
import AppPresentation
import Charts
import Foundation
import PortfolioCore
import SwiftUI

package struct DashboardSeriesChart: View {
  package let output: DashboardChartOutput
  package let isReturn: Bool
  package let currency: String
  package let showYAxis: Bool
  package let height: CGFloat
  package let showsMonetaryTrend: Bool
  private let isPreview: Bool
  private let compactLegend: Bool
  private let showsInspectionHint: Bool
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<Date>()

  private let dates: [Date]
  private let layers: [DashboardChartOutput.PlotLayer]
  private let pointsByDate: [Date: [SelectedValue]]

  private struct SelectedValue {
    let point: DashboardChartOutput.Point
    let layer: DashboardChartOutput.PlotLayer
  }

  package init(
    output: DashboardChartOutput, isReturn: Bool, currency: String, showYAxis: Bool = true,
    height: CGFloat = 190, showsMonetaryTrend: Bool = false, isPreview: Bool = false,
    compactLegend: Bool = false, showsInspectionHint: Bool = true
  ) {
    self.output = output
    self.isReturn = isReturn
    self.currency = currency
    self.showsMonetaryTrend = showsMonetaryTrend
    self.showYAxis = showYAxis
    self.height = height
    self.isPreview = isPreview
    self.compactLegend = compactLegend
    self.showsInspectionHint = showsInspectionHint
    let layers = output.plotLayers
    self.layers = layers
    if isPreview {
      pointsByDate = [:]
      dates = Set(output.series.filter(\.drawsMarks).flatMap { $0.points.map(\.date) }).sorted()
    } else {
      let values = layers.sorted { $0.paletteIndex < $1.paletteIndex }.flatMap { layer in
        layer.series.drawsMarks
          ? layer.series.points.map { SelectedValue(point: $0, layer: layer) }
          : []
      }
      let grouped = Dictionary(grouping: values, by: { $0.point.date })
      pointsByDate = grouped
      dates = grouped.keys.sorted()
    }
  }

  private var masksAmounts: Bool { hidesFinancialValues && !isReturn }

  package var body: some View {
    Group {
      if masksAmounts && !showsMonetaryTrend {
        FinancialPrivacyNotice(minHeight: height)
      } else {
        chartContent
      }
    }
    .onChange(of: dates.first) { _, _ in selection.reset() }
    .onChange(of: dates.last) { _, _ in selection.reset() }
    .onChange(of: masksAmounts) { _, _ in selection.reset() }
    .onChange(of: layers.map(\.id)) { _, _ in selection.reset() }
    .onChange(of: currency) { _, _ in selection.reset() }
  }

  @ViewBuilder private var chartContent: some View {
    let date = selection.value
    let selected = date.flatMap { pointsByDate[$0] } ?? []
    if dates.isEmpty {
      if output.series.contains(where: { !$0.points.isEmpty }) {
        EmptyPanel(
          L10n.text("No Visible Lines"),
          L10n.text("The profile hides the lines and fills of the data series."),
          symbol: "eye.slash")
      } else {
        EmptyPanel(
          L10n.text("No Valuation Series Available"),
          L10n.text("There is no complete valuation data for this chart."),
          symbol: "chart.xyaxis.line")
      }
    } else {
      let scale =
        masksAmounts
        ? chartTrendScale(layers.lazy.flatMap { $0.series.points.lazy.map(\.value) })
        : 1
      let marks = Chart {
        ForEach(layers) { layer in
          let series = layer.series
          let stroke =
            output.usesProfileStyles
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
                x: .value(L10n.text("Date"), point.date),
                y: .value(L10n.text("Value"), point.value / scale),
                series: .value(L10n.text("Data Series"), series.id)
              )
              .opacity(0).accessibilityHidden(true)
            } else {
              if series.area || (!output.usesProfileStyles && layers.count == 1) {
                let area = AreaMark(
                  x: .value(L10n.text("Date"), point.date),
                  y: .value(L10n.text("Value"), point.value / scale),
                  series: .value(L10n.text("Data Series"), series.id), stacking: .unstacked
                ).zIndex(layer.areaZ)
                area.foregroundStyle(
                  WorkbenchChartStyle.areaGradient(color(series, index: layer.paletteIndex)))
              }
              LineMark(
                x: .value(L10n.text("Date"), point.date),
                y: .value(L10n.text("Value"), point.value / scale),
                series: .value(L10n.text("Data Series"), series.id)
              )
              .foregroundStyle(color(series, index: layer.paletteIndex))
              .lineStyle(stroke)
              .zIndex(layer.markZ)
              if series.points.count == 1 || point.date == date {
                PointMark(
                  x: .value(L10n.text("Date"), point.date),
                  y: .value(L10n.text("Value"), point.value / scale)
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
      if isPreview {
        plot(marks)
      } else {
        plot(marks.chartPointerSelection($selection) { proxy, location, _ in
          nearestChartValue(to: proxy.value(atX: location.x, as: Date.self), in: dates)
        })
        if !compactLegend && (showsInspectionHint || !selected.isEmpty) {
          detailStrip(date: date, selected: selected)
        }
      }
    }
    if !isPreview && output.series.contains(where: { !$0.points.isEmpty }) {
      LazyVGrid(
        columns: legendColumns, alignment: .leading, spacing: compactLegend ? 6 : 3
      ) {
        ForEach(Array(output.series.enumerated()), id: \.element.id) { index, series in
          legend(series, index: index)
        }
      }.font(.caption2)
    }
    if compactLegend && !isPreview && !dates.isEmpty && (showsInspectionHint || !selected.isEmpty) {
      detailStrip(date: date, selected: selected)
    }
    DataWarnings(title: L10n.text("Chart Notes"), messages: output.warnings)
  }

  @ViewBuilder private func plot(_ marks: some View) -> some View {
    let chart = marks
      .workbenchDateAxis(spansYears: dates.first.map(year) != dates.last.map(year))
      .workbenchValueAxis(showLabels: showYAxis && !masksAmounts, format: axisLabel)
      .frame(height: height)
      .accessibilityLabel(
        isReturn ? L10n.text("Return over Time") : L10n.text("Portfolio Value Over Time"))
    if output.usesProfileStyles && output.series.contains(where: { $0.bar && $0.drawsMarks }) {
      chart.chartXScale(range: .plotDimension(padding: 8))
    } else {
      chart
    }
  }

  private func detailStrip(date: Date?, selected: [SelectedValue]) -> some View {
    ChartDetailStrip(
      title: selected.isEmpty
        ? nil : date.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0)) },
      values: masksAmounts
        ? []
        : selected.map { entry in
          let value = entry.point.value
          return ChartDetailValue(
            label: entry.layer.series.label,
            value: detailValue(value),
            color: color(entry.layer.series, index: entry.layer.paletteIndex, value: value))
        }
    )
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
      x: .value(L10n.text("Date"), point.date), y: .value(L10n.text("Value"), point.value / scale),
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
      mark.position(by: .value(L10n.text("Payment Series"), layer.id))
    } else {
      mark
    }
  }

  private var legendColumns: [GridItem] {
    if compactLegend {
      return Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading),
        count: typeSize.isAccessibilitySize ? 1 : 2)
    }
    return [GridItem(.adaptive(minimum: 112), spacing: 6)]
  }

  private func legendTitle(_ series: DashboardChartOutput.Series) -> String {
    let suffix = " · Benchmark"
    guard compactLegend, series.label.hasSuffix(suffix) else { return series.label }
    return String(series.label.dropLast(suffix.count))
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
        L10n.text("%@ with separate colours for non-negative and negative values", series.label)
      )
      .accessibilityHint(L10n.text("Two colours for non-negative and negative values"))
    } else if !series.bar && series.stroke == .none {
      Label(series.label, systemImage: "eye.slash")
        .foregroundStyle(.secondary).lineLimit(1)
        .help(L10n.text("Line hidden")).accessibilityHint(L10n.text("Line hidden"))
    } else {
      Label(legendTitle(series), systemImage: series.bar ? "chart.bar" : "minus")
        .foregroundStyle(primary).lineLimit(compactLegend ? 2 : 1)
        .help(series.label).accessibilityLabel(series.label)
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
