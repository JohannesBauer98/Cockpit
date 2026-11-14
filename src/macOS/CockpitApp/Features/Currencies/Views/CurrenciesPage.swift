import AppContracts
import AppInterface
import AppKit
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI
import UniformTypeIdentifiers

package struct CurrenciesPage: View {
  @ObservedObject package var model: FeatureModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @State private var index: RatesIndex?
  @State private var pair: CurrencyPair?
  @State private var window: CurrencyHistoryWindow = .year
  @State private var tab: CurrencyTab
  private let initialConversionDate: Date?

  private struct RatesIndex {
    let input: [ExchangeRate]
    let series: [CurrencyRateSeries]
  }

  package var body: some View {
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
      ForEach(CurrencyTab.allCases) { item in
        Text(L10n.legacyText(item.rawValue)).tag(item)
      }
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
    Group {
      if !previewsReportLoading, let index, index.input == rates {
        let series = index.series
        let base = model.document.baseCurrency
        let preferred = CurrencyRateSeries.preferred(in: series, base: base)
        let selected = series.first { $0.id == pair } ?? series.first { $0.id == preferred }
        if tab == .converter {
          CurrencyConverterPanel(
            initialPair: selected?.id ?? CurrencyPair(base: base, quote: base),
            currencies: Set(series.flatMap { [$0.id.base, $0.id.quote] } + [base]).sorted(),
            rates: rates, initialDate: initialConversionDate ?? .now)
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
      } else if tab == .history {
        Panel {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text(L10n.text("Currency pair"))
              LoadingBar(width: 80)
              Spacer()
              quotePeriod
            }
            Divider()
            LoadingBar(width: 140, height: 14)
            ChartLoadingPlaceholder(height: CurrencyHistoryChart.plotHeight)
          }.padding(14)
        }
        Panel {
          VStack(alignment: .leading, spacing: 9) {
            PanelTitle(L10n.text("Historical Quotes")).padding([.horizontal, .top], 14)
            ReportTableLoading(titles: [L10n.text("Date"), L10n.text("Base Currency"),
              L10n.text("Quote currency"), L10n.text("Exchange rate")], rowCount: 6, rowHeight: 25)
          }
        }
      } else {
        Panel {
          VStack(alignment: .leading, spacing: 12) {
            PanelTitle(L10n.text("Currency Converter"))
            HStack {
              LoadingBar(width: 130)
              Spacer()
              LoadingBar(width: 130)
            }.frame(height: 44)
              .accessibilityRepresentation { Text(L10n.text("Loading currency pairs")) }
          }.padding(14)
        }
      }
    }
    .task(id: rates) {
      let indexed = await Task.detached(priority: .userInitiated) {
        CurrencyRateSeries.index(rates)
      }.value
      guard !Task.isCancelled else { return }
      index = RatesIndex(input: rates, series: indexed)
    }
  }

  private var quotePeriod: some View {
    Picker(L10n.text("Quote period"), selection: $window) {
      ForEach(CurrencyHistoryWindow.allCases) { option in
        Text(option.title).tag(option)
      }
    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300)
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
          quotePeriod
        }
        Divider()
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(
            "1 \(selected.id.base) = \(formattedReferenceRate(rows.last?.rate)) \(selected.id.quote)"
          )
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
          MoreActionsMenu(L10n.text("More actions for %@", L10n.text("Historical Quotes"))) {
            Button {
              export(selected, rows: rows)
            } label: {
              Label(L10n.text("Period as CSV …"), systemImage: "square.and.arrow.up")
            }.disabled(rows.isEmpty)
          }
        }.padding([.horizontal, .top], 14)
        SortableTable(Array(rows.reversed())) { sort in
          TableColumn(L10n.text("Date"), sortUsing: sort.text("date", { $0.id })) { row in
            Text(WorkbenchFormat.dayLabel(row.id)).monospacedDigit()
          }.width(min: 88, ideal: 124)
          TableColumn(
            L10n.text("Base Currency"), sortUsing: sort.text("base", { _ in selected.id.base })
          ) { _ in Text(selected.id.base) }.width(
            min: 74, ideal: 99)
          TableColumn(
            L10n.text("Quote currency"), sortUsing: sort.text("quote", { _ in selected.id.quote })
          ) { _ in Text(selected.id.quote) }.width(
            min: 74, ideal: 99)
          TableColumn(
            L10n.text("Exchange rate"),
            sortUsing: sort.decimal("rate", financial: false, { $0.rate })
          ) { row in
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

  package init(
    model: FeatureModel, initialTab: CurrencyTab = .history, initialConversionDate: Date? = nil
  ) {
    self.model = model
    _tab = State(initialValue: initialTab)
    self.initialConversionDate = initialConversionDate
  }
}
