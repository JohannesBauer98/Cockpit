import Foundation

@MainActor package protocol CurrencyWorkspace: DocumentEditing {
  var exchangeRatesUpdating: Bool { get }
  func updateExchangeRates()
}
