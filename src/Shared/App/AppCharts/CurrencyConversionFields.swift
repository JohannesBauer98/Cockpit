import AppContracts
import AppPresentation
import Foundation
import SwiftUI

/// The converter uses the same fields and privacy rules on both platforms.
/// The Mac can lay them out across the card; the iPhone stacks them.
package struct CurrencyConversionFields: View {
  @Environment(\.hidesFinancialValues) private var hidden
  @Binding private var amount: String
  @Binding private var source: String
  @Binding private var target: String
  private let currencies: [String]
  private let result: Decimal?
  private let resultID: String

  package init(
    amount: Binding<String>, source: Binding<String>, target: Binding<String>,
    currencies: [String], result: Decimal?, resultID: String = "currency.converter.result"
  ) {
    _amount = amount
    _source = source
    _target = target
    self.currencies = currencies
    self.result = result
    self.resultID = resultID
  }

  package var body: some View {
    #if os(macOS)
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        sourceField.frame(minWidth: 220, maxWidth: .infinity)
        swapButton
        resultField.frame(minWidth: 220, maxWidth: .infinity)
      }
      stacked
    }
    #else
    stacked
    #endif
  }

  private var stacked: some View {
    VStack(spacing: 8) {
      sourceField
      swapButton
      resultField
    }
  }

  private var sourceField: some View {
    let title = L10n.text("Source amount")
    return field(title: title, tint: Color.primary.opacity(0.05),
      currency: $source, currencyLabel: L10n.text("Source currency")) {
      if hidden {
        FinancialValue(amount)
      } else {
        TextField(title, text: $amount, prompt: Text("100,00"))
          .textFieldStyle(.plain)
          .accessibilityIdentifier("currency.converter.amount")
          #if os(iOS)
          .keyboardType(.decimalPad)
          #endif
      }
    }
  }

  private var resultField: some View {
    let title = L10n.text("Converted amount")
    let value = result?.formatted(
      .currency(code: target).precision(.fractionLength(2)).locale(WorkbenchFormat.locale)) ?? "—"
    return field(title: title, tint: WorkbenchStyle.teal.opacity(0.11),
      currency: $target, currencyLabel: L10n.text("Target currency")) {
      FinancialValue(value)
        .foregroundStyle(hidden ? Color.secondary : WorkbenchStyle.teal)
        .textSelection(.enabled)
        .accessibilityIdentifier(resultID)
    }
  }

  private func field<Value: View>(
    title: String, tint: Color, currency: Binding<String>, currencyLabel: String,
    @ViewBuilder value: () -> Value
  ) -> some View {
    let amount = value().font(.largeTitle.weight(.semibold)).monospacedDigit()
      .lineLimit(1).minimumScaleFactor(0.55)
    let menu = currencyMenu(currency, title: currencyLabel)
    return VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline).foregroundStyle(.secondary)
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center, spacing: 10) {
          amount.frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
          menu.frame(width: 168)
        }
        VStack(alignment: .leading, spacing: 8) {
          amount
          menu
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
    .background(tint, in: RoundedRectangle(cornerRadius: 9))
  }

  private func currencyMenu(_ currency: Binding<String>, title: String) -> some View {
    let current = currency.wrappedValue
    let selected = currencyName(current)
    return Menu {
      ForEach(currencies, id: \.self) { code in
        Button { currency.wrappedValue = code } label: {
          if code == current { Label(currencyName(code), systemImage: "checkmark") }
          else { Text(currencyName(code)) }
        }
      }
    } label: {
      SelectionFieldLabel(title: selected)
    }
    #if os(macOS)
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    #endif
    .accessibilityLabel(title)
    .accessibilityValue(selected)
    .help(selected)
  }

  private func currencyName(_ code: String) -> String {
    guard let name = AppLanguage.current.locale.localizedString(forCurrencyCode: code),
      name.caseInsensitiveCompare(code) != .orderedSame else { return code }
    return "\(code) · \(name)"
  }

  private var swapButton: some View {
    let title = L10n.text("Swap currencies")
    return Button {
      let previousSource = source
      source = target
      target = previousSource
    } label: {
      #if os(macOS)
      Label(title, systemImage: "arrow.left.arrow.right").labelStyle(.iconOnly)
      #else
      Label(title, systemImage: "arrow.up.arrow.down").frame(minHeight: 32)
      #endif
    }
    .buttonStyle(.bordered)
    #if os(macOS)
    .controlSize(.large)
    #endif
    .help(title).accessibilityLabel(title)
    .disabled(source == target)
  }
}

package struct CurrencyReferenceFooter: View {
  @Environment(\.hidesFinancialValues) private var hidden
  private let pair: CurrencyPair
  private let rate: String?
  private let message: String?
  private let loading: Bool

  package init(pair: CurrencyPair, rate: String?, message: String?, loading: Bool = false) {
    self.pair = pair
    self.rate = rate
    self.message = message
    self.loading = loading
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if loading {
        ProgressView(L10n.text("Preparing reference rates")).controlSize(.small)
      } else if let rate {
        let caption = Text(L10n.text("Latest available reference rate on or before the selected date."))
          .font(.caption).foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12) {
            rateValue(rate).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            caption.fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: 5) {
            rateValue(rate)
            caption
          }
        }
      }
      if !hidden, let message {
        Label(message, systemImage: "exclamationmark.circle")
          .font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func rateValue(_ rate: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text(L10n.text("Reference rate")).font(.subheadline).foregroundStyle(.secondary)
      FinancialValue("1 \(pair.base) = \(formattedReferenceRate(rate)) \(pair.quote)")
        .monospacedDigit().textSelection(.enabled)
    }
    .accessibilityElement(children: .combine)
  }
}
