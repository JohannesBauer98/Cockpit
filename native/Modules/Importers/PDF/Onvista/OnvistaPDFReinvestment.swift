import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 Onvista reinvestment: distinct dividend and purchase, explicit cash reconciliation.
import Foundation
import PortfolioCore

func onvistaReinvestment(_ text: String, context: ImportContext, result: inout ImportPreview) throws
{
  let parts = text.components(separatedBy: "Gattungsbezeichnung ISIN\n")
  guard parts.count == 3 else {
    throw PortfolioIOError.invalid("Onvista: Wiederanlage benötigt genau zwei Wertpapierpositionen")
  }
  let first = try OnvistaPosition(
    "Gattungsbezeichnung ISIN\n" + parts[1], defaultCurrency: context.baseCurrency)
  let second = try OnvistaPosition(
    "Gattungsbezeichnung ISIN\n" + parts[2], defaultCurrency: context.baseCurrency)
  let dates = regexMatches(first.row, pdfDay).map { $0[0] }
  guard dates.count == 2, let quote = regexFirst(second.row, "^STK [0-9.,]+ ([A-Z]{3}) ([0-9.,]+)$")
  else { throw PortfolioIOError.invalid("Onvista: Wiederanlage Datum/Preis fehlt") }
  let date = try importDate(dates[1])
  let exDate = try importDate(dates[0])
  let note = onvistaNote(text)
  let buyNote = [note, "Reinvestierung: " + first.isin].compactMap { $0 }.joined(separator: " | ")
  if let row = regexFirst(
    text, "^Leistungen aus dem steuerlichen Einlagenkonto .* ([A-Z]{3}) ([0-9.,]+)$",
    options: .anchorsMatchLines)
  {
    let amount = try onvistaMoney(row[2])
    let price = decimalValue(try importNumber(quote[2], locale: "de"))
    guard row[1] == first.currency, row[1] == second.currency,
      rounded(price * decimalValue(second.shares)) == decimalValue(amount),
      try onvistaUnits(text, currency: row[1], fx: nil).isEmpty
    else { throw PortfolioIOError.invalid("Onvista: steuerfreie Wiederanlage widersprüchlich") }
    try appendOnvistaTransaction(
      &result, context, second, type: "BUY", date: date, amount: amount, currency: row[1],
      note: buyNote)
    try appendOnvistaTransaction(
      &result, context, first, type: "DIVIDENDS", date: date, amount: amount, currency: row[1],
      note: note, exDate: exDate)
  } else {
    let money = try OnvistaSettlement(text)
    guard let fx = money.fx, first.currency == fx.foreign, second.currency == fx.foreign,
      text.contains("Betrag zu Ihren Lasten")
    else {
      throw PortfolioIOError.invalid("Onvista: Wiederanlage ohne belegte Kurs-/Lastenrichtung")
    }
    let dividend = try onvistaUniqueRow(
      text, "^ausl.ndische Dividende ([A-Z]{3}) ([0-9.,]+)$", "Dividende")
    let cash = try onvistaUniqueRow(text, "^Barausgleich ([A-Z]{3}) ([0-9.,]+)$", "Barausgleich")
    guard dividend[1] == fx.base, cash[1] == fx.foreign else {
      throw PortfolioIOError.invalid("Onvista: Wiederanlagewährungen widersprüchlich")
    }
    let dividendAmount = try onvistaMoney(dividend[2])
    let cashAmount = try fx.convert(onvistaMoney(cash[2]), from: cash[1])
    var units = try onvistaUnits(parts[2], currency: money.currency, fx: fx)
    guard units.count == 1, units[0].type == "FEE",
      try onvistaUnits(parts[1], currency: money.currency, fx: fx, fees: false).isEmpty
    else { throw PortfolioIOError.invalid("Onvista: Wiederanlagekosten außerhalb geprüfter Form") }
    let cost = decimalValue(units[0].amount)
    let gross = decimalValue(dividendAmount) - decimalValue(cashAmount)
    let net = gross + cost
    let printed = rounded(
      decimalValue(second.shares) * decimalValue(try importNumber(quote[2], locale: "de")))
    guard cost - decimalValue(cashAmount) == decimalValue(money.amount), gross > 0,
      decimalValue(try fx.convert(decimalString(printed), from: fx.foreign)) == gross
    else {
      throw PortfolioIOError.invalid(
        "Onvista: Wiederanlagepreis/Barausgleich/Netto widersprechen sich")
    }
    units.append(
      TransactionUnit(
        type: "GROSS_VALUE", amount: decimalString(gross), currency: fx.base,
        forexAmount: decimalString(printed), forexCurrency: fx.foreign, exchangeRate: fx.inverse))
    try appendOnvistaTransaction(
      &result, context, second, type: "BUY", date: date, amount: decimalString(net),
      currency: fx.base, units: units, note: buyNote)
    try appendOnvistaTransaction(
      &result, context, first, type: "DIVIDENDS", date: date, amount: dividendAmount,
      currency: fx.base, units: [try fx.gross(dividendAmount, from: fx.base)], note: note,
      exDate: exDate)
  }
}
