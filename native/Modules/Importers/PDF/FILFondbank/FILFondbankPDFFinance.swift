import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

let filDate = #"\d{2}\.\d{2}\.\d{4}"#
let filNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
let filMoney = "(\(filNumber)) ([A-Z]{3})"
let filWKN = #"([A-Z0-9]{6})"#
let filISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#

func filError(_ reason: String) -> PortfolioIOError { .invalid("FIL Fondsbank: \(reason)") }

func filMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try filOptional(text, pattern, label) else { throw filError("\(label) fehlt.") }
  return row
}

func filOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw filError("\(label) ist mehrdeutig.") }
  return rows.first
}

func filValue(_ value: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func filTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw filError("Zielkonto für \(currency) fehlt.")
  }
  var resolved = context
  resolved.accountId = account
  resolved.accountCurrency = currency
  return resolved
}

struct FILFX {
  let base: String
  let foreign: String
  let quote: Decimal
  private let inverse: Decimal

  init(base: String, foreign: String, raw: String) throws {
    self.base = base
    self.foreign = foreign
    quote = try filValue(raw, precision: 12)
    guard base != foreign, quote > 0 else { throw filError("Devisenkurs ist ungültig.") }
    let reciprocal = 1 / quote
    let lower = rounded(reciprocal, scale: 10, mode: .down)
    inverse = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
  }

  func gross(baseAmount: Decimal, foreignAmount: Decimal, security: Security,
             correctTradeGross: Bool = false) throws -> TransactionUnit? {
    guard security.currency != base else { return nil }
    guard security.currency == foreign, baseAmount > 0, foreignAmount > 0 else {
      throw filError("Devisenkurs oder Bruttobetrag passt nicht zur Wertpapierwährung.")
    }
    var verifiedForeign = foreignAmount
    if correctTradeGross {
      // PP retains the foreign currency amount within the rounding tolerance.
      let tolerance = Decimal(string: "0.003")!
      let lower = rounded((inverse - tolerance) * foreignAmount)
      let upper = rounded((inverse + tolerance) * foreignAmount)
      if baseAmount < lower || baseAmount > upper {
        let cent = Decimal(string: "0.01")!
        let reverseLow = rounded((baseAmount - cent) / inverse, mode: .bankers)
        let reverseHigh = rounded((baseAmount + cent) / inverse, mode: .bankers)
        if foreignAmount < reverseLow || foreignAmount > reverseHigh {
          verifiedForeign = rounded(baseAmount / inverse, mode: .bankers)
        }
      }
    }
    return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(baseAmount), currency: base,
      forexAmount: decimalString(verifiedForeign), forexCurrency: foreign, exchangeRate: decimalString(inverse))
  }
}

func filUnits(_ text: String, sale: Bool, currency: String, fx: FILFX?) throws -> [TransactionUnit] {
  let taxes = [
    "Kapitalertrags(?:s)?teuer",
    "Solidarit.tszuschlag", "Kirchensteuer",
  ]
  let paid = ["[Aa]bgef.hrte ", "[Aa]bgef.hrter ", "[Aa]bgef.hrte "]
  let labels = zip(taxes, paid).map { (sale ? $1 : "") + $0 }
  let fees = ["Ausgabeaufschlag / Provision .+", "Additional Trading Costs", "ETF Transaktionskosten FFB"]
  var units: [TransactionUnit] = []
  for (names, type) in [(labels, "TAX"), (fees, "FEE")] {
    for label in names {
      guard let row = try filOptional(text, "^\(label) \(filMoney)$", "Steuer oder Gebühr") else { continue }
      var amount = try filValue(row[1])
      if row[2] != currency {
        guard let fx, fx.base == currency, fx.foreign == row[2] else {
          if amount == 0 { continue }
          throw filError("Für den Fremdwährungsabzug fehlt ein Devisenkurs.")
        }
        amount = rounded(amount / fx.quote)
      }
      units.append(TransactionUnit(type: type, amount: decimalString(amount), currency: currency))
    }
  }
  return units
}

func filCharges(_ units: [TransactionUnit]) -> Decimal {
  units.reduce(Decimal.zero) { $0 + ($1.type == "GROSS_VALUE" ? .zero : decimalValue($1.amount)) }
}

func filFeeSale(_ text: String, position: FILPosition) throws -> [FILBooking] {
  let custody = try filOptional(text, "^(Verwahrentgelt Fonds) ohne Abschlussfolgeprovision (\\d{4}) \(filMoney)$",
                                "Verwahrentgelt")
  let account = try filOptional(text, "^(Depotf.hrungsentgelt(?: \\d{4})?) \(filMoney)$", "Depotführungsentgelt")
  let management = try filOptional(text, "^(lfd\\. Verm.gensverwaltungsentgelt) gem\\. separatem Auftrag \(filMoney)$",
                                    "Vermögensverwaltungsentgelt")
  let payout = try filOptional(text, "^Auszahlungsbetrag \(filMoney)$", "Auszahlungsbetrag")
  let amounts = [custody, account, management].compactMap { $0 }
  guard amounts.count == 1, (payout?.last ?? position.currency) == position.currency,
        amounts[0].last == position.currency else {
    throw filError("Entgelt oder Währung der Belastung ist nicht eindeutig.")
  }
  let type: String
  if let custody { type = custody[1] + " " + custody[2] }
  else if let account { type = account[1] }
  else if let management { type = management[1] }
  else { throw filError("Entgeltart fehlt.") }
  let units = try filUnits(text, sale: true, currency: position.currency, fx: position.fx)
  let sale = try custody.map { try filValue($0[3]) } ?? position.amount
  let fee = try management.map { try filValue($0[2]) } ?? position.amount
  let cashPayout = try payout.map { try filValue($0[1]) } ?? .zero
  let explicitFee = try filValue(amounts[0][amounts[0].count - 2])
  guard sale - fee == cashPayout, explicitFee == fee,
        sale + filCharges(units) == position.amount else {
    throw filError("Entgeltverkauf und separate Gebühr ergeben nicht den ausgewiesenen Auszahlungssaldo.")
  }
  let gross = try position.fx.flatMap { fx in
    try fx.gross(baseAmount: position.amount, foreignAmount: rounded(position.amount * fx.quote),
                 security: position.security)
  }
  let saleUnits = (gross.map { [$0] } ?? []) + units
  return [
    FILBooking(group: .feeSale, type: "SELL", date: position.date, amount: sale, currency: position.currency,
      shares: position.shares, security: position.security, units: saleUnits,
      note: position.order + " | Entgeltbelastung"),
    FILBooking(group: .fee, type: "FEES", date: position.date, amount: fee, currency: position.currency,
      shares: position.shares, security: position.security, units: gross.map { [$0] } ?? [],
      note: position.order + " | " + type),
  ]
}
