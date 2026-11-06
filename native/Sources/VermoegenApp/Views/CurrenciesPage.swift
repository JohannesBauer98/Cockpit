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
      title: "Währungen", subtitle: "Gespeicherte Referenzkurse und ihre historische Entwicklung."
    ) {
      if model.exchangeRatesUpdating {
        ProgressView().controlSize(.small).accessibilityLabel("EZB-Kurse werden geladen")
      }
      Button(action: model.updateExchangeRates) {
        Label("EZB-Kurse aktualisieren", systemImage: "arrow.clockwise")
      }.disabled(model.exchangeRatesUpdating)
    }
    Picker("Währungsansicht", selection: $tab) {
      ForEach(CurrencyTab.allCases) { item in Text(item.rawValue).tag(item) }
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
              title: "Keine gespeicherten Wechselkurse",
              message: "Lade historische Referenzkurse der Europäischen Zentralbank.",
              symbol: "dollarsign.arrow.circlepath"
            ) {
              Button("EZB-Kurse laden", action: model.updateExchangeRates)
                .buttonStyle(.borderedProminent).disabled(model.exchangeRatesUpdating)
            }
          }
        }
      } else {
        Panel {
          ProgressView("Währungspaare werden geladen")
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
            "Währungspaar",
            selection: Binding(get: { selected.id }, set: { pair = $0 })
          ) {
            ForEach(series) { item in Text(item.id.label).tag(item.id) }
          }.frame(maxWidth: 215)
          Spacer()
          Picker("Kurszeitraum", selection: $window) {
            ForEach(CurrencyHistoryWindow.allCases) { option in
              Text(option.title).tag(option)
            }
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
        }
        Divider()
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          FinancialValue(
            "1 \(selected.id.base) = \(formattedReferenceRate(rows.last?.rate)) \(selected.id.quote)"
          )
          .font(.title2.weight(.semibold)).monospacedDigit()
          if let latest = rows.last {
            Text(WorkbenchFormat.dayLabel(latest.id)).font(.caption).foregroundStyle(.secondary)
          }
        }.accessibilityElement(children: .combine)
        FinancialContent(minHeight: 244) {
          CurrencyHistoryChart(rows: rows, pair: selected.id)
        }
      }.padding(14)
    }
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: "Historische Kurse",
          subtitle: "\(rows.count) gespeicherte Kurse im gewählten Zeitraum"
        ) {
          Button {
            export(selected, rows: rows)
          } label: {
            Label("Zeitraum als CSV …", systemImage: "square.and.arrow.up")
          }.disabled(rows.isEmpty)
        }.padding([.horizontal, .top], 14)
        Table(Array(rows.reversed())) {
          TableColumn("Datum") { row in
            Text(WorkbenchFormat.dayLabel(row.id)).monospacedDigit()
          }.width(min: 88, ideal: 124)
          TableColumn("Basiswährung") { _ in Text(selected.id.base) }.width(min: 74, ideal: 99)
          TableColumn("Kurswährung") { _ in Text(selected.id.quote) }.width(min: 74, ideal: 99)
          TableColumn("Wechselkurs") { row in
            FinancialValue(formattedReferenceRate(row.rate)).monospacedDigit()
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
      model.status = "Wechselkurse exportiert"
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
    Chart(CurrencyRateSeries.chartSamples(rows)) { row in
      if let day = WorkbenchFormat.day(row.id) {
        if rows.count == 1 {
          PointMark(x: .value("Datum", day), y: .value("Wechselkurs", row.value))
            .foregroundStyle(WorkbenchStyle.teal)
        } else {
          LineMark(x: .value("Datum", day), y: .value("Wechselkurs", row.value))
            .foregroundStyle(WorkbenchStyle.teal)
        }
      }
    }
    .chartYScale(domain: .automatic(includesZero: false))
    .chartYAxis {
      AxisMarks(position: .leading) { tick in
        AxisGridLine()
        if let rate = tick.as(Double.self) {
          AxisValueLabel {
            Text(
              rate.formatted(
                .number.precision(.fractionLength(0...6)).locale(WorkbenchFormat.locale)))
          }
        }
      }
    }
    .frame(height: 244)
    .accessibilityLabel("Verlauf des Wechselkurses \(pair.label)")
  }
}
