import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Derived from PP0.90.0 OnvistaPDFExtractor trade/refund sections.
import Foundation
import PortfolioCore

func onvistaTrade(
  _ text: String, context: ImportContext, position: OnvistaPosition, result: inout ImportPreview,
  refunds: inout [Transaction]
) throws {
  let heading = try onvistaUniqueRow(
    text, "^(?:Spitze )?(Kauf|Verkauf|Gesamtf.lligkeit|Abrechnung)(?: |$)", "Handelsüberschrift")
  let bought = !onvistaMatchingRows(text, "^Wir haben für Sie gekauft(?: |$)").isEmpty
  let sold = !onvistaMatchingRows(text, "^Wir haben für Sie verkauft(?: |$)").isEmpty
  let redeemed = heading[1] != "Kauf" && heading[1] != "Verkauf"
  let sell: Bool
  switch heading[1] {
  case "Kauf" where bought && !sold:
    sell = false
  case "Verkauf" where sold && !bought:
    sell = true
  case "Abrechnung"
  where !bought && !sold
    && !onvistaMatchingRows(text, "^Ausbuchung:(?: |$)").isEmpty:
    sell = true
  case "Abrechnung", "Kauf", "Verkauf":
    throw PortfolioIOError.invalid("Onvista: Handelsrichtung fehlt oder ist widersprüchlich")
  default:
    guard redeemed && !bought && !sold else {
      throw PortfolioIOError.invalid("Onvista: Fälligkeit widerspricht Handelsrichtung")
    }
    sell = true
  }
  let money = try OnvistaSettlement(text)
  var date = money.date
  if let day = regexFirst(text, "^Handelstag (\(pdfDay))", options: .anchorsMatchLines) {
    date = try importDate(day[1])
    if let time = regexFirst(text, "^Handelszeit ([0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)
    {
      date = try importDate(String(date.prefix(10)) + "T" + time[1])
    }
  }
  var units: [TransactionUnit] = []
  let cost = try onvistaUnits(text, currency: money.currency, fx: money.fx)
  let grossRows = onvistaMatchingRows(text, "^.* Kurswert +([A-Z]{3}) +([0-9.,]+)-?$")
  guard grossRows.count <= 1 else {
    throw PortfolioIOError.invalid("Onvista: Kurswert mehrdeutig")
  }
  if let gross = grossRows.first {
    let amount = try onvistaMoney(gross[2])
    if let fx = money.fx {
      guard position.currency == fx.foreign, gross[1] == fx.foreign else {
        throw PortfolioIOError.invalid("Onvista: Handels-/Kurswährung widersprüchlich")
      }
      units.append(try fx.gross(amount, from: gross[1]))
    } else {
      let interest =
        try regexFirst(
          text, "^St.ckzinsaufwand ([A-Z]{3}) ([0-9.,]+)$", options: .anchorsMatchLines
        ).map { try onvistaMoney($0[2]) } ?? "0"
      let expected =
        decimalValue(amount) + (sell ? -1 : 1)
        * cost.reduce(Decimal.zero) { $0 + decimalValue($1.amount) } + decimalValue(interest)
      guard gross[1] == money.currency, expected == decimalValue(money.amount) else {
        throw PortfolioIOError.invalid("Onvista: Kurswert/Kosten/Netto widersprechen sich")
      }
    }
  } else if !redeemed || money.fx != nil {
    throw PortfolioIOError.invalid("Onvista: Handel ohne belegten Kurswert")
  }
  units += cost
  try reconcileOnvistaGross(&units, net: money.amount, buy: !sell)
  var note = onvistaNote(text)
  if let extra = regexFirst(
    text, "^(Zwangsabfindung gem.ß Hauptversammlungsbeschluss .*) Der .bertragungsbeschluss .*$",
    options: .anchorsMatchLines)?[1]
    ?? regexFirst(text, "^(St.ckzinsaufwand [A-Z]{3} [0-9.,]+)$", options: .anchorsMatchLines)?[1]
  {
    note = [note, extra].compactMap { $0 }.joined(separator: " | ")
  }
  try appendOnvistaTransaction(
    &result, context, position, type: sell ? "SELL" : "BUY", date: date, amount: money.amount,
    currency: money.currency, units: units, note: note)
  let rows = onvistaMatchingRows(text, "^(\(pdfDay)) ([0-9]+) ([0-9]+) ([A-Z]{3}) ([0-9.,]+)$")
  if !rows.isEmpty {
    guard rows.count == 1, text.contains("zu versteuern (negativ)") else {
      throw PortfolioIOError.invalid("Onvista: Steuererstattung nicht eindeutig zugeordnet")
    }
    let row = rows[0]
    let amount = try onvistaMoney(row[5])
    let refundTaxes = onvistaMatchingRows(
      text, "^(?:Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer) ([A-Z]{3}) ([0-9.,]+)$")
    guard !refundTaxes.isEmpty, refundTaxes.allSatisfy({ $0[1] == row[4] }),
      try refundTaxes.reduce(Decimal.zero, { $0 + decimalValue(try onvistaMoney($1[2])) })
        == decimalValue(amount)
    else {
      throw PortfolioIOError.invalid(
        "Onvista: Steuererstattung und Einzelsteuern widersprechen sich")
    }
    var refundUnits: [TransactionUnit] = []
    if let fx = money.fx { refundUnits = [try fx.gross(amount, from: row[4])] }
    var temp = ImportPreview(source: result.source)
    let ctx = ImportContext(
      accountId: context.accountId, portfolioId: context.portfolioId,
      baseCurrency: context.baseCurrency,
      existingSecurities: context.existingSecurities + result.securities,
      accountCurrency: context.accountCurrency, currencyAccountIds: context.currencyAccountIds)
    try appendOnvistaTransaction(
      &temp, ctx, position, type: "TAX_REFUND", date: date, amount: amount, currency: row[4],
      units: refundUnits, note: "Abrechnungs-Nr. " + row[3])
    refunds += temp.transactions
  }
}
func onvistaIncome(
  _ text: String, context: ImportContext, position: OnvistaPosition, result: inout ImportPreview
) throws {
  let dates = regexMatches(position.row, pdfDay).map { $0[0] }
  var note = onvistaNote(text)
  if let extra = regexFirst(
    text, "^(Ertrag für [0-9]{4}(?:/[0-9]{2})?) ", options: .anchorsMatchLines)?[1]
  {
    note = [note, extra].compactMap { $0 }.joined(separator: " | ")
  } else if text.contains("Kapitalrückzahlung") {
    note = [note, "Kapitalrückzahlung"].compactMap { $0 }.joined(separator: " | ")
  }
  if text.contains("Ertragsthesaurierung ") && !text.contains("Steuerliquidität") {
    let zero = try onvistaUniqueRow(
      text, "^Steuerpflichtiger Betrag gem.* ([A-Z]{3}) ([0-9.,]+)$", "thesaurierter Steuerbetrag")
    guard let day = dates.last else {
      throw PortfolioIOError.invalid("Onvista: Thesaurierungsdatum fehlt")
    }
    appendOnvistaSkip(
      &result, position: position, date: try importDate(day), amount: try onvistaMoney(zero[2]),
      currency: zero[1],
      reason: "Original-PP überspringt Thesaurierung ohne Geldbewegung; keine Nullbuchung.")
    return
  }
  let money = try OnvistaSettlement(text)
  let date = try dates.last.map { try importDate($0) } ?? money.date
  let exDate = try dates.count >= 2 ? importDate(dates[0]) : nil
  var units: [TransactionUnit] = []
  if let fx = money.fx {
    guard position.currency == fx.foreign else {
      throw PortfolioIOError.invalid("Onvista: Ertrags-/Kurswährung widersprüchlich")
    }
    let patterns = [
      "^Ertrag für [0-9]{4}(?:/[0-9]{2})? ([A-Z]{3}) ([0-9.,]+)$",
      "^ausl.ndische Dividende ([A-Z]{3}) ([0-9.,]+)$", "^Barausgleich ([A-Z]{3}) ([0-9.,]+)$",
      "^Steuerpflichtiger Aussch.ttungsbetrag ([A-Z]{3}) ([0-9.,]+)$",
    ]
    guard let row = patterns.compactMap({ regexFirst(text, $0, options: .anchorsMatchLines) }).first
    else { throw PortfolioIOError.invalid("Onvista: FX-Ertrag ohne belegtes Brutto") }
    units.append(try fx.gross(onvistaMoney(row[2]), from: row[1]))
  }
  units += try onvistaUnits(text, currency: money.currency, fx: money.fx)
  let type = text.contains("Ertragsthesaurierung ") ? "TAXES" : "DIVIDENDS"
  let amount =
    type == "TAXES"
    ? try onvistaMoney(
      onvistaUniqueRow(text, "^Steuerliquidit.t ([A-Z]{3}) ([0-9.,]+)$", "Steuerliquidität")[2])
    : money.amount
  try reconcileOnvistaGross(&units, net: amount, buy: false)
  try appendOnvistaTransaction(
    &result, context, position, type: type, date: date, amount: amount, currency: money.currency,
    units: units, note: note, exDate: exDate)
}
