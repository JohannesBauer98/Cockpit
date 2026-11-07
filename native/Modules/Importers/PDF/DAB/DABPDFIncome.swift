import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private struct DABIncomePosition {
  let name: String
  let isin: String
  let wkn: String?
  let currency: String
  let shares: Decimal
  let exDate: String?
  let perShare: Decimal?
}

private func dabIncomePosition(_ text: String) throws -> DABIncomePosition {
  if let row = dabFirst(
    text,
    "^Gattungsbezeichnung ISIN\\n(.*) (\(dabID))\\nNominal .*\\nSTK ([0-9.,]+) (\(dabDay)) \(dabDay) ([A-Z]{3}) ([0-9.,]+)$"
  ) {
    return .init(
      name: row[1], isin: row[2], wkn: nil, currency: row[5], shares: try dabNumber(row[3]),
      exDate: try importDate(row[4]), perShare: try dabNumber(row[6]))
  }
  if let row = dabFirst(
    text,
    "^Gattungsbezeichnung F.lligkeit Zinstermin ISIN\\n(.*) \(dabDay) (\(dabDay)) (\(dabID))\\nNominal .*\\n([A-Z]{3}) ([0-9.,]+) .* [0-9.,]+ +%.*$"
  ) {
    return .init(
      name: row[1], isin: row[3], wkn: nil, currency: row[4],
      shares: try dabNumber(row[5]) / 100, exDate: try importDate(row[2]), perShare: nil)
  }
  let row = try dabOne(
    text, "^Wertpapierbezeichnung WKN ISIN\\n(.*) ([A-Z0-9]{6}) (\(dabID))$", "Ertragswertpapier")
  let shares = try dabOne(text, #"^([0-9.,]+) St.ck$"#, "Ertragsstückzahl")
  let price = try dabOne(
    text, #"^(?:Dividende pro St.ck|Ertragsaussch.ttung je Anteil) ([0-9.,]+) ([A-Z]{3}) .*$"#,
    "Ertrag pro Stück")
  return .init(
    name: row[1], isin: row[3], wkn: row[2], currency: price[2],
    shares: try dabNumber(shares[1]), exDate: nil, perShare: try dabNumber(price[1]))
}

func appendDABIncome(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
  let position = try dabIncomePosition(text)
  let legacy = dabMatches(
    text, "^(\(dabDay)) +[0-9]+ +(?:([A-Z]{3})/([A-Z]{3}) +([0-9.,]+) +)?([A-Z]{3}) +([0-9.,]+)$")
  let modern = dabMatches(text, #"^Netto(?: in [A-Z]{3})? zugunsten .* ([0-9.,]+) ([A-Z]{3})$"#)
  let net: DABMoney
  let day: String
  if legacy.count == 1, modern.isEmpty {
    let row = legacy[0]
    net = DABMoney(currency: row[5], amount: try dabAmount(row[6]))
    day = row[1]
  } else if modern.count == 1, legacy.isEmpty {
    net = DABMoney(currency: modern[0][2], amount: try dabAmount(modern[0][1]))
    day = try dabOne(text, "^Valuta (\(dabDay)) .*$", "Valuta")[1]
  } else {
    throw dabInvalid("Ertragsbuchung fehlt oder ist mehrdeutig.")
  }
  let fx: DABFX?
  if let row = legacy.first, !row[2].isEmpty {
    fx = try DABFX(base: row[2], term: row[3], raw: row[4])
  } else if let row = dabFirst(text, #"^Devisenkurs ([0-9.,]+) ([A-Z]{3}) / ([A-Z]{3})$"#) {
    fx = try DABFX(base: row[3], term: row[2], raw: row[1])
  } else if let row = dabFirst(text, #"^Devisenkurs: ([A-Z]{3})/([A-Z]{3}) ([0-9.,]+)$"#) {
    // The old foreign-dividend variant intentionally assigns the columns in
    // reverse order. That is observable for the two inconsistent USD slips.
    let reverse = dabFirst(text, #"^ausl.ndische Dividende "#) != nil
    fx = try DABFX(base: row[reverse ? 2 : 1], term: row[reverse ? 1 : 2], raw: row[3])
  } else {
    fx = nil
  }

  let security = try dabSecurity(
    &result, context, name: position.name, isin: position.isin,
    currency: position.currency, wkn: position.wkn)
  let costs = try dabCostUnits(
    text, currency: net.currency, securityCurrency: security.currency, fx: fx)
  let expected = net.amount + costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let grossRows = dabMatches(text, #"^Brutto in ([A-Z]{3}) ([0-9.,]+) ([A-Z]{3})$"#)
  guard grossRows.allSatisfy({ $0[1] == $0[3] }) else {
    throw dabInvalid("Bruttowährung widerspricht der Angabe.")
  }
  let official = dabFirst(
    text,
    #"^(?:ausl.ndische Dividende|Steuerpflichtiger Aussch.ttungsbetrag|Ertrag f.r [0-9]{4}(?:/[0-9]{2})?) ([A-Z]{3}) +([0-9.,]+)(?: .*)?$"#
  )
  let localGross: Decimal?
  if let local = grossRows.first(where: { $0[1] == net.currency }) {
    localGross = try dabAmount(local[2])
  } else if let official {
    let money = DABMoney(currency: official[1], amount: try dabAmount(official[2]))
    localGross =
      money.currency == net.currency ? money.amount : try fx?.convert(money, to: net.currency)
  } else if let price = position.perShare {
    let money = DABMoney(currency: position.currency, amount: rounded(price * position.shares))
    localGross =
      money.currency == net.currency ? money.amount : try fx?.convert(money, to: net.currency)
  } else {
    localGross = nil
  }

  // Compare the published per-share distribution as well as printed gross
  // and net; do not reproduce the original's missing or double-counted tax.
  if let price = position.perShare {
    let foreign = DABMoney(currency: position.currency, amount: rounded(price * position.shares))
    if let converted = foreign.currency == net.currency
      ? foreign.amount : try fx?.convert(foreign, to: net.currency),
      abs(converted - expected) > Decimal(string: "0.01")!
    {
      throw dabInvalid("Ertrag pro Stück, Steuern und Nettobuchung widersprechen sich.")
    }
  }
  if let localGross, abs(localGross - expected) > Decimal(string: "0.01")! {
    throw dabInvalid("Bruttoertrag, Steuern und Nettobuchung widersprechen sich.")
  }
  var units: [TransactionUnit] = []
  if net.currency != security.currency {
    guard let fx, let localGross else {
      throw dabInvalid("Ertrags-FX benötigt belegtes Brutto und Kurs.")
    }
    let foreignAmount: Decimal
    if let foreign = grossRows.first(where: { $0[1] == security.currency }) {
      foreignAmount = try dabAmount(foreign[2])
    } else if let official, official[1] == security.currency {
      foreignAmount = try dabAmount(official[2])
    } else {
      foreignAmount = try fx.convert(
        DABMoney(currency: net.currency, amount: localGross), to: security.currency)
    }
    units.append(
      .init(
        type: "GROSS_VALUE", amount: decimalString(localGross), currency: net.currency,
        forexAmount: decimalString(foreignAmount), forexCurrency: security.currency,
        exchangeRate: decimalString(try fx.rate(to: net.currency))))
  }
  units += costs
  try dabAdjustGross(&units, to: expected)
  try appendImportTransaction(
    &result, context, type: "DIVIDENDS", date: try importDate(day),
    amount: decimalString(net.amount), currency: net.currency,
    shares: decimalString(position.shares), securityID: security.id, units: units,
    note: dabNote(text))
  result.transactions[result.transactions.count - 1].exDate = position.exDate
}
