import AppContracts
import AppInterface
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

package struct CurrencyConverterPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let currencies: [String]
  package let rates: [ExchangeRate]
  @State private var source: String
  @State private var target: String
  @State private var amount = "100"
  @State private var date = Date()
  @State private var fx: PortfolioFX?
  @State private var loadError: String?

  package init(initialPair: CurrencyPair, currencies: [String], rates: [ExchangeRate]) {
    self.currencies = currencies
    self.rates = rates
    _source = State(initialValue: initialPair.base)
    _target = State(initialValue: initialPair.quote)
  }

  package var body: some View {
    let base = available(source)
    let quote = available(target)
    let outcome = conversion(from: base, to: quote)
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(
          L10n.text("Currency Converter"),
          L10n.text("Latest available reference rate on or before the selected date."))
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 9) {
            if hidesFinancialValues {
              LabeledContent(L10n.text("Amount")) { FinancialValue(amount) }
            } else {
              TextField(L10n.text("Amount"), text: $amount, prompt: Text("100,00"))
            }
            Picker(
              L10n.text("Source currency"), selection: Binding(get: { base }, set: { source = $0 })
            ) {
              currencyOptions
            }
            DatePicker(
              L10n.text("Exchange Rate Date", key: "exchangeRate.date"), selection: $date,
              displayedComponents: .date)
          }.frame(maxWidth: 310)
          Button {
            source = quote
            target = base
          } label: {
            Image(systemName: "arrow.left.arrow.right")
          }
          .help(L10n.text("Swap currencies")).accessibilityLabel(L10n.text("Swap currencies"))
          .disabled(base == quote)
          VStack(alignment: .leading, spacing: 9) {
            Picker(
              L10n.text("Target currency"), selection: Binding(get: { quote }, set: { target = $0 })
            ) {
              currencyOptions
            }
            Text(L10n.text("Converted amount")).font(.caption).foregroundStyle(.secondary)
            FinancialValue(
              outcome.amount?.formatted(
                .currency(code: quote).precision(.fractionLength(2)).locale(WorkbenchFormat.locale))
                ?? "—"
            )
            .font(.title2.weight(.semibold)).monospacedDigit().textSelection(.enabled)
          }.frame(maxWidth: 280, alignment: .leading)
          Spacer(minLength: 0)
        }
        Divider()
        if fx == nil && loadError == nil {
          ProgressView(L10n.text("Preparing reference rates"))
            .controlSize(.small)
        } else {
          if let rate = outcome.rate {
            FinancialValue("1 \(base) = \(formattedReferenceRate(rate)) \(quote)")
              .monospacedDigit().textSelection(.enabled)
          }
          if !hidesFinancialValues, let message = outcome.message {
            Label(message, systemImage: "exclamationmark.circle")
              .foregroundStyle(.secondary)
          }
        }
      }.padding(14)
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

  private var currencyOptions: some View {
    ForEach(currencies, id: \.self) { currency in
      Text(currency).tag(currency)
    }
  }

  private func available(_ currency: String) -> String {
    currencies.contains(currency) ? currency : currencies.first ?? currency
  }

  private func conversion(from source: String, to target: String) -> (
    amount: Decimal?, rate: String?, message: String?
  ) {
    guard let fx else { return (nil, nil, loadError) }
    do {
      let day = WorkbenchFormat.iso(date)
      let value = try CurrencyConversionInput.amount(amount)
      let rate = try fx.rate(from: source, to: target, date: day)
      let converted = try fx.convert(value, from: source, to: target, date: day)
      return (
        WorkbenchFormat.decimal(converted), rate,
        rate == nil
          ? L10n.text("No rate is saved for this currency pair on or before the selected date.")
          : nil
      )
    } catch {
      return (nil, nil, error.localizedDescription)
    }
  }
}
