// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

let fdbNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
let fdbMoney = "(\(fdbNumber)) ([A-Z]{3})"
let fdbDay = #"\d{2}\.\d{2}\.\d{4}"#
let fdbCent = Decimal(string: "0.01")!

func fdbError(_ reason: String) -> PortfolioIOError { .invalid("Fondsdepot Bank: \(reason)") }

func fdbMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try fdbOptional(text, pattern, label) else { throw fdbError("\(label) fehlt.") }
  return row
}

func fdbOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw fdbError("\(label) ist mehrdeutig.") }
  return rows.first
}

func fdbValue(_ value: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func fdbTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw fdbError("Zielkonto für \(currency) fehlt.")
  }
  var result = context
  result.accountId = account
  result.accountCurrency = currency
  return result
}

func fdbGermanDate(_ day: String, _ month: String, _ year: String) throws -> String {
  var calendar = Calendar(identifier: .gregorian)
  calendar.locale = Locale(identifier: "de_DE")
  let months = calendar.monthSymbols
  guard let index = months.firstIndex(of: month), let dayNumber = Int(day.dropLast()), let yearNumber = Int(year) else {
    throw fdbError("Abrechnungsdatum ist ungültig.")
  }
  return try importDate(String(format: "%04d-%02d-%02d", yearNumber, index + 1, dayNumber))
}

func fdbUnit(_ type: String, _ amount: Decimal, _ currency: String) -> TransactionUnit {
  TransactionUnit(type: type, amount: decimalString(amount), currency: currency)
}

func fdbTaxes(_ text: String, currency: String, implicitCurrency: Bool = false) throws
  -> (units: [TransactionUnit], refund: Decimal) {
  let labels = ["Kapitalertrags(?:s)?teuer", "Solidarit.tszuschlag", "Kirchensteuer \(fdbNumber)%"]
  let details = "(-?)(\(fdbNumber))"
  let tail = implicitCurrency ? details : "(?:-?\(fdbNumber) [A-Z]{3} )?" + details + " ([A-Z]{3})"
  var units: [TransactionUnit] = []
  var refund = Decimal.zero
  for label in labels {
    guard let row = try fdbOptional(text, "^\(label) \(tail)$", "Steuerzeile") else { continue }
    guard implicitCurrency || row[3] == currency else {
      throw fdbError("Währung einer Steuerzeile stimmt nicht mit dem Verrechnungskonto überein.")
    }
    let amount = try fdbValue(row[2])
    if row[1] == "-" {
      units.append(fdbUnit("TAX", amount, currency))
    } else {
      refund += amount
    }
  }
  return (units, refund)
}

func fdbCharges(_ units: [TransactionUnit]) -> Decimal {
  units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
}

struct FDBFX {
  let base: String
  let foreign: String
  let quote: Decimal

  init(base: String, foreign: String, quote: String) throws {
    self.base = base
    self.foreign = foreign
    self.quote = try fdbValue(quote, precision: 12)
    guard base != foreign, self.quote > 0 else { throw fdbError("Devisenkurs ist ungültig.") }
  }

  func unit(gross: Decimal, originalForeign: Decimal, security: Security) throws -> TransactionUnit? {
    guard security.currency != base else { return nil }
    guard security.currency == foreign, gross > 0, originalForeign > 0 else {
      throw fdbError("Devisenkurs passt nicht zur Wertpapierwährung.")
    }
    let reciprocal = 1 / quote
    let lower = rounded(reciprocal, scale: 10, mode: .down)
    let rate = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
    // Portfolio Performance korrigiert das Brutto anhand von Buchungsbetrag, Gebühren und Steuern.
    // Den ursprünglich ausgewiesenen Währungsbetrag erhält es innerhalb seiner Rundungstoleranz.
    let tolerance = Decimal(string: "0.003")!
    var foreignAmount = originalForeign
    if gross < rounded((rate - tolerance) * originalForeign) || gross > rounded((rate + tolerance) * originalForeign) {
      let low = rounded((gross - fdbCent) / rate, mode: .bankers)
      let high = rounded((gross + fdbCent) / rate, mode: .bankers)
      if originalForeign < low || originalForeign > high {
        foreignAmount = rounded(gross / rate, mode: .bankers)
      }
    }
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: base,
      forexAmount: decimalString(foreignAmount), forexCurrency: foreign, exchangeRate: decimalString(rate))
  }
}
