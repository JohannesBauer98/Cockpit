import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private struct LLBCharge {
  let type: String
  let amount: Decimal
}

private struct LLBFx {
  let direct: Decimal
  let unitRate: Decimal

  init(_ fields: [String], foreign: String, cash: LLBCash, gross: Decimal) throws {
    guard
      (fields[1] == foreign && fields[2] == cash.currency)
        || (fields[2] == foreign && fields[1] == cash.currency)
    else { throw PortfolioIOError.invalid("LLB: Währungspaar passt nicht zur Abrechnung") }
    let rate = try llbValue(fields[3], precision: 12)
    guard rate > 0 else { throw PortfolioIOError.invalid("LLB: Wechselkurs muss positiv sein") }
    let foreignBase = fields[1] == foreign
    let direction = foreignBase ? rate : 1 / rate
    direct =
      direction * (rounded(gross * direction) > cash.amount * 10 ? Decimal(string: "0.01")! : 1)
    unitRate = foreignBase ? direct : rounded(direct, scale: 10)
  }
}

func llbUnits(
  _ rows: LLBRows, settlement: LLBCash, securityCurrency: String, accrued: Decimal = 0,
  quotedGross: Decimal? = nil, trade: Bool = false
) throws -> [TransactionUnit] {
  let grossRow = try rows.one(#"^Bruttobetrag ([A-Z]{3}) (\#(llbNumber))$"#, "Bruttobetrag")
  let gross = try llbValue(grossRow[2])
  let tolerance = Decimal(string: "0.01")!
  guard grossRow[1] == securityCurrency, gross > 0,
    quotedGross.map({ abs($0 - gross) <= tolerance }) ?? true
  else { throw PortfolioIOError.invalid("LLB: Bruttobetrag widerspricht dem Kurswert") }

  let patterns = [
    ("TAX", "Eidgenössische Stempelsteuer"),
    ("TAX", "Finanztransaktionssteuer .+"),
    ("TAX", "[0-9]+ % Quellensteuer"),
    ("FEE", "Lieferspesen"),
    ("FEE", "(?:Fremde )?Brokergebühren"),
  ]
  let charges: [LLBCharge] = try patterns.compactMap { type, pattern in
    let row = try rows.optional("^" + pattern + #" ([A-Z]{3}) (\#(llbSigned))$"#, "Kostenposition")
    guard let row else { return nil }
    let signed = try llbValue(row[2])
    guard row[1] == securityCurrency, signed == 0 || (signed > 0) == settlement.debit,
      trade || type == "TAX"
    else {
      throw PortfolioIOError.invalid("LLB: Währung oder Vorzeichen einer Kostenposition ist unklar")
    }
    return LLBCharge(type: type, amount: abs(signed))
  }.filter { $0.amount > 0 }
  let amountInSecurity =
    gross + accrued
    + charges.reduce(Decimal.zero, { $0 + $1.amount }) * (settlement.debit ? 1 : -1)
  let printedNet = try rows.optional(
    #"^Nettobetrag ([A-Z]{3}) (\#(llbNumber))$"#, "Nettobetrag in Handelswährung")
  guard amountInSecurity > 0,
    try printedNet.map({ try $0[1] == securityCurrency && llbValue($0[2]) == amountInSecurity })
      ?? true
  else {
    throw PortfolioIOError.invalid("LLB: Bruttobetrag, Kosten und Nettobetrag widersprechen sich")
  }

  let rate = try rows.optional(
    #"^Umrechnungskurs ([A-Z]{3})/([A-Z]{3}) (\#(llbNumber))$"#, "Umrechnungskurs")
  if settlement.currency == securityCurrency {
    guard rate == nil, amountInSecurity == settlement.amount else {
      throw PortfolioIOError.invalid("LLB: Netto und Kontobuchung widersprechen sich")
    }
    return charges.map {
      TransactionUnit(
        type: $0.type, amount: decimalString($0.amount), currency: settlement.currency)
    }
  }

  guard let rate, printedNet != nil else {
    throw PortfolioIOError.invalid("LLB: Wechselkurs oder Nettobetrag in Fremdwährung fehlt")
  }
  let fx = try LLBFx(rate, foreign: securityCurrency, cash: settlement, gross: gross)
  guard fx.unitRate > 0, rounded(amountInSecurity * fx.direct) == settlement.amount else {
    throw PortfolioIOError.invalid(
      "LLB: Umgerechnetes Netto stimmt nicht mit der Kontobuchung überein")
  }
  let rateString = decimalString(fx.unitRate)
  let chargesInAccount = charges.map {
    TransactionUnit(
      type: $0.type, amount: decimalString(rounded($0.amount * fx.direct)),
      currency: settlement.currency, forexAmount: decimalString($0.amount),
      forexCurrency: securityCurrency, exchangeRate: rateString)
  }
  let converted = rounded(gross * fx.direct)
  let costs = chargesInAccount.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let recomputed = settlement.amount + (settlement.debit ? -costs : costs)
  let target = trade ? recomputed : converted
  guard target > 0, abs(recomputed - converted - rounded(accrued * fx.direct)) <= tolerance else {
    throw PortfolioIOError.invalid(
      "LLB: Bruttobetrag kann nicht mit der Kontobuchung abgestimmt werden")
  }
  let grossUnit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(target), currency: settlement.currency,
    forexAmount: decimalString(gross), forexCurrency: securityCurrency, exchangeRate: rateString)
  // When correcting the gross amount, PP moves the unit after fees and taxes.
  return trade && recomputed != converted
    ? chargesInAccount + [grossUnit] : [grossUnit] + chargesInAccount
}
