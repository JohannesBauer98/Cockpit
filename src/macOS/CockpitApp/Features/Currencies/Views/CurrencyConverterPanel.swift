import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct CurrencyConverterPanel: View {
  package let currencies: [String]
  package let rates: [ExchangeRate]
  @State private var source: String
  @State private var target: String
  @State private var amount = "100,00"
  @State private var date: Date
  @State private var fx: PortfolioFX?
  @State private var loadError: String?

  package init(
    initialPair: CurrencyPair, currencies: [String], rates: [ExchangeRate],
    initialDate: Date = .now
  ) {
    self.currencies = currencies
    self.rates = rates
    _source = State(initialValue: initialPair.base)
    _target = State(initialValue: initialPair.quote)
    _date = State(initialValue: initialDate)
  }

  package var body: some View {
    let base = available(source)
    let quote = available(target)
    let outcome = conversion(from: base, to: quote)
    Panel {
      VStack(alignment: .leading, spacing: 16) {
        PanelTitle(
          title: L10n.text("Currency Converter"),
          subtitle: L10n.text("Convert using saved reference rates.")
        ) {
          DatePicker(
            L10n.text("Exchange Rate Date", key: "exchangeRate.date"), selection: $date,
            displayedComponents: .date
          ).fixedSize()
        }
        CurrencyConversionFields(
          amount: $amount, source: Binding(get: { available(source) }, set: { source = $0 }),
          target: Binding(get: { available(target) }, set: { target = $0 }),
          currencies: currencies, result: outcome.amount)
        Divider()
        CurrencyReferenceFooter(pair: CurrencyPair(base: base, quote: quote),
          rate: outcome.rate, message: outcome.message, loading: fx == nil && loadError == nil)
      }
      .padding(WorkbenchStyle.panelInset)
    }
    .task(id: rates) {
      fx = nil
      loadError = nil
      do {
        let index = try await Task.detached(priority: .userInitiated) {
          try PortfolioFX(PortfolioDocument(exchangeRates: rates))
        }.value
        if !Task.isCancelled { fx = index }
      } catch {
        if !Task.isCancelled { loadError = error.localizedDescription }
      }
    }
  }

  private func available(_ currency: String) -> String {
    currencies.contains(currency) ? currency : currencies.first ?? currency
  }

  private func conversion(from source: String, to target: String) -> (
    amount: Decimal?, rate: String?, message: String?
  ) {
    guard let fx else { return (nil, nil, loadError) }
    return evaluateCurrencyConversion(amount, from: source, to: target,
      on: WorkbenchFormat.iso(date), using: fx)
  }
}
