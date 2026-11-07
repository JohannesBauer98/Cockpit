import ImportKit
// SPDX-License-Identifier: EPL-1.0
// GBP trade confirmations based on AvivaPLCPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let avivaIssuer = "Aviva Pension Trustees UK Limited"
private let avivaNumber = #"[0-9.,]+"#

func isAvivaDocument(_ raw: String) -> Bool {
  raw.contains(avivaIssuer)
    && regexFirst(
      raw, #"^[ \t]*You have (?:PURCHASED|SOLD)(?::|[ \t]|$)"#, options: .anchorsMatchLines) != nil
}

func parseAvivaPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: avivaIssuer)
  do {
    guard isAvivaDocument(raw) else {
      throw PortfolioIOError.invalid("Aviva: Absender oder Handelsbestätigung fehlt")
    }
    let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let starts = lines.indices.filter { lines[$0].hasPrefix("You have ") }
    for (offset, start) in starts.enumerated() {
      try Task.checkCancellation()
      let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
      guard let action = regexFirst(lines[start], #"^You have (PURCHASED|SOLD):?$"#) else {
        throw PortfolioIOError.invalid("Aviva: Handelsrichtung ist nicht eindeutig")
      }
      let rows = lines[(start + 1)..<end]
      let trade = try AvivaTrade(rows)
      let security = try avivaSecurity(trade, context: context, result: &result)
      try appendImportTransaction(
        &result, context, type: action[1] == "PURCHASED" ? "BUY" : "SELL", date: trade.date,
        amount: trade.amount, currency: "GBP", shares: trade.shares, securityID: security.id,
        note: trade.note)
    }
    return result
  } catch {
    var failed = ImportPreview(source: avivaIssuer)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct AvivaTrade {
  let name: String
  let isin: String?
  let sedol: String?
  let ticker: String?
  let date: String
  let shares: String
  let amount: String
  let note: String?

  init(_ rows: ArraySlice<String>) throws {
    func fields(_ label: String, _ pattern: String, required: Bool = true) throws -> [String]? {
      let matching = rows.filter { $0.hasPrefix(label) }
      if matching.isEmpty && !required { return nil }
      guard matching.count == 1, let row = matching.first, let result = regexFirst(row, pattern)
      else { throw PortfolioIOError.invalid("Aviva: \(label) fehlt oder ist mehrdeutig") }
      return result
    }
    guard
      let investment = try fields("Investment Name:", #"^Investment Name: (.+)$"#),
      let quantity = try fields("Number of units:", #"^Number of units: (\#(avivaNumber))$"#),
      let execution = try fields(
        "Execution date",
        #"^Execution date(?:/time)?: ([0-9]{2}) ([A-Za-z]{3}) ([0-9]{4}) ([0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.000)?$"#
      )
    else {
      throw PortfolioIOError.invalid("Aviva: Wertpapier, Stückzahl oder Ausführungsdatum fehlt")
    }
    name = investment[1]
    isin = try fields("ISIN:", #"^ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, required: false)?[1]
    sedol = try fields("SEDOL:", #"^SEDOL: ([A-Z0-9]{7})$"#, required: false)?[1]
    ticker = try fields(
      "Citicode:", #"^Citicode: ([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?)\.[A-Z0-9]+$"#,
      required: false)?[1]
    guard
      (isin == nil && sedol == nil && ticker == nil)
        || (isin != nil && sedol != nil && ticker != nil)
    else {
      throw PortfolioIOError.invalid("Aviva: ISIN, SEDOL und Citicode sind unvollständig")
    }

    let totals = rows.filter {
      $0.hasPrefix("Total Consideration") || $0.hasPrefix("Consideration")
    }
    guard totals.count == 1, let total = totals.first,
      let booking = regexFirst(total, #"^(?:Total )?Consideration:? £(\#(avivaNumber))$"#),
      !rows.contains(where: {
        regexFirst($0, #"^(?:Fees?|Commission|Charges?|Tax|Stamp Duty)(?:\s*[:£]|\s+[0-9])"#) != nil
      })
    else {
      throw PortfolioIOError.invalid(
        "Aviva: GBP-Gegenwert oder Kostenaufstellung ist nicht eindeutig")
    }
    shares = try importNumber(quantity[1], locale: "en", precision: 8)
    amount = try importNumber(booking[1], locale: "en", precision: 2)
    guard decimalValue(shares) > 0, decimalValue(amount) > 0 else {
      throw PortfolioIOError.invalid("Aviva: Stückzahl und GBP-Gegenwert müssen positiv sein")
    }
    if let printedPrice = try fields("Price", #"^Price:? £(\#(avivaNumber))$"#, required: false) {
      let price = decimalValue(try importNumber(printedPrice[1], locale: "en"))
      guard price > 0 else { throw PortfolioIOError.invalid("Aviva: ungültiger GBP-Kurs") }
    }

    let months = [
      "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
    ]
    guard let month = months.firstIndex(of: execution[2].uppercased()) else {
      throw PortfolioIOError.invalid("Aviva: ungültiges britisches Ausführungsdatum")
    }
    date = try importDate(
      execution[3] + String(format: "-%02d-", month + 1) + execution[1] + "T" + execution[4])
    if let value = try fields(
      "Settlement date:", #"^Settlement date: ([0-9]{2})/([0-9]{2})/([0-9]{4})$"#, required: false)
    {
      let settlement = try importDate(value[3] + "-" + value[2] + "-" + value[1])
      guard settlement.prefix(10) >= date.prefix(10) else {
        throw PortfolioIOError.invalid("Aviva: Valuta liegt vor dem Handelstag")
      }
    }
    note = try fields("Order reference:", #"^(Order reference: .+)$"#, required: false)?[1]
  }
}

private func avivaSecurity(
  _ trade: AvivaTrade, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let matches = (context.existingSecurities + result.securities).filter { security in
    if let isin = trade.isin {
      return security.isin == isin || security.wkn == trade.sedol || security.ticker == trade.ticker
        || (security.name == trade.name && security.isin == nil && security.wkn == nil
          && security.ticker == nil)
    }
    return security.name == trade.name
  }
  let active = matches.filter { $0.retired != true }
  let candidates = active.isEmpty ? matches : active
  guard candidates.count <= 1 else {
    throw PortfolioIOError.invalid("Aviva: Wertpapier ist nicht eindeutig zugeordnet")
  }
  if let existing = candidates.first {
    guard existing.currency == "GBP",
      trade.isin == nil || existing.isin == nil || existing.isin == trade.isin,
      trade.sedol == nil || existing.wkn == nil || existing.wkn == trade.sedol,
      trade.ticker == nil || existing.ticker == nil || existing.ticker == trade.ticker
    else {
      throw PortfolioIOError.invalid(
        "Aviva: Währung oder Kennung widerspricht dem vorhandenen Wertpapier")
    }
    return existing
  }
  // PP uses the seven-character British SEDOL in the WKN field.
  let security = Security(
    id: UUID().uuidString.lowercased(), name: trade.name, currency: "GBP", isin: trade.isin,
    wkn: trade.sedol, ticker: trade.ticker, feed: "MANUAL")
  result.securities.append(security)
  return security
}
