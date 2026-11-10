import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneCurrencies: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var amount = "100"
  @State private var pair: CurrencyPair?
  @State private var window: CurrencyHistoryWindow = .year
  @State private var converter = false
  @State private var index: RatesIndex?

  private struct RatesIndex: Sendable {
    let series: [CurrencyRateSeries]
    let fx: PortfolioFX?
    let error: String?

    init(_ rates: [ExchangeRate]) {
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
  @State private var date = Date()

  var body: some View {
    let rates = model.document.exchangeRates ?? []
    let prepared = model.isPreview ? RatesIndex(rates) : index
    let base = model.document.baseCurrency
    PhoneAction(title: L10n.text("Update ECB rates"), symbol: "arrow.clockwise") {
      model.updateExchangeRates()
    }.disabled(model.updating).accessibilityIdentifier("phone.currency.update")
    if model.updating { ProgressView(L10n.text("Loading ECB rates")) }
    Picker(L10n.text("Currency view"), selection: $converter) {
      Text(L10n.text("Exchange Rates")).tag(false)
      Text(L10n.text("Converter")).tag(true)
    }.pickerStyle(.segmented).labelsHidden()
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
      } else {
        ProgressView(L10n.text("Loading currency pairs")).frame(maxWidth: .infinity)
      }
    }.task(id: rates) {
      guard !model.isPreview else { return }
      index = nil
      if let value = try? await calculateReport({ RatesIndex(rates) }) {
        index = value
      }
    }
  }

  private func history(_ selected: CurrencyRateSeries, series: [CurrencyRateSeries]) -> some View {
    let rows = selected.rows(in: window)
    return PhoneCard {
      Picker(L10n.text("Currency pair"), selection: Binding(get: { selected.id }, set: { pair = $0 })) {
        ForEach(series) { Text($0.id.label).tag($0.id) }
      }.pickerStyle(.menu).padding(13).accessibilityIdentifier("phone.currency.pair")
      Picker(L10n.text("Quote period"), selection: $window) {
        ForEach(CurrencyHistoryWindow.allCases) { Text($0.title).tag($0) }
      }.pickerStyle(.menu).padding(13).accessibilityIdentifier("phone.currency.window")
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

  private func conversion(base: String, quote: String, currencies: [String], rates: RatesIndex) -> some View {
    let source = currencies.contains(from) ? from : base
    let target = currencies.contains(to) ? to : quote
    let result = rates.fx.map { fx in
      evaluateCurrencyConversion(amount, from: source, to: target, on: WorkbenchFormat.iso(date), using: fx)
    }
    return PhoneCard {
      Text(L10n.text("Latest available reference rate on or before the selected date."))
        .font(.footnote).foregroundStyle(.secondary).padding(13)
      Picker(L10n.text("Source currency"), selection: Binding(get: { source }, set: { from = $0 })) {
        ForEach(currencies, id: \.self) { Text($0).tag($0) }
      }.padding(13)
      Picker(L10n.text("Target currency"), selection: Binding(get: { target }, set: { to = $0 })) {
        ForEach(currencies, id: \.self) { Text($0).tag($0) }
      }.padding(13)
      PhoneAction(title: L10n.text("Swap currencies"), symbol: "arrow.left.arrow.right", prominent: false) {
        from = target
        to = source
      }.disabled(source == target).padding(.horizontal, 13)
      DatePicker(L10n.text("Exchange Rate Date", key: "exchangeRate.date"), selection: $date,
        displayedComponents: .date).padding(13)
      FinancialContent(minHeight: 70) {
        PhoneField(label: L10n.text("Amount"), value: $amount, decimal: true).padding(13)
        PhoneRow(title: L10n.text("Converted amount"), detail: target,
          value: result?.amount.map {
            $0.formatted(.currency(code: target).precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
          } ?? "—").accessibilityIdentifier("phone.currency.result")
        if let rate = result?.rate {
          Text("1 \(source) = \(formattedReferenceRate(rate)) \(target)").font(.footnote).padding(13)
        }
        if let error = result?.message ?? rates.error {
          Label(L10n.legacyText(error), systemImage: "exclamationmark.circle").font(.footnote).padding(13)
        }
      }
    }
  }
}
