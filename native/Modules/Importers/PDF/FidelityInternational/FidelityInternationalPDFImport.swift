import ImportKit
// SPDX-License-Identifier: EPL-1.0
// USD trade confirmations based on FidelityInternationalPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let fidelityReferenceHeader =
  "REFERENCE NO. TYPE REG.REP. TRADE DATE SETTLEMENT DATE CUSIP NO. ORDER NO."
private let fidelityShortDay = #"[0-9]{2}-[0-9]{2}-[0-9]{2}"#
private let fidelityLongDay = #"[A-Z]{3}/[0-9]{2}/[0-9]{4}"#
private let fidelityNumber = #"[0-9.,]+"#
private let fidelityCUSIP = #"[A-Z0-9]{9}"#
private let fidelityTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let fidelityISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let fidelityRef = #"[A-Za-z0-9]+-[A-Za-z0-9]+"#

func isFidelityInternationalDocument(_ raw: String) -> Bool {
  (raw.contains("FIDELITY BROKERAGE SERVICES LLC") && raw.contains("Transaction Confirmation"))
    || (raw.range(of: "Fidelity Stock Plan Services", options: .caseInsensitive) != nil
      && raw.contains("PARTICIPANT NO."))
}

func parseFidelityInternationalPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "Fidelity International Ltd."
  var result = ImportPreview(source: source)
  do {
    guard isFidelityInternationalDocument(raw) else {
      throw PortfolioIOError.invalid("Fidelity: Absender oder bestätigtes Handelslayout fehlt")
    }
    let lines = raw.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter {
        !$0.isEmpty
      }
    let stockPlans = lines.indices.filter { lines[$0] == "PARTICIPANT NO." }
    let confirmations = lines.indices.filter { lines[$0] == fidelityReferenceHeader }
    guard stockPlans.isEmpty != confirmations.isEmpty else {
      throw PortfolioIOError.invalid("Fidelity: Handelslayout fehlt oder ist mehrdeutig")
    }
    let starts = stockPlans.isEmpty ? confirmations : stockPlans
    for (offset, start) in starts.enumerated() {
      try Task.checkCancellation()
      let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
      let block = lines[(start + 1)..<end]
      let trade = try stockPlans.isEmpty ? fidelityConfirmation(block) : fidelityStockPlan(block)
      let security = try resolveFidelitySecurity(trade, context: context, result: &result)
      try appendImportTransaction(
        &result, context, type: trade.bought ? "BUY" : "SELL", date: trade.date,
        amount: decimalString(trade.net), currency: "USD", shares: trade.shares,
        securityID: security.id, units: trade.fees, note: trade.note)
    }
    return result
  } catch {
    var failed = ImportPreview(source: source)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct FidelityTrade {
  let bought: Bool
  let date: String
  let shares: String
  let net: Decimal
  let name: String
  let cusip: String
  let ticker: String
  let isin: String?
  let note: String?
  let fees: [TransactionUnit]
}

private func fidelityMatches(_ lines: ArraySlice<String>, _ pattern: String) -> [[String]] {
  lines.compactMap { regexFirst($0, pattern) }
}

private func fidelityRow(_ lines: ArraySlice<String>, _ pattern: String, _ label: String) throws
  -> [String]
{
  let rows = fidelityMatches(lines, pattern)
  guard rows.count == 1 else {
    throw PortfolioIOError.invalid("Fidelity: \(label) fehlt oder ist mehrdeutig")
  }
  return rows[0]
}

private func fidelityDecimal(_ raw: String, precision: Int = 2) throws -> String {
  try importNumber(raw.hasPrefix(".") ? "0" + raw : raw, locale: "en", precision: precision)
}

private func fidelityTradeDay(_ raw: String) throws -> String {
  let parts = raw.split(separator: "/").map(String.init)
  if parts.count == 3 {
    let months = [
      "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
    ]
    if let index = months.firstIndex(of: parts[0]) {
      return try importDate(parts[2] + String(format: "-%02d-", index + 1) + parts[1])
    }
  } else {
    let parts = raw.split(separator: "-").map(String.init)
    if parts.count == 3 {
      return try importDate("20" + parts[2] + "-" + parts[0] + "-" + parts[1])
    }
  }
  throw PortfolioIOError.invalid("Fidelity: ungültiges US-Handelsdatum")
}

private func fidelityUnits(_ amounts: [[String]]) throws -> [TransactionUnit] {
  try amounts.map {
    TransactionUnit(type: "FEE", amount: try fidelityDecimal($0[1]), currency: "USD")
  }
}

private func fidelityNet(
  _ amount: String, shares: String, fees: [TransactionUnit], gross: String?, bought: Bool
) throws -> Decimal {
  let net = decimalValue(try fidelityDecimal(amount))
  guard decimalValue(shares) > 0, net > 0 else {
    throw PortfolioIOError.invalid("Fidelity: Buchungsbetrag und Stückzahl müssen positiv sein")
  }
  if let gross {
    let charge = fees.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let printed = decimalValue(try fidelityDecimal(gross))
    guard net == printed + (bought ? charge : -charge) else {
      throw PortfolioIOError.invalid(
        "Fidelity: Bruttobetrag, Gebühren und Nettobetrag widersprechen sich")
    }
  }
  return net
}

private func fidelityStockPlan(_ lines: ArraySlice<String>) throws -> FidelityTrade {
  let trade = try fidelityRow(
    lines, #"^YOU (PURCHASED|SOLD) (\#(fidelityNumber)) AT (\$?\#(fidelityNumber))(?: |$)"#,
    "Stock-Plan-Ausführung")
  let bought = trade[1] == "PURCHASED"
  guard !bought || trade[3].hasPrefix("$") else {
    throw PortfolioIOError.invalid("Fidelity: Stock-Plan-Kauf ohne USD-Kurs")
  }
  let tickerRows = lines.indices.filter { lines[$0].hasPrefix("SECURITY DESCRIPTION SYMBOL: ") }
  guard tickerRows.count == 1, let tickerRow = tickerRows.first, tickerRow + 1 < lines.endIndex,
    let security = regexFirst(
      lines[tickerRow], #"^SECURITY DESCRIPTION SYMBOL: (\#(fidelityTicker))(?: |$)"#)
  else {
    throw PortfolioIOError.invalid("Fidelity: Wertpapiersymbol oder Name fehlt")
  }
  let metadata = try fidelityRow(
    lines, #"^.+ (\#(fidelityShortDay)) (\#(fidelityShortDay)) [A-Za-z0-9]+ (\#(fidelityCUSIP))$"#,
    "Stock-Plan-Kennung")
  let heading =
    bought
    ? #"^.+ (\#(fidelityLongDay))\. PURCHASE INFORMATION$"#
    : #"^Sale Date: (\#(fidelityLongDay))$"#
  let date = try fidelityTradeDay(fidelityRow(lines, heading, "Ausführungsdatum")[1])
  let metadataDate = try fidelityTradeDay(metadata[1])
  let settlementDate = try fidelityTradeDay(metadata[2])
  guard date == metadataDate, settlementDate >= date else {
    throw PortfolioIOError.invalid("Fidelity: Datumsangaben widersprechen sich")
  }
  let charges = fidelityMatches(lines, #"^DETAILS: Total Fees \$(\#(fidelityNumber))$"#)
  guard charges.count <= 1 else {
    throw PortfolioIOError.invalid("Fidelity: mehrere Stock-Plan-Gebühren")
  }
  let fees = try fidelityUnits(charges)
  let total =
    bought
    ? #"^Accumulated Contributions\*? \$(\#(fidelityNumber))$"#
    : #"^Net Cash Proceeds[^ ]* -\$(\#(fidelityNumber))$"#
  let gross =
    bought
    ? nil
    : try fidelityRow(
      lines,
      #"^SECURITY DESCRIPTION SYMBOL: \#(fidelityTicker) Sale Proceeds \$(\#(fidelityNumber))$"#,
      "Bruttoerlös")[1]
  let shares = try fidelityDecimal(trade[2], precision: 8)
  let net = try fidelityNet(
    fidelityRow(lines, total, "Nettobetrag")[1], shares: shares, fees: fees, gross: gross,
    bought: bought)
  let references = fidelityMatches(lines, #"^REF # (\#(fidelityRef))$"#)
  guard references.count <= 1 else {
    throw PortfolioIOError.invalid("Fidelity: mehrere Stock-Plan-Referenzen")
  }
  return FidelityTrade(
    bought: bought, date: date, shares: shares, net: net, name: lines[tickerRow + 1],
    cusip: metadata[3], ticker: security[1], isin: nil,
    note: references.first.map { "Ref. No. " + $0[1] }, fees: fees)
}

private func fidelityConfirmation(_ lines: ArraySlice<String>) throws -> FidelityTrade {
  let identity = try fidelityRow(
    lines,
    #"^(\#(fidelityRef)) .+ (\#(fidelityShortDay)) (\#(fidelityShortDay)) (\#(fidelityCUSIP)) (\#(fidelityRef))$"#,
    "Referenz, Handelsdatum oder CUSIP")
  let executions = lines.indices.filter { regexFirst(lines[$0], #"^You (?:Bought|Sold) "#) != nil }
  let tickerRows = lines.indices.filter { lines[$0].hasPrefix("Symbol:") }
  guard executions.count == 1, let execution = executions.first,
    tickerRows.count == 1, let tickerRow = tickerRows.first, tickerRow > execution + 1,
    tickerRow + 1 < lines.endIndex,
    let ticker = regexFirst(lines[tickerRow + 1], #"^(\#(fidelityTicker))(?: |$)"#),
    let trade = regexFirst(
      lines[execution], #"^You (Bought|Sold) (.+?) Principal Amount (\#(fidelityNumber))$"#),
    let sharesRow = regexFirst(lines[execution + 1], #"^(\#(fidelityNumber)) "#)
  else {
    throw PortfolioIOError.invalid("Fidelity: Ausführung, Stückzahl oder Wertpapiersymbol fehlt")
  }
  let detail = lines[execution..<tickerRow]
  let isins = detail.flatMap { regexMatches($0, #" ISIN #(\#(fidelityISIN))(?: |$)"#) }
  guard isins.count <= 1 else {
    throw PortfolioIOError.invalid("Fidelity: mehrere ISINs in einer Handelsposition")
  }
  let name = trade[2].replacingOccurrences(
    of: #" ISIN #\#(fidelityISIN)$"#, with: "", options: .regularExpression)
  let date = try fidelityTradeDay(identity[2])
  guard try fidelityTradeDay(identity[3]) >= date else {
    throw PortfolioIOError.invalid("Fidelity: Valuta liegt vor dem Handelstag")
  }
  let charges = fidelityMatches(detail, #"^.* Activity .+ (\#(fidelityNumber))$"#)
  guard charges.count <= 1 else {
    throw PortfolioIOError.invalid("Fidelity: mehrere Gebühren für dieselbe Ausführung")
  }
  let fees = try fidelityUnits(charges)
  let shares = try fidelityDecimal(sharesRow[1], precision: 8)
  let bought = trade[1] == "Bought"
  let net = try fidelityNet(
    fidelityRow(detail, #"^.* Settlement Amount (\#(fidelityNumber))$"#, "Valutabetrag")[1],
    shares: shares, fees: fees, gross: trade[3], bought: bought)
  return FidelityTrade(
    bought: bought, date: date, shares: shares, net: net, name: name,
    cusip: identity[4], ticker: ticker[1], isin: isins.first?[1],
    note: "Ref. No. " + identity[1] + " | Ord. No. " + identity[5], fees: fees)
}

private func resolveFidelitySecurity(
  _ trade: FidelityTrade, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let matches = (context.existingSecurities + result.securities).filter {
    $0.wkn == trade.cusip || $0.ticker == trade.ticker
      || (trade.isin != nil && $0.isin == trade.isin)
  }
  let active = matches.filter { $0.retired != true }
  let candidates = active.isEmpty ? matches : active
  guard candidates.count <= 1 else {
    throw PortfolioIOError.invalid("Fidelity: Wertpapierkennungen sind nicht eindeutig")
  }
  if let existing = candidates.first {
    guard existing.currency == "USD", existing.wkn == nil || existing.wkn == trade.cusip,
      existing.ticker == nil || existing.ticker == trade.ticker,
      trade.isin == nil || existing.isin == nil || existing.isin == trade.isin
    else {
      throw PortfolioIOError.invalid(
        "Fidelity: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return existing
  }
  // PP stores the nine-character US CUSIP identifier in the WKN field.
  let security = Security(
    id: UUID().uuidString.lowercased(), name: trade.name, currency: "USD", isin: trade.isin,
    wkn: trade.cusip, ticker: trade.ticker, feed: "MANUAL")
  result.securities.append(security)
  return security
}
