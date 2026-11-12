import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: TargobankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let targobankSource = "Targobank"
let targoDay = #"\d{2}\.\d{2}\.\d{4}"#
let targoNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
let targoMoney = "(\(targoNumber)) ([A-Z]{3})"
private let targoWKN = #"([A-Z0-9]{6})"#
private let targoISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#
let targoAttachmentNotice = "Targobank stellt die Steuerbehandlung separat bereit."
let targoUnmatchedTaxNotice = "Separate Targobank-Steuerbeilage."

private let targoIssuer = #"(?m)^TARGOBANK AG(?: & Co\. KGaA| - Postfach .*)?$"#
private let targoHeading = "^(Effektenabrechnung|Ertragsgutschrift|Dividendengutschrift)(?: (\\(Steuerbeilage\\) )?(\(targoDay)))?$"
private let targoStatus = "F I N A N Z S T A T U S"

func isTargobankDocument(_ raw: String) -> Bool {
  regexFirst(targoText(raw), targoIssuer) != nil
}

func parseTargobankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: targobankSource)
  do {
    let text = targoText(raw)
    guard regexFirst(text, targoIssuer) != nil else { throw targoError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw targoError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let lines = text.components(separatedBy: "\n")
    let headings = lines.indices.filter { regexFirst(lines[$0], targoHeading) != nil }
    if lines.contains(where: { $0.hasPrefix("Ausbuchung aus Ihrem Depot") }) {
      throw targoError("Die dokumentierte Ausbuchung ist im Original als nicht importierbar markiert.")
    } else if lines.contains(where: { $0.hasPrefix(targoStatus) }) {
      guard headings.isEmpty else { throw targoError("Finanzstatus und Abrechnung im selben Beleg.") }
      try appendTargobankCash(text, context: context, result: &result)
    } else {
      guard !headings.isEmpty else { throw targoError("Dieser Belegtyp wird nicht unterstützt.") }
      var primaries: [TargobankPrimary] = []
      var taxBlocks: [(String, String, Bool, Bool)] = []
      for (index, start) in headings.enumerated() {
        try Task.checkCancellation()
        let end = index + 1 < headings.count ? headings[index + 1] : lines.endIndex
        let block = lines[start..<end].joined(separator: "\n")
        let heading = try targoMatch(lines[start], targoHeading, "Abrechnungsart")
        let trade = heading[1] == "Effektenabrechnung"
        let legacy = heading[3].isEmpty
        let isTax = !heading[2].isEmpty || regexFirst(block, #"(?m)^Steuerbeilage Depot-Nr\."#) != nil
        if isTax {
          let preceding = lines[(index == 0 ? 0 : headings[index - 1] + 1)..<start].joined(separator: "\n")
          taxBlocks.append((block, preceding, trade, legacy))
        } else if trade {
          guard !legacy else { throw targoError("Abrechnungsdatum des Handels fehlt.") }
          primaries.append(try appendTargobankTrade(block, context: context, result: &result))
        } else {
          primaries.append(try appendTargobankDividend(block, legacy: legacy, context: context, result: &result))
        }
      }
      let attachments = try taxBlocks.map { text, preceding, trade, legacy in
        try appendTargobankTax(text, preceding: preceding, trade: trade, legacy: legacy, context: context, result: &result)
      }
      result.targobank = TargobankImportMetadata(primaries: primaries, attachments: attachments)
      if !primaries.isEmpty { result.warnings.append(targoAttachmentNotice) }
      if !attachments.isEmpty { result.warnings.append(targoUnmatchedTaxNotice) }
      if !primaries.isEmpty && !attachments.isEmpty {
        result = try reconcileTargobankSingleFile(result)
      }
    }
    guard !result.transactions.isEmpty || !(result.skippedItems ?? []).isEmpty else {
      throw targoError("Keine Buchung erkannt.")
    }
  } catch {
    result = ImportPreview(source: targobankSource)
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func targoText(_ raw: String) -> String {
  raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { line in
    line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }.joined(separator: "\n")
}

func targoError(_ reason: String) -> PortfolioIOError { .invalid("Targobank: \(reason)") }

func targoMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let matches = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard matches.count == 1 else { throw targoError("\(label) muss eindeutig vorhanden sein.") }
  return matches[0]
}

func targoOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let matches = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard matches.count <= 1 else { throw targoError("\(label) ist mehrdeutig.") }
  return matches.first
}

func targoValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

func targoTarget(_ context: ImportContext, currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let id = context.currencyAccountIds[currency], !id.isEmpty else {
    throw targoError("Zielkonto für \(currency) fehlt.")
  }
  var target = context
  target.accountId = id
  target.accountCurrency = currency
  return target
}

struct TargoPosition {
  let name: String
  let wkn: String
  let isin: String
  let shares: String

  init(_ text: String, legacy: Bool = false) throws {
    if legacy {
      let row = try targoMatch(text, "^(.+) WKN ISIN$\\n\(targoWKN) \(targoISIN)$", "Wertpapier")
      name = row[1]; wkn = row[2]; isin = row[3]
    } else {
      let row = try targoMatch(text, "^Wertpapier (.+)$\\nWKN / ISIN \(targoWKN) / \(targoISIN)$",
                               "Wertpapier")
      name = row[1]; wkn = row[2]; isin = row[3]
    }
    let quantity = try targoMatch(text, "^St.ck (\(targoNumber))$", "Stückzahl")
    shares = try importNumber(quantity[1], locale: "de")
    guard decimalValue(shares) > 0 else { throw targoError("Stückzahl muss positiv sein.") }
  }

  func security(_ context: ImportContext, currency: String, in result: inout ImportPreview) throws -> Security {
    try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: currency)
  }
}

func targoTradeDate(_ text: String) throws -> String {
  let date = try targoMatch(text,
    "^Schlusstag(?: / Handelszeit)? (\(targoDay))(?: / (\\d{2}:\\d{2}:\\d{2}))?$", "Schlusstag")
  return try importDate(date[1] + (date[2].isEmpty ? "" : " " + date[2]))
}

private func appendTargobankTrade(_ text: String, context: ImportContext, result: inout ImportPreview) throws -> TargobankPrimary {
  let position = try TargoPosition(text)
  let direction = try targoMatch(text, "^(Transaktionstyp) (Kauf|Verkauf)$", "Transaktionstyp")[2]
  let price = try targoMatch(text, "^(?:Kurs|Preis vom) .+ ([A-Z]{3})$", "Kurswährung")[1]
  let gross = try targoMatch(text, "^Kurswert \(targoMoney)$", "Kurswert")
  let net = try targoMatch(text, "^Konto-Nr\\. .+ \(targoMoney)$", "Abrechnungsbetrag")
  let fee = try targoOptional(text, "^Provision \(targoMoney)$", "Provision")
  guard price == net[2], gross[2] == net[2], (fee?.last ?? net[2]) == net[2] else {
    throw targoError("Abweichende Handels- und Abrechnungswährung ohne Wechselkurs.")
  }
  let security = try position.security(context, currency: price, in: &result)
  let amount = try targoValue(net[1])
  let fees = try fee.map { try targoValue($0[1]) } ?? .zero
  let expected = try targoValue(gross[1]) + (direction == "Kauf" ? fees : -fees)
  guard expected == amount else { throw targoError("Kurswert, Provision und Abrechnungsbetrag widersprechen sich.") }
  let units = fee == nil ? [] : [TransactionUnit(type: "FEE", amount: decimalString(fees), currency: net[2])]
  let invoice = try targoMatch(text, "^Rechnungsnummer: (.+)$", "Rechnungsnummer")[1]
  let reference = try targoOptional(text, "^Referenznummer (.+)$", "Referenznummer")?[1]
  let note = "R.-Nr.: " + invoice + (reference.map { " | Ref.-Nr.: " + $0 } ?? "")
  let first = result.transactions.count
  try appendImportTransaction(&result, targoTarget(context, currency: net[2]), type: direction == "Kauf" ? "BUY" : "SELL",
    date: targoTradeDate(text), amount: decimalString(amount), currency: net[2], shares: position.shares,
    securityID: security.id, units: units, note: note)
  return TargobankPrimary(transactionID: result.transactions[first].id, isin: position.isin, wkn: position.wkn)
}

private func appendTargobankDividend(_ text: String, legacy: Bool, context: ImportContext,
                                    result: inout ImportPreview) throws -> TargobankPrimary {
  let position = try TargoPosition(text, legacy: legacy)
  let date: [String], exDate: [String], currency: String, printedGross: Decimal, amount: Decimal
  let fx: (foreign: Decimal, code: String, quote: String)?
  let withholding: Decimal?
  if legacy {
    let perShare = try targoMatch(text, "^(?:Aussch.ttung|Dividende) pro St.ck ([A-Z]{3}) \(targoNumber) Zahlbar (\(targoDay))$",
                                  "Zahlbarkeit und Währung")
    date = ["", perShare[2]]
    exDate = try targoMatch(text, "^Gesch.ftsjahr .* Ex-Tag (\(targoDay))$", "Ex-Tag")
    let gross = try targoMatch(text, "^([A-Z]{3}) ([A-Z]{3})$\\nBruttoertrag (\(targoNumber)) (\(targoNumber))$", "Bruttoertrag")
    currency = gross[2]
    let rate = try targoMatch(text, "^Umrechnungskurs ([A-Z]{3}) zu ([A-Z]{3}) (\(targoNumber))$", "Umrechnungskurs")
    guard perShare[1] == gross[1], rate[1] == gross[1], rate[2] == gross[2] else {
      throw targoError("Währungsspalten und Umrechnungskurs widersprechen sich.")
    }
    fx = (try targoValue(gross[3]), gross[1], rate[3])
    printedGross = try targoValue(gross[4])
    let net = try targoMatch(text, "^Gutschrift mit Wert \(targoDay) (\(targoNumber))$", "Gutschrift")
    amount = try targoValue(net[1])
    let tax = try targoOptional(text, "^\(targoNumber) % Ausl.ndische Quellensteuer \(targoNumber)- (\(targoNumber))-$",
                               "Quellensteuer")
    withholding = try tax.map { try targoValue($0[1]) }
  } else {
    date = try targoMatch(text, "^Zahlbar (\(targoDay))$", "Zahlbarkeit")
    exDate = try targoMatch(text, "^Ex-Tag (\(targoDay))$", "Ex-Tag")
    let perShare = try targoMatch(text, "^(?:Aussch.ttung|Dividende) pro St.ck \(targoMoney)$", "Dividende je Stück")
    let gross = try targoMatch(text, "^Bruttoertrag \(targoMoney)$", "Bruttoertrag")
    let rate = try targoOptional(text, "^Devisenkurs zur Handelsw.hrung ([A-Z]{3})/([A-Z]{3}) (\(targoNumber))$",
                                "Devisenkurs")
    let converted = try targoOptional(text, "^Bruttoertrag in ([A-Z]{3}) \(targoMoney)$", "Umgerechneter Ertrag")
    guard perShare[2] == gross[2], (rate == nil) == (converted == nil) else {
      throw targoError("Dividendenwährung und Umrechnung sind unvollständig.")
    }
    if let rate, let converted {
      currency = converted[1]
      guard rate[1] == gross[2], rate[2] == currency, converted[3] == currency else {
        throw targoError("Devisenkurs und Abrechnungswährung widersprechen sich.")
      }
      fx = (try targoValue(gross[1]), gross[2], rate[3])
      printedGross = try targoValue(converted[2])
    } else {
      currency = gross[2]
      fx = nil
      printedGross = try targoValue(gross[1])
    }
    let tax = try targoOptional(text, "^\(targoNumber) % Ausl.ndische Quellensteuer(?: \\(.*\\))? \(targoMoney)$",
                               "Quellensteuer")
    let net = try targoOptional(text, "^Konto-Nr\\. .+ \(targoMoney)$", "Gutschrift")
    guard (net?.last ?? currency) == currency, (tax?.last ?? currency) == currency else {
      throw targoError("Abweichende Währung von Dividende oder Quellensteuer.")
    }
    withholding = try tax.map { try targoValue($0[1]) }
    amount = try net.map { try targoValue($0[1]) } ?? printedGross
  }
  let security = try position.security(context, currency: fx?.code ?? currency, in: &result)
  guard amount + (withholding ?? .zero) == printedGross else {
    throw targoError("Dividende, Quellensteuer und Gutschrift widersprechen sich.")
  }
  var units: [TransactionUnit] = []
  if let fx, security.currency != currency {
    guard fx.code == security.currency else { throw targoError("Devisenkurs passt nicht zum Wertpapier.") }
    let quote = try targoValue(fx.quote, precision: 12)
    guard quote > 0, abs(rounded(fx.foreign / quote) - printedGross) <= Decimal(string: "0.01")! else {
      throw targoError("Bruttoertrag und Devisenkurs widersprechen sich.")
    }
    let inverse = 1 / quote
    let floor = rounded(inverse, scale: 10, mode: .down)
    let rate = inverse - floor == Decimal(string: "0.00000000005")! ? floor : rounded(inverse, scale: 10)
    units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(printedGross), currency: currency,
      forexAmount: decimalString(fx.foreign), forexCurrency: fx.code, exchangeRate: decimalString(rate)))
  }
  if let withholding {
    units.append(TransactionUnit(type: "TAX", amount: decimalString(withholding), currency: currency))
  }
  let invoice = try targoMatch(text, "^Rechnungsnummer: (.+)$", "Rechnungsnummer")[1]
  let index = result.transactions.count
  try appendImportTransaction(&result, targoTarget(context, currency: currency), type: "DIVIDENDS",
    date: importDate(date[1]), amount: decimalString(amount), currency: currency, shares: position.shares,
    securityID: security.id, units: units, note: "R.-Nr.: " + invoice)
  result.transactions[index].exDate = try importDate(exDate[1])
  return TargobankPrimary(transactionID: result.transactions[index].id, isin: position.isin, wkn: position.wkn)
}
