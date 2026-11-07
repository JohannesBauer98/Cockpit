import AppKit
import Charts
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

struct CurrenciesPage: View {
  @ObservedObject var model: AppModel
  @State private var series: [CurrencyRateSeries]?
  @State private var pair: CurrencyPair?
  @State private var window: CurrencyHistoryWindow = .year
  @State private var tab: CurrencyTab = .history

  var body: some View {
    let rates = model.document.exchangeRates ?? []
    PageTitle(
      title: L10n.text("Currencies"),
      subtitle: L10n.text("Saved reference rates and their history.")
    ) {
      if model.exchangeRatesUpdating {
        ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Loading ECB rates"))
      }
      Button(action: model.updateExchangeRates) {
        Label(L10n.text("Update ECB rates"), systemImage: "arrow.clockwise")
      }.disabled(model.exchangeRatesUpdating)
    }
    Picker(L10n.text("Currency view"), selection: $tab) {
      ForEach(CurrencyTab.allCases) { item in Text(L10n.legacyText(item.rawValue)).tag(item) }
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
    Group {
      if let series {
        let base = model.document.baseCurrency
        let preferred = CurrencyRateSeries.preferred(in: series, base: base)
        let selected = series.first { $0.id == pair } ?? series.first { $0.id == preferred }
        if tab == .converter {
          CurrencyConverterPanel(
            initialPair: selected?.id ?? CurrencyPair(base: base, quote: base),
            currencies: Set(series.flatMap { [$0.id.base, $0.id.quote] } + [base]).sorted(),
            rates: rates)
        } else if let selected {
          history(selected, series: series)
        } else {
          Panel {
            EmptyPanel(
              title: L10n.text("No saved exchange rates"),
              message: L10n.text("Load historical reference rates from the European Central Bank."),
              symbol: "dollarsign.arrow.circlepath"
            ) {
              Button(L10n.text("Load ECB rates"), action: model.updateExchangeRates)
                .buttonStyle(.borderedProminent).disabled(model.exchangeRatesUpdating)
            }
          }
        }
      } else {
        Panel {
          ProgressView(L10n.text("Loading currency pairs"))
            .frame(maxWidth: .infinity, minHeight: 145)
        }
      }
    }
    .task(id: rates) {
      let indexed = await Task.detached(priority: .userInitiated) {
        CurrencyRateSeries.index(rates)
      }.value
      guard !Task.isCancelled else { return }
      series = indexed
    }
  }

  @ViewBuilder private func history(
    _ selected: CurrencyRateSeries, series: [CurrencyRateSeries]
  ) -> some View {
    let rows = selected.rows(in: window)
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 14) {
          Picker(
            L10n.text("Currency pair"),
            selection: Binding(get: { selected.id }, set: { pair = $0 })
          ) {
            ForEach(series) { item in Text(item.id.label).tag(item.id) }
          }.frame(maxWidth: 215)
          Spacer()
          Picker(L10n.text("Quote period"), selection: $window) {
            ForEach(CurrencyHistoryWindow.allCases) { option in
              Text(option.title).tag(option)
            }
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
        }
        Divider()
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text("1 \(selected.id.base) = \(formattedReferenceRate(rows.last?.rate)) \(selected.id.quote)")
          .font(.title2.weight(.semibold)).monospacedDigit()
          if let latest = rows.last {
            Text(WorkbenchFormat.dayLabel(latest.id)).font(.caption).foregroundStyle(.secondary)
          }
        }.accessibilityElement(children: .combine)
        CurrencyHistoryChart(rows: rows, pair: selected.id)
          .id(selected.id)
          .id(window)
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Historical Quotes"),
          subtitle: L10n.text("Saved rates in the selected period: %@", String(rows.count))
        ) {
          Button {
            export(selected, rows: rows)
          } label: {
            Label(L10n.text("Period as CSV …"), systemImage: "square.and.arrow.up")
          }.disabled(rows.isEmpty)
        }.padding([.horizontal, .top], 14)
        SortableTable(Array(rows.reversed())) { sort in
          TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.id })) { row in
            Text(WorkbenchFormat.dayLabel(row.id)).monospacedDigit()
          }.width(min: 88, ideal: 124)
          TableColumn(L10n.text("Base Currency"), sortUsing: sort.text("base", { _ in selected.id.base })) { _ in Text(selected.id.base) }.width(
            min: 74, ideal: 99)
          TableColumn(L10n.text("Quote currency"), sortUsing: sort.text("quote", { _ in selected.id.quote })) { _ in Text(selected.id.quote) }.width(
            min: 74, ideal: 99)
          TableColumn(L10n.text("Exchange rate"), sortUsing: sort.decimal("rate", financial: false, { $0.rate })) { row in
            Text(formattedReferenceRate(row.rate)).monospacedDigit()
              .textSelection(.enabled)
          }.width(min: 100, ideal: 180)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .frame(height: tableHeight(rows.count, rowHeight: 25, maxHeight: 360))
      }
    }
  }

  private func export(_ selected: CurrencyRateSeries, rows: [CurrencyRateObservation]) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Wechselkurse-\(selected.id.base)-\(selected.id.quote).csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try selected.csv(rows).write(to: url, atomically: true, encoding: .utf8)
      model.status = L10n.text("Exchange rates exported")
    } catch { model.error = error.localizedDescription }
  }
}

private enum CurrencyTab: String, CaseIterable, Identifiable {
  case history = "Wechselkurse"
  case converter = "Umrechner"

  var id: Self { self }
}

private struct CurrencyHistoryChart: View {
  let rows: [CurrencyRateObservation]
  let pair: CurrencyPair

  var body: some View {
    let points = CurrencyRateSeries.chartSamples(rows).compactMap { row in
      WorkbenchFormat.day(row.id).map { day in
        PriceHistoryChart.Point(date: day, value: row.value, detail: formattedReferenceRate(row.rate))
      }
    }
    PriceHistoryChart(
      points: points,
      valueLabel: L10n.text("%@ per %@", pair.quote, pair.base),
      chartLabel: L10n.text("Exchange rate history for %@", pair.label),
      height: 244)
  }
}

struct PriceHistoryChart: View {
  struct Point: Identifiable {
    let date: Date
    let value: Double
    let detail: String
    var id: Date { date }
  }

  let points: [Point]
  let valueLabel: String
  let chartLabel: String
  let height: CGFloat
  @State private var selection = ChartSelection<Date>()

  var body: some View {
    if let first = points.first, let last = points.last {
      let dates = points.map(\.date)
      let selected = selection.value.flatMap { date in points.first { $0.date == date } }
      let baseline = points.map(\.value).min() ?? first.value
      let calendar = WorkbenchFormat.calendar
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(points) { point in
            if points.count > 1 {
              AreaMark(
                x: .value(L10n.text("Date"), point.date),
                yStart: .value(L10n.text("Lower bound"), baseline),
                yEnd: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.areaGradient())
              .accessibilityHidden(true)
              LineMark(
                x: .value(L10n.text("Date"), point.date), y: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.primary)
              .lineStyle(WorkbenchChartStyle.lineStroke)
              .accessibilityValue(point.detail)
            } else {
              PointMark(
                x: .value(L10n.text("Date"), point.date), y: .value(valueLabel, point.value)
              )
              .foregroundStyle(WorkbenchChartStyle.primary)
              .accessibilityValue(point.detail)
            }
          }
          if let selected {
            ChartSelectionRule(date: selected.date)
            PointMark(
              x: .value(L10n.text("Date"), selected.date), y: .value(valueLabel, selected.value)
            )
            .foregroundStyle(WorkbenchChartStyle.primary)
            .symbolSize(48)
            .accessibilityHidden(true)
          }
        }
        .chartPointerSelection($selection) { proxy, point, _ in
          nearestChartValue(to: proxy.value(atX: point.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(
          spansYears: !calendar.isDate(first.date, equalTo: last.date, toGranularity: .year))
        .workbenchValueAxis {
          $0.formatted(.number.precision(.fractionLength(0...6)).locale(WorkbenchFormat.locale))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: height)
        .accessibilityLabel(chartLabel)

        ChartDetailStrip(
          title: selected.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.date)) },
          values: selected.map {
            [.init(label: valueLabel, value: $0.detail, color: WorkbenchChartStyle.primary)]
          } ?? [])
      }
      .onChange(of: first.date) { _, _ in selection.reset() }
      .onChange(of: last.date) { _, _ in selection.reset() }
    } else {
      EmptyPanel(
        L10n.text("No quote history"), L10n.text("Quotes available for valuation appear here."),
        symbol: "chart.xyaxis.line")
    }
  }
}
