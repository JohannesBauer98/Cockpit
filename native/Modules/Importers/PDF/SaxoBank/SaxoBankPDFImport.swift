import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on SaxoBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let saxoDatePattern = #"[0-9]{2}-[A-Za-zÄÖÜäöüéû]{3,4}-[0-9]{4}"#
let saxoNumber = #"[0-9][0-9.,'’]*"#
let saxoAmount = #"-?\#(saxoNumber)"#
private let saxoTradeTitle = #"^Trade details, [A-Z]{3}$"#
private let saxoDividendTitle = #"^Corporate Action Detail Report$"#
private let saxoInterestTitle = #"^Cash Amount Detail Report$"#
private let saxoTransferTitle = #"^Cash Transfer Detail Report$"#
private let saxoAccountTitle = #"^Kontoauszugsbericht$"#
private let saxoSource = "Saxo Bank"

func isSaxoBankDocument(_ raw: String) -> Bool {
  let rows = SaxoRows(raw)
  return rows.has(#"\bSaxo Bank\b"#)
    && [saxoTradeTitle, saxoDividendTitle, saxoInterestTitle, saxoTransferTitle, saxoAccountTitle]
      .contains(where: rows.has)
}

func parseSaxoBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: saxoSource)
  do {
    let rows = SaxoRows(raw)
    let layouts = [
      saxoTradeTitle, saxoDividendTitle, saxoInterestTitle, saxoTransferTitle, saxoAccountTitle,
    ]
    .filter(rows.has)
    guard layouts.count == 1, let layout = layouts.first else {
      throw PortfolioIOError.invalid("Saxo Bank: Berichtstyp fehlt oder ist mehrdeutig")
    }
    switch layout {
    case saxoTradeTitle: try saxoTrade(rows, context: context, preview: &preview)
    case saxoDividendTitle: try saxoDividend(rows, context: context, preview: &preview)
    case saxoInterestTitle: try saxoInterest(rows, context: context, preview: &preview)
    case saxoTransferTitle: try saxoTransfer(rows, context: context, preview: &preview)
    default: try saxoAccount(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: saxoSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct SaxoRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    let found = matches(pattern)
    guard found.count == 1 else {
      throw PortfolioIOError.invalid("Saxo Bank: \(label) fehlt oder ist mehrdeutig")
    }
    return found[0]
  }

  func currency() throws -> String {
    let currencies = Set(matches(#"(?:Währung|Currency) ?: ([A-Z]{3})(?: |$)"#).map { $0[1] })
    guard currencies.count == 1, let currency = currencies.first else {
      throw PortfolioIOError.invalid("Saxo Bank: Kontowährung fehlt oder ist mehrdeutig")
    }
    return currency
  }
}

func saxoValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  let value = raw.replacingOccurrences(of: "’", with: "'")
  let dots = value.filter { $0 == "." }.count
  let commas = value.filter { $0 == "," }.count
  let german: Bool
  if value.contains("'") {
    german = false
  } else if let dot = value.lastIndex(of: "."), let comma = value.lastIndex(of: ",") {
    german = dot < comma
  } else {
    german = dots > 1 || commas == 1
  }
  return decimalValue(try importNumber(value, locale: german ? "de" : "en", precision: precision))
}

func saxoDate(_ raw: String, time: String? = nil) throws -> String {
  let months: [String: String] = [
    "jan": "01", "feb": "02", "mar": "03", "mär": "03", "mrz": "03", "apr": "04",
    "may": "05", "mai": "05", "jun": "06", "jul": "07", "aug": "08", "sep": "09",
    "sept": "09", "oct": "10", "okt": "10", "nov": "11", "dec": "12", "dez": "12",
  ]
  let fields = raw.split(separator: "-")
  guard fields.count == 3, let month = months[fields[1].lowercased()] else {
    throw PortfolioIOError.invalid("Saxo Bank: unbekanntes Datum")
  }
  return try importDate("\(fields[0]).\(month).\(fields[2])" + (time.map { " " + $0 } ?? ""))
}

private func saxoSecurity(
  _ rows: SaxoRows, name: String, isin: String, currency: String, bond: Bool = false,
  context: ImportContext, preview: inout ImportPreview
) throws -> Security {
  let symbol = try rows.one(
    #"^Symbol (?:Symbol )?([A-Z0-9._/-]+)(?::[A-Za-z0-9]+)?(?: |$)"#, "Symbol")[1]
  let ticker: String? = bond ? nil : symbol
  let security = try importSecurity(
    &preview, context, name: name, isin: isin, ticker: ticker, currency: currency)
  guard security.currency == currency, security.isin == nil || security.isin == isin,
    ticker == nil || security.ticker == nil || security.ticker == ticker
  else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Wertpapierkennung oder Währung widerspricht dem Bestand")
  }
  return security
}

private func saxoTrade(
  _ rows: SaxoRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let identityPattern =
    #"^Instrument(?: (.*?))? (?:Handelszeit|Trade time) (\#(saxoDatePattern)) ([0-9]{2}:[0-9]{2}:[0-9]{2})$"#
  let index = rows.lines.indices.filter { regexFirst(rows.lines[$0], identityPattern) != nil }
  let title = try rows.one(identityPattern, "Handel und Handelszeit")
  let currency = try rows.currency()
  let isin = try rows.one(
    #"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9]) (?:Value Date|Valuta) (\#(saxoDatePattern))$"#, "ISIN")
  let quoted = try rows.one(
    #"^.*(?:Gehandelter Wert|Traded Value) (\#(saxoAmount)) ([A-Z]{3})$"#, "Kurswert")
  let quote = try saxoValue(quoted[1])
  let quantity = try rows.one(
    #"^(?:.* )?(?:Quantity|Menge) (\#(saxoAmount))$"#, "Handelsmenge")
  let nominal = try saxoValue(quantity[1], precision: 8)
  let bought = nominal > 0
  let directions = rows.matches(#"^(?:B/S|K/V) (Buy|Kauf|Sell|Verkauf)(?: |$)"#)
  let bond = rows.has(#"^Bond Traded Value$"#)
  let date = try saxoDate(title[2], time: title[3])
  guard nominal != 0, (quote < 0) == bought,
    directions.allSatisfy({ (["Buy", "Kauf"].contains($0[1])) == bought })
  else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Kurswert oder Menge widerspricht der Handelsrichtung")
  }

  let positionName: String
  if !title[1].isEmpty {
    positionName = title[1].replacingOccurrences(
      of: #", [A-Z]{3}$"#, with: "", options: .regularExpression)
  } else if let position = index.first, position >= 2, position + 2 < rows.lines.count,
    rows.lines[position - 2] == "ETF", rows.lines[position + 1].hasSuffix("ETF"),
    rows.lines[position + 2].hasPrefix("ISIN ")
  {
    positionName = rows.lines[position - 1] + " " + rows.lines[position + 1]
  } else {
    throw PortfolioIOError.invalid("Saxo Bank: Name der Wertpapierposition fehlt")
  }
  let details = try saxoTradeDetails(
    rows, traded: quote, securityCurrency: quoted[2], currency: currency, bought: bought, bond: bond
  )
  let order = try rows.one(#"(Order[- ]ID [0-9]+)$"#, "Order-ID")[1]
  let trade = try rows.one(#"(Trade[- ]ID [0-9]+)$"#, "Trade-ID")[1]
  let note = ([order, trade] + [details.bondNote].compactMap { $0 }).joined(separator: " | ")
  if let refund = details.feeRefund {
    let price = try rows.one(#"^.*(?:Preis|Price) (\#(saxoNumber)) ([A-Z]{3})$"#, "Sale execution price")
    guard refund.date.prefix(10) == date.prefix(10), price[2] == quoted[2],
      rounded(abs(nominal) * (try saxoValue(price[1], precision: 10))) == abs(quote) else {
      throw PortfolioIOError.invalid("Saxo Bank: the commission credit sale has a contradictory date, quantity, price or gross value.")
    }
  }
  let security = try saxoSecurity(
    rows, name: positionName, isin: isin[1], currency: quoted[2], bond: bond, context: context,
    preview: &preview)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(details.cash),
    currency: currency, shares: decimalString(abs(nominal) / (bond ? 100 : 1)),
    securityID: security.id, units: details.units, note: note)
  if let refund = details.feeRefund {
    try appendImportTransaction(
      &preview, context, type: "FEES_REFUND", date: refund.date, amount: decimalString(refund.amount),
      currency: currency, shares: decimalString(abs(nominal)), securityID: security.id,
      note: note + " | Kundenprovisionsgutschrift " + refund.id)
    preview.atomicBookingGroups = [preview.transactions.map(\.id)]
    preview.warnings.append("The Saxo sale and its commission credit are imported together. The separate credit adds "
                            + decimalString(refund.amount) + " " + currency + " to the sale settlement.")
  }
}

private func saxoDividend(
  _ rows: SaxoRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let currency = try rows.currency()
  let event = try rows.one(
    #"^Event (?:Dividend reinvestment|Dividend|Cash dividend|Bardividende) (?:Eligible quantity|Geeignete Menge) (\#(saxoNumber))$"#,
    "Dividendenereignis")
  let description = try rows.one(
    #"^Description (.+) (?:Dividend per share|Dividende pro Aktie) \#(saxoNumber) ([A-Z]{3})$"#,
    "Wertpapier")
  let isin = try rows.one(#"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9]) "#, "ISIN")[1]
  let net = try rows.one(
    #"^(?:Net Amount|Nettobetrag) - - - - - (\#(saxoNumber)) (\#(saxoNumber)) (\#(saxoNumber))$"#,
    "Nettodividende")
  let amount = try saxoValue(net[3])
  let shares = try saxoValue(event[1], precision: 8)
  let itemPattern =
    #"^[0-9]+ \#(saxoDatePattern) \#(saxoDatePattern) (?:\#(saxoDatePattern)|-) (\#(saxoDatePattern)) (\#(saxoAmount)) (\#(saxoNumber)) (\#(saxoAmount))$"#
  var gross: [String]?
  var tax: [String]?
  for index in rows.lines.indices {
    guard let item = regexFirst(rows.lines[index], itemPattern), index + 1 < rows.lines.count else {
      continue
    }
    switch rows.lines[index + 1] {
    case "Cash Dividends" where gross == nil, "Bardividenden" where gross == nil: gross = item
    case "Withholding Tax" where tax == nil, "Quellensteuer" where tax == nil: tax = item
    default:
      throw PortfolioIOError.invalid("Saxo Bank: Dividendenbetrag oder Steuer ist mehrdeutig")
    }
  }
  guard let gross, shares > 0, amount > 0, description[2] == currency,
    try saxoValue(net[1]) == amount, try saxoValue(net[2], precision: 12) == 1,
    try saxoValue(gross[2]) == saxoValue(gross[4]), try saxoValue(gross[3], precision: 12) == 1
  else {
    throw PortfolioIOError.invalid("Saxo Bank: Dividendenbetrag oder Währung ist widersprüchlich")
  }
  let taxAmount =
    try tax.map { item -> Decimal in
      let value = try saxoValue(item[4])
      guard item[1] == gross[1], value < 0, try saxoValue(item[2]) == value,
        try saxoValue(item[3], precision: 12) == 1
      else { throw PortfolioIOError.invalid("Saxo Bank: Quellensteuer ist widersprüchlich") }
      return abs(value)
    } ?? .zero
  guard try saxoValue(gross[4]) - taxAmount == amount else {
    throw PortfolioIOError.invalid(
      "Saxo Bank: Bruttodividende und Quellensteuer stimmen nicht mit dem Netto überein")
  }
  let units =
    taxAmount > 0
    ? [TransactionUnit(type: "TAX", amount: decimalString(taxAmount), currency: currency)] : []
  let note = try rows.one(#"(Event Id [0-9]+)$"#, "Ereignisreferenz")[1]
  let security = try saxoSecurity(
    rows, name: description[1], isin: isin, currency: currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: saxoDate(gross[1]), amount: decimalString(amount),
    currency: currency, shares: decimalString(shares), securityID: security.id, units: units,
    note: note)
}
