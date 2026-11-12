import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct EbaseFX {
  let base: String
  let term: String
  let quote: Decimal

  init(base: String, term: String, quote: String) throws {
    self.base = base
    self.term = term
    self.quote = try ebaseDecimal(quote, precision: 12)
    guard base != term, self.quote > 0 else { throw ebaseInvalid("Ungültiger Devisenkurs.") }
  }

  func convert(_ amount: Decimal, from: String) -> Decimal {
    rounded(from == base ? amount * quote : amount / quote)
  }

  func gross(_ amount: Decimal, foreign: Decimal, security: Security, account: String) throws -> TransactionUnit? {
    guard security.currency != account else { return nil }
    guard account == base, security.currency == term else {
      throw ebaseInvalid("Devisenkurs passt nicht zur Wertpapier- und Kontowährung.")
    }
    let reciprocal = 1 / quote
    let lower = rounded(reciprocal, scale: 10, mode: .down)
    let rate = reciprocal - lower == Decimal(string: "0.00000000005")!
      ? lower : rounded(reciprocal, scale: 10)
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: base,
      forexAmount: decimalString(foreign), forexCurrency: term, exchangeRate: decimalString(rate))
  }
}

func ebaseTaxTable(_ text: String) throws -> [String]? {
  let taxHeader = #"Kapitalertragsteuer Solidaritätszuschlag Kirchensteuer"#
  guard regexFirst(text, "^\(taxHeader)(?: |$)", options: .anchorsMatchLines) != nil else { return nil }
  return try ebaseMatch(text, "^\(taxHeader)(?: Devisenkurs)? abzgl\\. Steuern$\\n\(ebaseMoney) \(ebaseMoney) \(ebaseMoney)(?: (\(ebaseNumber)))? \(ebaseMoney)$",
                        "Steuertabelle")
}

func ebaseUnits(_ text: String, currency: String, fx: EbaseFX?) throws -> [TransactionUnit] {
  var units: [TransactionUnit] = []
  func append(_ type: String, _ value: String, _ code: String) throws {
    let amount = try ebaseDecimal(value)
    if code == currency {
      units.append(TransactionUnit(type: type, amount: decimalString(amount), currency: code))
    } else {
      guard let fx, Set([fx.base, fx.term]) == Set([code, currency]) else {
        throw ebaseInvalid("Kein passender Devisenkurs für Steuern oder Entgelte.")
      }
      // When the securities account and cash account share a currency, the PP unit for converted deductions contains only the cash account amount.
      units.append(TransactionUnit(type: type, amount: decimalString(fx.convert(amount, from: code)), currency: currency))
    }
  }
  if let taxes = try ebaseTaxTable(text) {
    for index in [1, 3, 5] { try append("TAX", taxes[index], taxes[index + 1]) }
  }
  if let withheld = regexFirst(text, "^Einbehaltene Quellensteuer [^\\n]+ \(ebaseNumber)\\- [A-Z]{3}$",
                               options: .anchorsMatchLines) {
    let amount = try ebaseMatch(withheld[0], "^.* (\(ebaseNumber))\\- ([A-Z]{3})$", "Quellensteuer")
    try append("TAX", amount[1], amount[2])
  }
  for pattern in [
    "^ETF-Transaktionsentgelt \(ebaseMoney)$",
    "^ETF-Transaktionsentgelt \(ebaseMoney) \(ebaseNumber) [A-Z]{3} \(ebaseNumber) [A-Z]{3}$",
    "^gezahlte Vertriebsprovision \(ebaseMoney) .+$",
    "^Additional Trading Costs \\(ATC\\) \(ebaseMoney)$",
    "^Fremde Spesen (\(ebaseNumber))\\- ([A-Z]{3})$",
  ] {
    let fees = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard fees.count <= 1 else { throw ebaseInvalid("Mehrdeutige Entgelte in einer Buchung.") }
    if let fee = fees.first { try append("FEE", fee[1], fee[2]) }
  }
  return units
}

func ebaseCosts(_ units: [TransactionUnit]) -> Decimal {
  units.reduce(.zero) { $0 + ($1.type == "GROSS_VALUE" ? .zero : decimalValue($1.amount)) }
}
