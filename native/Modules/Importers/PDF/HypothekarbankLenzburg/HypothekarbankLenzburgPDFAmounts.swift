import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private struct HBLCharge {
  let type: String
  let currency: String
  let amount: Decimal
  let treatment: Treatment

  enum Treatment {
    case ordinary
    case withholding
    case creditable
    case convertedSubtotal
  }
}

func hblUnits(
  _ rows: HBLRows, gross: Decimal, currency: String, cash: HBLCash, trade: Bool
) throws -> (units: [TransactionUnit], warnings: [String]) {
  let costs: [(String, String, HBLCharge.Treatment)] = [
    ("TAX", "Verrechnungssteuer .+", .ordinary),
    ("TAX", #"Eidg\. Umsatzabgabe"#, .ordinary),
    ("TAX", "Quellensteuer .+", .withholding),
    ("TAX", "Steuerrückbehalt .+", .creditable),
    ("FEE", "Eigene Kommission(?: .+)?", .ordinary),
    ("FEE", "Externe Ausführungsgebühr(?: .+)?", .ordinary),
    ("TAX", "Finanztransaktionssteuer", .convertedSubtotal),
  ]
  let charges: [HBLCharge] = try costs.compactMap { type, label, treatment in
    guard
      let row = try rows.optional("^" + label + #" ([A-Z]{3}) (\#(hblAmount))$"#, "Kostenposition")
    else { return nil }
    let signed = try hblValue(row[2])
    guard row[1] == currency || row[1] == cash.currency,
      signed == 0 || (signed > 0) == cash.debit,
      treatment != .convertedSubtotal || (trade && currency != cash.currency && row[1] == currency)
    else {
      throw PortfolioIOError.invalid("HBL: Vorzeichen oder Währung einer Kostenposition ist unklar")
    }
    return HBLCharge(type: type, currency: row[1], amount: abs(signed), treatment: treatment)
  }.filter { $0.amount > 0 }

  let sign = Decimal(cash.debit ? 1 : -1)
  let withheld = charges.contains { $0.treatment == .withholding }
  let suppressed = withheld && charges.contains { $0.treatment == .creditable }
  let rate = try rows.optional(
    #"^Devisenkurs (\#(hblNumber)) ([A-Z]{3}) (\#(hblNumber))$"#, "Devisenkurs")
  var warnings: [String] = []
  if suppressed {
    warnings.append(
      "Der zusätzliche anrechenbare Steuerrückbehalt ist im Nettobetrag berücksichtigt. Portfolio Performance führt ihn bei gleichzeitigem Quellensteuerabzug ohne eigene Steuereinheit."
    )
  }
  if charges.contains(where: { $0.treatment == .convertedSubtotal }) {
    warnings.append(
      "Die Finanztransaktionssteuer in Fremdwährung ist wie in Portfolio Performance im umgerechneten Bruttobetrag enthalten."
    )
  }

  let visible = charges.filter {
    $0.treatment != .convertedSubtotal && (!withheld || $0.treatment != .creditable)
  }
  if cash.currency == currency {
    guard rate == nil,
      gross + sign * charges.reduce(Decimal.zero, { $0 + $1.amount }) == cash.amount
    else {
      throw PortfolioIOError.invalid(
        "HBL: Bruttobetrag und Abzüge stimmen nicht mit der Buchung überein")
    }
    return (
      visible.map {
        TransactionUnit(type: $0.type, amount: decimalString($0.amount), currency: cash.currency)
      }, warnings
    )
  }

  guard let rate, rate[2] == cash.currency else {
    throw PortfolioIOError.invalid("HBL: Devisenkurs oder Kontowährung fehlt")
  }
  let direct = try hblValue(rate[1], precision: 12)
  let localSubtotal = try hblValue(rate[3])
  guard let position = rows.lines.firstIndex(of: rate[0]), position > 0,
    let foreign = regexFirst(rows.lines[position - 1], #"^\#(currency) (\#(hblNumber))$"#)
  else {
    throw PortfolioIOError.invalid("HBL: Zwischensaldo in Fremdwährung fehlt vor dem Devisenkurs")
  }
  let foreignSubtotal = try hblValue(foreign[1])
  let foreignCosts = charges.filter { $0.currency == currency }.reduce(Decimal.zero) {
    $0 + $1.amount
  }
  let localCosts = charges.filter { $0.currency == cash.currency }.reduce(Decimal.zero) {
    $0 + $1.amount
  }
  guard direct > 0, foreignSubtotal > 0, localSubtotal > 0,
    gross + sign * foreignCosts == foreignSubtotal,
    abs(foreignSubtotal * direct - localSubtotal) <= Decimal(string: "0.02")!,
    localSubtotal + sign * localCosts == cash.amount
  else {
    throw PortfolioIOError.invalid(
      "HBL: Fremdwährung, Zwischensaldo und Kontobuchung widersprechen sich")
  }

  // The original parser uses the printed subtotal for the trade.
  let multiplier: Decimal
  if trade {
    let reciprocal = 1 / direct
    let down = rounded(reciprocal, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    let inverse = reciprocal - down <= half ? down : down + half * 2
    guard inverse > 0 else {
      throw PortfolioIOError.invalid("HBL: Ungültiger Kehrwert des Devisenkurses")
    }
    multiplier = rounded(1 / inverse, scale: 10)
  } else {
    multiplier = direct
  }
  let rateString = decimalString(multiplier)
  let units = visible.map { charge -> TransactionUnit in
    if charge.currency == cash.currency {
      return TransactionUnit(
        type: charge.type, amount: decimalString(charge.amount), currency: cash.currency)
    }
    return TransactionUnit(
      type: charge.type, amount: decimalString(rounded(charge.amount * multiplier)),
      currency: cash.currency, forexAmount: decimalString(charge.amount), forexCurrency: currency,
      exchangeRate: rateString)
  }
  let converted = trade ? localSubtotal : rounded(gross * multiplier)
  let visibleCosts = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let corrected = cash.amount - sign * visibleCosts
  let adjusted = !trade && corrected != converted
  let accountGross = adjusted ? corrected : converted
  let foreignGross = trade ? foreignSubtotal : (adjusted ? rounded(corrected / multiplier) : gross)
  guard accountGross > 0, foreignGross > 0 else {
    throw PortfolioIOError.invalid("HBL: Bruttobetrag kann nicht abgestimmt werden")
  }
  let grossUnit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(accountGross), currency: cash.currency,
    forexAmount: decimalString(foreignGross), forexCurrency: currency, exchangeRate: rateString)
  return (adjusted ? units + [grossUnit] : [grossUnit] + units, warnings)
}

func hblSecurityUnits(_ units: [TransactionUnit], security: Security, cash: HBLCash)
  -> [TransactionUnit]
{
  guard security.currency == cash.currency else { return units }
  // If a security already uses the account currency, record only local deductions, as PP does.
  return units.compactMap { unit in
    guard unit.type != "GROSS_VALUE" else { return nil }
    return TransactionUnit(type: unit.type, amount: unit.amount, currency: unit.currency)
  }
}
