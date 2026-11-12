import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on DegiroPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let degiroTradeTitle =
  #"^[\t \uFEFF]*(?:Transaktions.bersicht|Transacciones|Transacties|Transactions|Transakcje|Operazioni|Transakce|Transa..es)(?: |$)"#
private let degiroStatementTitle =
  #"^[\t \uFEFF]*(?:Kontoauszug|Account statement|Rekeningoverzicht|Estratto conto|Estado de cuenta|Přehled účtu|Prehled uctu)(?: |$)"#

func isDegiroDocument(_ raw: String) -> Bool {
  let issuer = regexFirst(
    raw,
    #"(?i)(?:\bwww\.degiro\.[a-z]{2,4}\b|\bDEGIRO B\.V\.(?=\s|$|[.,])|\bflatex\s*DEGIRO Bank Dutch Branch\b)"#)
  let kind =
    degiroFirst(raw, degiroTradeTitle) ?? degiroFirst(raw, degiroStatementTitle)
    ?? degiroFirst(raw, #"^[\t \uFEFF]*Dividend note "#)
  return issuer != nil && kind != nil
}

func parseDegiroPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: "DEGIRO")
  do {
    let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\u{feff}", with: "")
      .replacingOccurrences(of: "\u{00a0}", with: " ")
      .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
      throw degiroInvalid("Eine ausgelesene Belegzeile ist zu lang.")
    }
    let text = lines.joined(separator: "\n")
    guard isDegiroDocument(text) else { throw degiroInvalid("Absender oder Belegtyp fehlt.") }
    if degiroFirst(text, degiroTradeTitle) != nil {
      try appendDegiroTrades(text, context: context, result: &result)
    } else if degiroFirst(text, #"^Dividend note "#) != nil {
      try appendDegiroDividendNote(text, context: context, result: &result)
    } else {
      try appendDegiroStatement(text, context: context, result: &result)
    }
    guard !result.transactions.isEmpty else { throw degiroInvalid("Keine belegte Buchung.") }
  } catch {
    result.transactions = []
    result.securities = []
    result.warnings = []
    result.errors.append(error.localizedDescription)
  }
  return result
}

let degiroDay = #"[0-9]{2}-[0-9]{2}-[0-9]{4}"#
let degiroISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#

func degiroInvalid(_ message: String) -> PortfolioIOError { .invalid("DEGIRO: " + message) }

func degiroFirst(_ text: String, _ pattern: String) -> [String]? {
  regexFirst(text, pattern, options: .anchorsMatchLines)
}
func degiroMatches(_ text: String, _ pattern: String) -> [[String]] {
  regexMatches(text, pattern, options: .anchorsMatchLines)
}
func degiroOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let matches = degiroMatches(text, pattern)
  guard matches.count == 1 else { throw degiroInvalid("\(label) fehlt oder ist mehrdeutig.") }
  return matches[0]
}

func degiroDate(_ printed: String, time: String? = nil) throws -> String {
  let date: String
  if let parts = regexFirst(printed, #"^([0-9]{2})-([0-9]{2})-([0-9]{4})$"#) {
    date = parts[3] + "-" + parts[2] + "-" + parts[1]
  } else {
    date = printed
  }
  return try importDate(date + (time.map { " " + $0 } ?? ""))
}

func degiroLocale(_ printed: String) -> String {
  let comma = printed.lastIndex(of: ",")
  let dot = printed.lastIndex(of: ".")
  if let comma, let dot { return comma > dot ? "de" : "en" }
  if printed.contains("'") || printed.contains("’") { return "en" }
  if let dot { return printed.firstIndex(of: ".") == dot ? "en" : "de" }
  if let comma, printed.firstIndex(of: ",") != comma { return "en" }
  return "de"
}

func degiroNumber(_ printed: String, locale: String? = nil) throws -> Decimal {
  let normalized = printed.replacingOccurrences(of: "’", with: "'")
  return decimalValue(
    try importNumber(normalized, locale: locale ?? degiroLocale(normalized), precision: 12))
}

func degiroRateInverse(_ rate: Decimal) throws -> Decimal {
  guard rate > 0 else { throw degiroInvalid("Wechselkurs muss positiv sein.") }
  let reciprocal = 1 / rate
  let floor = rounded(reciprocal, scale: 10, mode: .down)
  let half = Decimal(string: "0.00000000005")!
  return reciprocal - floor > half ? floor + half * 2 : floor
}

func degiroSecurity(
  _ result: inout ImportPreview, _ context: ImportContext,
  name: String, isin: String, currency: String
) throws -> Security {
  let security = try importSecurity(&result, context, name: name, isin: isin, currency: currency)
  guard security.currency == currency else {
    throw degiroInvalid("Wertpapierwährung widerspricht der Abrechnung.")
  }
  return security
}

private func appendDegiroDividendNote(
  _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
  let name = try degiroOne(text, #"^Security name: (.+)$"#, "Wertpapiername")[1]
  let isin = try degiroOne(text, "^Security ISIN: (\(degiroISIN))$", "ISIN")[1]
  let day = try degiroOne(
    text, #"^Dividend date \(Pay date\): ([0-9]{4}-[0-9]{2}-[0-9]{2})$"#, "Zahlungstag")[1]
  let ex = degiroFirst(text, #"^Ex date: ([0-9]{4}-[0-9]{2}-[0-9]{2})$"#)?[1]
  let row = try degiroOne(
    text,
    #"^Number of shares .*\n([0-9.,]+) ([0-9.,]+) ([0-9.,]+) -([0-9.,]+) ([0-9.,]+) ([A-Z]{3})$"#,
    "Dividendendaten")
  let shares = try degiroNumber(row[1])
  let gross = try degiroNumber(row[3])
  let tax = try degiroNumber(row[4])
  let net = try degiroNumber(row[5])
  guard shares > 0, net >= 0, gross - tax == net,
    rounded(try degiroNumber(row[2]) * shares) == gross
  else { throw degiroInvalid("Dividendenbrutto, Steuern und Netto widersprechen sich.") }
  let security = try degiroSecurity(&result, context, name: name, isin: isin, currency: row[6])
  let unit = TransactionUnit(type: "TAX", amount: decimalString(tax), currency: row[6])
  try appendImportTransaction(
    &result, context, type: "DIVIDENDS", date: try degiroDate(day), amount: decimalString(net),
    currency: row[6], shares: decimalString(shares), securityID: security.id, units: [unit])
  result.transactions[result.transactions.count - 1].exDate = try ex.map { try degiroDate($0) }
}
