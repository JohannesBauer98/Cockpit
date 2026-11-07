import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: UnicreditPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let unicreditSource = "UniCredit"
private let unicreditIssuer =
  #"(?mi)\bUniCredit Bank (?:Austria AG|AG|GmbH)\b|\bDE\h+129\h+273\h+380\b"#
private let unicreditTradeHeader = #"^W e r t p a p i e r - A b r e c h n u n g (K a u f|V e r k a u f)(?: .*)?$"#
private let unicreditIncomeHeader = #"^(Wertpapiermitteilung - Ertragszahlung|Booking text Wertpapier-Kuponabrechnung)(?: .*)?$"#
private let unicreditTaxHeader = #"^S t e u e r - I n f o r m a t i o n s b e l e g(?: .*)?$"#
let unicreditDay = #"\d{2}\.\d{2}\.\d{4}"#
let unicreditNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
let unicreditMoney = "([A-Z]{3}) (\(unicreditNumber))"
let unicreditWKN = #"([A-Z0-9]{6})"#
let unicreditISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#

func isUnicreditDocument(_ raw: String) -> Bool {
  guard regexFirst(raw, unicreditIssuer) != nil else { return false }
  return raw.components(separatedBy: .newlines).contains { line in
    let normalized = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return regexFirst(normalized, unicreditTradeHeader) != nil
      || regexFirst(normalized, unicreditIncomeHeader) != nil || regexFirst(normalized, unicreditTaxHeader) != nil
  }
}

func parseUnicreditPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: unicreditSource)
  do {
    let rawLines = raw.replacingOccurrences(of: "\r\n", with: "\n").precomposedStringWithCanonicalMapping
      .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
    let lines = rawLines.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let text = lines.joined(separator: "\n")
    guard regexFirst(text, unicreditIssuer) != nil else { throw unicreditError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw unicreditError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let trade = regexMatches(text, unicreditTradeHeader, options: .anchorsMatchLines)
    let income = regexMatches(text, unicreditIncomeHeader, options: .anchorsMatchLines)
    let tax = regexMatches(text, unicreditTaxHeader, options: .anchorsMatchLines)
    if trade.count == 1, income.isEmpty, tax.isEmpty {
      try appendUnicreditTrade(rawLines, normalized: lines, buy: trade[0][1] == "K a u f",
                               context: context, preview: &preview)
    } else if income.count == 1, trade.isEmpty, tax.isEmpty {
      try appendUnicreditIncome(text, austrian: income[0][1].hasPrefix("Booking text"),
                                context: context, preview: &preview)
    } else if tax.count == 1, trade.isEmpty, income.isEmpty,
              regexFirst(text, #"(?m)^Vorabpauschale für \d{4}$"#) != nil {
      try appendUnicreditAdvanceTax(text, context: context, preview: &preview)
    } else {
      throw unicreditError("Unbekannte oder mehrdeutige Belegart.")
    }
  } catch {
    preview = ImportPreview(source: unicreditSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

func unicreditError(_ reason: String) -> PortfolioIOError { .invalid("UniCredit: \(reason)") }

func unicreditOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw unicreditError("\(label) ist mehrdeutig.") }
  return rows.first
}

func unicreditMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let match = try unicreditOptional(text, pattern, label) else { throw unicreditError("\(label) fehlt.") }
  return match
}

func unicreditAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

func unicreditTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw unicreditError("Zielkonto für \(currency) fehlt.")
  }
  var result = context
  result.accountId = account
  result.accountCurrency = currency
  return result
}

private struct UnicreditTrade {
  let name: String
  let wkn: String
  let isin: String
  let shares: String
  let date: String
  let priceCurrency: String

  init(_ raw: [String], normalized: [String]) throws {
    let identifiers = normalized.indices.filter { normalized[$0].hasPrefix("Nennbetrag Wertpapierbezeichnung") }
    let executions = normalized.indices.filter { normalized[$0].hasPrefix("Zum Kurs von ") }
    guard identifiers.count == 1, executions.count == 1, identifiers[0] < executions[0] else {
      throw unicreditError("Wertpapierposition und Ausführung müssen eindeutig sein.")
    }
    let rows = raw[(identifiers[0] + 1)..<executions[0]].filter { !$0.isEmpty }
    let quantity: String
    if rows.count == 1 {
      let row = try unicreditMatch(rows[0],
        "^ST (\(unicreditNumber)) (.+) \(unicreditWKN)\\h{2,}(.+) \(unicreditISIN)$", "Wertpapierposition")
      quantity = row[1]
      name = row[2].trimmingCharacters(in: .whitespaces) + " " + row[4].trimmingCharacters(in: .whitespaces)
      wkn = row[3]
      isin = row[5]
    } else if rows.count == 3 {
      let first = try unicreditMatch(rows[0], "^(.+) \(unicreditWKN)$", "WKN und Wertpapiername")
      let second = try unicreditMatch(rows[1], "^ST (\(unicreditNumber))$", "Stückzahl")
      let third = try unicreditMatch(rows[2], "^(.+) \(unicreditISIN)$", "ISIN und Namenszusatz")
      quantity = second[1]
      name = first[1].trimmingCharacters(in: .whitespaces) + " " + third[1].trimmingCharacters(in: .whitespaces)
      wkn = first[2]
      isin = third[2]
    } else {
      throw unicreditError("Wertpapierposition hat ein unbekanntes Spaltenformat.")
    }
    shares = try importNumber(quantity, locale: "de")
    let executionLines = normalized[(executions[0] + 1)...].filter { !$0.isEmpty }.prefix(3)
    guard let first = executionLines.first else { throw unicreditError("Ausführungsdatum fehlt.") }
    let clock = #"(\d{2}\.\d{2}\.\d{2})"#
    if let modern = regexFirst(first, "^\(unicreditMoney) (\(unicreditDay)) \(clock)(?: .*)?$") {
      priceCurrency = modern[1]
      date = try importDate(modern[3] + " " + modern[4].replacingOccurrences(of: ".", with: ":"))
    } else if executionLines.count == 3,
              let day = regexFirst(first, "^(\(unicreditDay))$"),
              let amount = regexFirst(executionLines[executionLines.startIndex + 1], "^\(unicreditMoney)(?: .*)?$"),
              let time = regexFirst(executionLines[executionLines.startIndex + 2], "^\(clock)$") {
      priceCurrency = amount[1]
      date = try importDate(day[1] + " " + time[1].replacingOccurrences(of: ".", with: ":"))
    } else {
      throw unicreditError("Ausführungszeit hat ein unbekanntes Format.")
    }
  }
}

private func appendUnicreditTrade(_ raw: [String], normalized: [String], buy: Bool, context: ImportContext,
                                  preview: inout ImportPreview) throws {
  let position = try UnicreditTrade(raw, normalized: normalized)
  let text = normalized.joined(separator: "\n")
  let gross = try unicreditMatch(text, "^Kurswert \(unicreditMoney)$", "Kurswert")
  let net = try unicreditMatch(text, "^(Belastung|Gutschrift) \\(vor Steuern\\) \(unicreditMoney)$", "Zahlbetrag")
  let currency = net[2]
  guard position.priceCurrency == gross[1], net[1] == (buy ? "Belastung" : "Gutschrift") else {
    throw unicreditError("Abrechnungsrichtung oder Kurswährung widerspricht der Ausführung.")
  }
  let security = try importSecurity(&preview, context, name: position.name, isin: position.isin,
                                    wkn: position.wkn, currency: gross[1])
  var units = try unicreditUnits(text, currency: currency)
  let amount = try unicreditAmount(net[3])
  let displayedGross = try unicreditAmount(gross[2])
  let expectedGross = amount + (buy ? -unicreditCharges(units) : unicreditCharges(units))
  guard amount > 0, expectedGross > 0 else { throw unicreditError("Zahlbetrag oder Kurswert ist ungültig.") }
  if gross[1] != currency {
    let rate = try unicreditMatch(text, "^Umrechnungskurs (\(unicreditNumber)) ([A-Z]{3}) = (\(unicreditNumber)) ([A-Z]{3})$",
                                  "Umrechnungskurs")
    guard rate[2] == currency, rate[4] == gross[1] else { throw unicreditError("Währungspaar des Devisenkurses ist unklar.") }
    let base = try unicreditAmount(rate[1], precision: 12)
    let term = try unicreditAmount(rate[3], precision: 12)
    guard base > 0, term > 0 else { throw unicreditError("Devisenkurs ist ungültig.") }
    let quote = term / base
    let converted = rounded(displayedGross / quote)
    guard expectedGross == converted else { throw unicreditError("Kurswert, Umrechnung, Gebühren und Zahlbetrag widersprechen sich.") }
    if security.currency != currency {
      guard security.currency == gross[1] else { throw unicreditError("Devisenkurs passt nicht zur Wertpapierwährung.") }
      let reciprocal = 1 / quote
      let lower = rounded(reciprocal, scale: 10, mode: .down)
      let inverse = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
      units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(converted), currency: currency,
        forexAmount: decimalString(displayedGross), forexCurrency: gross[1], exchangeRate: decimalString(inverse)), at: 0)
    }
  } else {
    guard expectedGross == displayedGross else { throw unicreditError("Kurswert, Gebühren und Zahlbetrag widersprechen sich.") }
  }
  let note = try unicreditOptional(text, "^Umsatzreferenz: (.+)$", "Umsatzreferenz")
  try appendImportTransaction(&preview, unicreditTarget(context, currency), type: buy ? "BUY" : "SELL",
    date: position.date, amount: decimalString(amount), currency: currency, shares: position.shares,
    securityID: security.id, units: units, note: note.map { "Ref.-Nr.: " + $0[1] })
}
