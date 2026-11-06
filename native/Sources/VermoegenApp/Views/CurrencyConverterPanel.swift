import Foundation
import PortfolioCore
import SwiftUI

struct CurrencyConverterPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let currencies: [String]
  let rates: [ExchangeRate]
  @State private var source: String
  @State private var target: String
  @State private var amount = "100"
  @State private var date = Date()
  @State private var fx: PortfolioFX?
  @State private var loadError: String?

  init(initialPair: CurrencyPair, currencies: [String], rates: [ExchangeRate]) {
    self.currencies = currencies
    self.rates = rates
    _source = State(initialValue: initialPair.base)
    _target = State(initialValue: initialPair.quote)
  }

  var body: some View {
    let base = available(source)
    let quote = available(target)
    let outcome = conversion(from: base, to: quote)
    Panel {
      VStack(alignment: .leading, spacing: 14) {
        PanelTitle(
          L10n.text("Währungsumrechner"),
          L10n.text("Letzter verfügbarer Referenzkurs am oder vor dem gewählten Datum."))
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 9) {
            if hidesFinancialValues {
              LabeledContent(L10n.text("Betrag")) { FinancialValue(amount) }
            } else {
              TextField(L10n.text("Betrag"), text: $amount, prompt: Text("100,00"))
            }
            Picker(
              L10n.text("Ausgangswährung"), selection: Binding(get: { base }, set: { source = $0 })
            ) {
              currencyOptions
            }
            DatePicker(L10n.text("Kursdatum", key: "exchangeRate.date"), selection: $date, displayedComponents: .date)
          }.frame(maxWidth: 310)
          Button {
            source = quote
            target = base
          } label: {
            Image(systemName: "arrow.left.arrow.right")
          }
          .help(L10n.text("Währungen tauschen")).accessibilityLabel(L10n.text("Währungen tauschen"))
          .disabled(base == quote)
          VStack(alignment: .leading, spacing: 9) {
            Picker(
              L10n.text("Zielwährung"), selection: Binding(get: { quote }, set: { target = $0 })
            ) {
              currencyOptions
            }
            Text(L10n.text("Umgerechneter Betrag")).font(.caption).foregroundStyle(.secondary)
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
          ProgressView(L10n.text("Referenzkurse werden vorbereitet"))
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
          ? L10n.text("Für dieses Währungspaar ist bis zum gewählten Datum kein Kurs gespeichert.")
          : nil
      )
    } catch {
      return (nil, nil, error.localizedDescription)
    }
  }
}
