import ImportKit
// SPDX-License-Identifier: EPL-1.0
// USD trade confirmations based on FirstradeSecuritiesIncPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let firstradeIssuer = "Firstrade Securities Inc."
private let firstradeDate = #"[0-9]{2}/[0-9]{2}/[0-9]{2}"#
private let firstradeNumber = #"[0-9.,]+"#
private let firstradeTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let firstradeFees = ["UNSOLICITED FEES", "UNSOLICITED OPTION FEE", "CLOSING CONTRACT FEES"]

func isFirstradeDocument(_ raw: String) -> Bool {
  regexFirst(raw, #"^[ \t]*FIRSTRADE HOUSE(?:[ \t]|$)"#, options: .anchorsMatchLines) != nil
    && regexFirst(raw, #"^[ \t]*TRADE SETTLEMENT ACCT[ \t]*$"#, options: .anchorsMatchLines) != nil
}

func parseFirstradePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: firstradeIssuer)
  do {
    guard isFirstradeDocument(raw) else {
      throw PortfolioIOError.invalid("Firstrade: Absender oder Handelstabelle fehlt")
    }
    let lines = raw.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter {
        !$0.isEmpty
      }
    let headings = lines.indices.filter {
      lines[$0] == "ACTION SYMBOL CUSIP DATE DATE TYPE QUANTITY PRICE"
    }
    guard headings.count == 1, let heading = headings.first else {
      throw PortfolioIOError.invalid("Firstrade: eindeutige Handelstabelle fehlt")
    }
    let starts = lines.indices.filter { $0 > heading && lines[$0].hasPrefix("YOU ") }
    guard !starts.isEmpty else {
      throw PortfolioIOError.invalid("Firstrade: keine Handelszeile gefunden")
    }
    for (offset, start) in starts.enumerated() {
      try Task.checkCancellation()
      let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
      let trade = try FirstradeTrade(lines[start..<end])
      let security = try resolveFirstradeSecurity(trade, context: context, result: &result)
      try appendImportTransaction(
        &result, context, type: trade.bought ? "BUY" : "SELL", date: trade.date,
        amount: trade.net, currency: "USD", shares: trade.shares, securityID: security.id,
        units: trade.units)
    }
    return result
  } catch {
    var failed = ImportPreview(source: firstradeIssuer)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct FirstradeTrade {
  let bought: Bool
  let identifier: String
  let ticker: String
  let name: String
  let date: String
  let shares: String
  let net: String
  let units: [TransactionUnit]

  init(_ rows: ArraySlice<String>) throws {
    guard let heading = rows.first, let principal = rows.dropFirst().first,
      let trade = regexFirst(
        heading,
        #"^YOU (BOUGHT|SOLD) (?:(\#(firstradeTicker)) )?([A-Z0-9]{7}|[A-Z0-9]{9}) (\#(firstradeDate)) (\#(firstradeDate)) (?:MARGIN|CASH|SHORT) ([0-9]) \$(\#(firstradeNumber))$"#
      )
    else {
      throw PortfolioIOError.invalid("Firstrade: Aktien- oder Optionszeile ist nicht unterstützt")
    }
    bought = trade[1] == "BOUGHT"
    identifier = trade[3]
    let gross: String
    if identifier.count == 7, trade[2].isEmpty,
      let option = regexFirst(
        principal,
        #"^(?:PUT|CALL) (\#(firstradeTicker)) (\#(firstradeDate)) \#(firstradeNumber) (.+) PRINCIPAL \$(\#(firstradeNumber))$"#
      )
    {
      ticker = option[1]
      name = option[3]
      gross = option[4]
      guard try firstradeDay(option[2]) >= firstradeDay(trade[4]) else {
        throw PortfolioIOError.invalid("Firstrade: Optionsverfall liegt vor dem Handelstag")
      }
    } else if identifier.count == 9, !trade[2].isEmpty,
      let security = regexFirst(principal, #"^(.+) PRINCIPAL \$(\#(firstradeNumber))$"#)
    {
      ticker = trade[2]
      name = security[1]
      gross = security[2]
    } else {
      throw PortfolioIOError.invalid("Firstrade: Wertpapierkennung oder USD-Bruttobetrag fehlt")
    }
    let tradeDate = try firstradeDay(trade[4])
    // PP uses the second date on the trade line, which is the value date.
    date = try firstradeDay(trade[5])
    shares = try importNumber(trade[6], locale: "en")
    let price = decimalValue(try importNumber(trade[7], locale: "en"))
    guard date >= tradeDate, decimalValue(shares) > 0, price > 0 else {
      throw PortfolioIOError.invalid("Firstrade: Stückzahl, Kurs oder Valuta ist ungültig")
    }

    let totals = rows.indices.filter { rows[$0].contains("NET AMOUNT") }
    guard totals.count == 1, let total = totals.first, total > rows.startIndex + 1,
      let cash = regexFirst(
        rows[total], #"^(?:UNSOLICITED |SHORT\. )?NET AMOUNT \$(\#(firstradeNumber))$"#)
    else {
      throw PortfolioIOError.invalid("Firstrade: eindeutiger USD-Nettobetrag fehlt")
    }
    var fees: [String: String] = [:]
    for line in rows[(rows.startIndex + 2)..<total] {
      let names = firstradeFees.joined(separator: "|")
      guard let fee = regexFirst(line, #"^(\#(names)) \$(\#(firstradeNumber))$"#),
        fees[fee[1]] == nil
      else {
        throw PortfolioIOError.invalid("Firstrade: unbekannte oder doppelte Gebührenposition")
      }
      fees[fee[1]] = try importNumber(fee[2], locale: "en", precision: 2)
    }
    units = firstradeFees.compactMap { name in
      fees[name].map { TransactionUnit(type: "FEE", amount: $0, currency: "USD") }
    }
    net = try importNumber(cash[1], locale: "en", precision: 2)
    let grossAmount = decimalValue(try importNumber(gross, locale: "en", precision: 2))
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard decimalValue(net) > 0, grossAmount > 0,
      decimalValue(net) == grossAmount + (bought ? charges : -charges)
    else {
      throw PortfolioIOError.invalid("Firstrade: Brutto, Gebühren und Netto widersprechen sich")
    }
  }
}

private func firstradeDay(_ input: String) throws -> String {
  let parts = input.split(separator: "/")
  guard parts.count == 3 else {
    throw PortfolioIOError.invalid("Firstrade: ungültiges US-Datum")
  }
  return try importDate("20" + parts[2] + "-" + parts[0] + "-" + parts[1])
}

private func resolveFirstradeSecurity(
  _ trade: FirstradeTrade, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let existing = context.existingSecurities + result.securities
  let identified = existing.filter { $0.wkn == trade.identifier }
  // The contract identifier distinguishes options with the same underlying asset.
  let matches =
    identified.isEmpty && trade.identifier.count == 9
    ? existing.filter { $0.ticker == trade.ticker && $0.wkn?.count != 7 }
    : identified
  let active = matches.filter { $0.retired != true }
  let candidates = active.isEmpty ? matches : active
  guard candidates.count <= 1 else {
    throw PortfolioIOError.invalid("Firstrade: Wertpapierkennung ist mehrdeutig")
  }
  if let security = candidates.first {
    guard security.currency == "USD", security.wkn == nil || security.wkn == trade.identifier,
      security.ticker == nil || security.ticker == trade.ticker
    else {
      throw PortfolioIOError.invalid(
        "Firstrade: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return security
  }
  let security = Security(
    id: UUID().uuidString.lowercased(), name: trade.name, currency: "USD", wkn: trade.identifier,
    ticker: trade.ticker, feed: "MANUAL")
  result.securities.append(security)
  return security
}
