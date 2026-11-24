import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneCurrencies: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @State private var amount = "100"
  @State private var pair: CurrencyPair?
  @State private var window: CurrencyHistoryWindow = .year
  @State private var converter: Bool
  @State private var index: RatesIndex?

  private struct RatesIndex: Sendable {
    let input: [ExchangeRate]
    let series: [CurrencyRateSeries]
    let fx: PortfolioFX?
    let error: String?

    init(_ rates: [ExchangeRate]) {
      input = rates
      series = CurrencyRateSeries.index(rates)
      do {
        fx = try PortfolioFX(PortfolioDocument(exchangeRates: rates))
        error = nil
      } catch {
        fx = nil
        self.error = error.localizedDescription
      }
    }
  }
  @State private var from = ""
  @State private var to = ""
  @State private var date: Date

  init(startsWithConverter: Bool = false, initialDate: Date = .now) {
    _converter = State(initialValue: startsWithConverter)
    _date = State(initialValue: initialDate)
  }

  var body: some View {
    let rates = model.document.exchangeRates ?? []
    let prepared = previewsReportLoading ? nil
      : model.isPreview ? RatesIndex(rates)
      : index?.input == rates ? index : nil
    let base = model.document.baseCurrency
    PhoneAction(title: L10n.text("Update ECB rates"), symbol: "arrow.clockwise") {
      model.updateExchangeRates()
    }.disabled(model.updating).accessibilityIdentifier("phone.currency.update")
    if model.updating { ProgressView(L10n.text("Loading ECB rates")) }
    Picker(L10n.text("Currency view"), selection: $converter) {
      Text(L10n.text("Exchange Rates")).tag(false)
      Text(L10n.text("Converter")).tag(true)
    }.pickerStyle(.segmented).controlSize(.small).labelsHidden()
    Group {
      if let prepared {
        let series = prepared.series
        let preferred = CurrencyRateSeries.preferred(in: series, base: base)
        let selected = series.first { $0.id == pair } ?? series.first { $0.id == preferred }
        if converter {
          conversion(base: base, quote: selected?.id.quote ?? base,
            currencies: Set(series.flatMap { [$0.id.base, $0.id.quote] } + [base]).sorted(),
            rates: prepared)
        } else if let selected {
          history(selected, series: series)
        } else {
          PhoneEmpty(title: L10n.text("No saved exchange rates"), symbol: "dollarsign.arrow.circlepath",
            detail: L10n.text("Load historical reference rates from the European Central Bank."))
        }
      } else if converter {
        PhoneSection(L10n.text("Currency Converter")) {
          PhoneCard { PhoneLoadingRows(count: 4) }
            .accessibilityRepresentation { Text(L10n.text("Loading currency pairs")) }
        }
      } else {
        PhoneCard {
          PhoneRow(title: L10n.text("Currency pair"))
          quotePeriod
          ChartLoadingPlaceholder(height: CurrencyHistoryChart.plotHeight).padding(14)
          PhoneLoadingRows(count: 2)
        }
      }
    }.task(id: rates) {
      guard !model.isPreview else { return }
      if let value = try? await calculateReport({ RatesIndex(rates) }), !Task.isCancelled {
        index = value
      }
    }
  }

  private func history(_ selected: CurrencyRateSeries, series: [CurrencyRateSeries]) -> some View {
    let rows = selected.rows(in: window)
    return PhoneCard {
      Picker(L10n.text("Currency pair"), selection: Binding(get: { selected.id }, set: { pair = $0 })) {
        ForEach(series) { Text($0.id.label).tag($0.id) }
      }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.currency.pair")
      quotePeriod
      CurrencyHistoryChart(rows: rows, pair: selected.id)
        .id(selected.id).id(window).padding(14)
      PhoneCSVExport(title: L10n.text("Period as CSV …"),
        filename: "Exchange-Rates-\(selected.id.base)-\(selected.id.quote).csv") {
        selected.csv(rows)
      }.disabled(rows.isEmpty).padding(13)
      DisclosureGroup(L10n.text("Exchange Rates")) {
        LazyVStack {
          ForEach(Array(rows.reversed())) { row in
            PhoneRow(title: WorkbenchFormat.dayLabel(row.id),
              value: formattedReferenceRate(row.rate), sensitive: false)
          }
        }
      }.padding(13)
    }
  }

  private var quotePeriod: some View {
    Picker(L10n.text("Quote period"), selection: $window) {
      ForEach(CurrencyHistoryWindow.allCases) { Text($0.title).tag($0) }
    }.pickerStyle(.menu).phoneControlRow().accessibilityIdentifier("phone.currency.window")
  }

  private func conversion(base: String, quote: String, currencies: [String], rates: RatesIndex) -> some View {
    let source = currencies.contains(from) ? from : base
    let target = currencies.contains(to) ? to : quote
    let result = rates.fx.map { fx in
      evaluateCurrencyConversion(amount, from: source, to: target, on: WorkbenchFormat.iso(date), using: fx)
    }
    return PhoneCard {
      PhoneSection(L10n.text("Currency Converter")) {
        Text(L10n.text("Convert using saved reference rates."))
          .font(.footnote).foregroundStyle(.secondary)
        DatePicker(L10n.text("Exchange Rate Date", key: "exchangeRate.date"), selection: $date,
          displayedComponents: .date)
        CurrencyConversionFields(
          amount: $amount,
          source: Binding(get: { currencies.contains(from) ? from : base }, set: { from = $0 }),
          target: Binding(get: { currencies.contains(to) ? to : quote }, set: { to = $0 }),
          currencies: currencies, result: result?.amount, resultID: "phone.currency.result")
        Divider()
        CurrencyReferenceFooter(pair: CurrencyPair(base: source, quote: target),
          rate: result?.rate, message: result?.message ?? rates.error)
      }
      .padding(13)
    }
  }
}
