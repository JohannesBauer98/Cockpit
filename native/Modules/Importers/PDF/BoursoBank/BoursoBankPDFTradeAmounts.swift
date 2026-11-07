import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct BoursoTradeAmounts {
  let currency: String
  let amount: Decimal
  let nominalGross: Decimal
  let units: [TransactionUnit]
  var fx: (quote: Decimal, converted: Decimal)?
}

private struct BoursoMoney {
  let amount: Decimal
  let currency: String
}

private func boursoMoneyRow(_ line: String, allowed: ClosedRange<Int>) throws -> [BoursoMoney] {
  let rows = regexMatches(line, "(?:^| )(\(boursoMoney)) ([A-Z]{3})(?= |$)")
  guard allowed.contains(rows.count), rows.map({ $0[1] + " " + $0[2] }).joined(separator: " ") == line else {
    throw boursoError("Zahlungstabelle hat eine unbekannte Spaltenbelegung.")
  }
  return try rows.map { BoursoMoney(amount: try boursoAmount($0[1]), currency: $0[2]) }
}

func boursoTradeAmounts(_ text: String, buy: Bool, fund: Bool, instrumentCurrency: String) throws -> BoursoTradeAmounts {
  if let table = try boursoOptional(text, "^Montant transaction brut[^\\n]*$\\n([^\\n]+)", "Bruttotabelle") {
    guard !fund else { throw boursoError("Fondsorder mit Börsenabrechnung ist nicht eindeutig.") }
    return try boursoExchangeTrade(text, rawGross: table[1], buy: buy, instrumentCurrency: instrumentCurrency)
  }
  let direction = buy ? "débit" : "crédit"
  let header = try boursoMatch(text,
    "^Montant brut[^\\n]*Montant net au \(direction) de votre compte$\\n([^\\n]+)", "Abrechnungstabelle")
  let rows = try boursoMoneyRow(header[1], allowed: 3...4)
  guard rows.allSatisfy({ $0.currency == instrumentCurrency }), !fund || rows.count == 4 else {
    throw boursoError("Währung oder Gebührenstruktur der Abrechnung ist nicht eindeutig.")
  }
  let gross = rows[0].amount
  let net = rows[rows.count - 1].amount
  let commission = rows[1].amount
  let tax = rows.count == 4 ? rows[2].amount : .zero
  guard gross > 0, net > 0, !fund || tax == 0,
        gross + (buy ? commission + tax : -(commission + tax)) == net else {
    throw boursoError("Bruttobetrag, Abzüge und Nettoabrechnung stimmen nicht überein.")
  }
  var units: [TransactionUnit] = []
  if rows.count == 4 {
    units.append(TransactionUnit(type: "TAX", amount: decimalString(tax), currency: instrumentCurrency))
  }
  units.append(TransactionUnit(type: "FEE", amount: decimalString(commission), currency: instrumentCurrency))
  return BoursoTradeAmounts(currency: instrumentCurrency, amount: net, nominalGross: gross, units: units)
}

private func boursoExchangeTrade(_ text: String, rawGross: String, buy: Bool, instrumentCurrency: String) throws
  -> BoursoTradeAmounts {
  let gross = try boursoMoneyRow(rawGross, allowed: 3...5)
  let grossAmount = gross[0].amount
  guard grossAmount > 0, gross.allSatisfy({ $0.currency == instrumentCurrency }),
        gross.dropFirst().allSatisfy({ $0.amount == 0 || $0.amount == grossAmount }) else {
    throw boursoError("Zinsen oder Fremdwährungsgebühren sind nicht eindeutig ausgewiesen.")
  }
  let feeRow = try boursoMatch(text, "^Commission Frais divers Montant total des frais$\\n([^\\n]+)", "Gebührentabelle")
  let fees = try boursoMoneyRow(feeRow[1], allowed: 3...3)
  let direction = buy ? "débit" : "crédit"
  let settleRow = try boursoMatch(text, "^Montant net au \(direction) de votre compte$\\n([^\\n]+)", "Abrechnungsbetrag")
  let settlement = try boursoMoneyRow(settleRow[1], allowed: 1...1)[0]
  guard fees.allSatisfy({ $0.currency == settlement.currency }), fees[0].amount + fees[1].amount == fees[2].amount else {
    throw boursoError("Gebührenpositionen ergeben nicht die Gebührensumme in Verrechnungswährung.")
  }
  let quote = try boursoOptional(text, "^Contrevalorisation en [A-Z]+ (\(boursoNumber)) (\(boursoMoney)) ([A-Z]{3})$",
                                 "Devisenkurs")
  let converted: Decimal
  var fx: (quote: Decimal, converted: Decimal)?
  if let quote {
    let rate = try boursoAmount(quote[1], precision: 12)
    converted = try boursoAmount(quote[2])
    guard quote[3] == settlement.currency, settlement.currency != instrumentCurrency, rate > 0,
          rounded(grossAmount / rate) == converted else {
      throw boursoError("Devisenkurs, Bruttobetrag und Gegenwert widersprechen sich.")
    }
    fx = (rate, converted)
  } else {
    guard settlement.currency == instrumentCurrency else { throw boursoError("Devisenkurs fehlt.") }
    converted = grossAmount
  }
  let totalFee = fees[2].amount
  guard settlement.amount > 0, converted + (buy ? totalFee : -totalFee) == settlement.amount else {
    throw boursoError("Gegenwert und Gebühren ergeben nicht den ausgewiesenen Abrechnungsbetrag.")
  }
  let units = [fees[1], fees[0]].map {
    TransactionUnit(type: "FEE", amount: decimalString($0.amount), currency: $0.currency)
  }
  return BoursoTradeAmounts(currency: settlement.currency, amount: settlement.amount, nominalGross: grossAmount,
                            units: units, fx: fx)
}
