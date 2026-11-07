import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on SunrisePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let sunriseSource = "Sunrise Securities GmbH"
private let sunriseTradeTitle = #"^(?:.+ )?Fondsabrechnung$"#
private let sunriseDividendTitle = #"^(?:.+ )?Ausschüttungsanzeige$"#
private let sunriseDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let sunriseNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#

func isSunriseDocument(_ raw: String, tradeOnly: Bool = false) -> Bool {
  let rows = SunriseRows(raw)
  return rows.has(#"Sunrise Securities GmbH|\binfo@(?:meetsunrise\.com|sunrise\.app)\b"#)
    && (rows.has(sunriseTradeTitle) || (!tradeOnly && rows.has(sunriseDividendTitle)))
}

func parseSunrisePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: sunriseSource)
  do {
    let rows = SunriseRows(raw)
    let trade = rows.has(sunriseTradeTitle)
    let dividend = rows.has(sunriseDividendTitle)
    guard trade != dividend, !rows.has(#"^(?:Storno|Stornierung|Annullierung)(?: |:|$)"#) else {
      throw PortfolioIOError.invalid(
        "Sunrise: Abrechnungstyp ist mehrdeutig oder nicht unterstützt")
    }
    if trade {
      try sunriseTrade(rows, context: context, preview: &preview)
    } else {
      try sunriseDividend(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: sunriseSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct SunriseRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    guard let item = try optional(pattern, label) else {
      throw PortfolioIOError.invalid("Sunrise: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("Sunrise: \(label) ist mehrdeutig")
    }
    return items.first
  }
}

private func sunriseAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private func sunriseSecurity(
  name: String, isin: String, context: ImportContext, preview: inout ImportPreview
) throws -> Security {
  let security = try importSecurity(&preview, context, name: name, isin: isin, currency: "EUR")
  guard security.currency == "EUR", security.isin == nil || security.isin == isin else {
    throw PortfolioIOError.invalid("Sunrise: ISIN oder Währung widerspricht dem Bestand")
  }
  return security
}

private func sunriseTrade(
  _ rows: SunriseRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(sunriseTradeTitle, "Fondsabrechnung")
  let quote = try rows.one(
    #"^Kauf (.+) (\#(sunriseNumber)) € (\#(sunriseNumber)) € (\#(sunriseNumber))$"#,
    "Fondsposition")
  let id = try rows.one(
    #"^([A-Z]{2}[A-Z0-9]{9}[0-9]) (\#(sunriseDay))(?: (\#(sunriseNumber)))?$"#,
    "ISIN und Preisdatum")
  guard let position = rows.lines.firstIndex(of: quote[0]), position + 1 < rows.lines.count,
    rows.lines[position + 1] == id[0]
  else {
    throw PortfolioIOError.invalid("Sunrise: ISIN steht nicht bei der abgerechneten Fondsposition")
  }

  let printed = try rows.optional(
    #"^Abrechnungsbetrag: (\#(sunriseNumber)) €$"#, "Abrechnungsbetrag")
  let standalone = try rows.optional(
    #"^(\#(sunriseNumber)) €$"#, "Abrechnungsbetrag im Preisblock")
  guard let settlement = printed ?? standalone, printed == nil || standalone == nil,
    printed != nil || id[3].isEmpty
  else {
    throw PortfolioIOError.invalid("Sunrise: Abrechnungsbetrag ist nicht eindeutig zugeordnet")
  }
  let amount = try sunriseAmount(settlement[1])
  let shares = try sunriseAmount(quote[4], precision: 8)
  let price = try sunriseAmount(quote[3], precision: 8)
  guard amount > 0, shares > 0, price > 0, try amount == sunriseAmount(quote[2]) else {
    throw PortfolioIOError.invalid(
      "Sunrise: Fondsposition und Abrechnungsbetrag widersprechen sich")
  }

  let labelled = try rows.optional(#"^Auftrags-Nummer: ([0-9]+)$"#, "Auftragsnummer")
  let bare = try rows.optional(#"^([0-9]{20,})$"#, "Auftragsnummer im Preisblock")
  guard labelled == nil || bare == nil else {
    throw PortfolioIOError.invalid("Sunrise: Auftragsnummer ist mehrdeutig")
  }
  let note = (labelled ?? bare).map { "Auftrags-Nummer: " + $0[1] }
  let tax = try rows.optional(
    #"^abgeführte Kapitalertragsteuer: (\#(sunriseNumber)) €$"#, "Kapitalertragsteuer")
  let charge = try tax.map { try sunriseAmount($0[1]) }
  guard charge.map({ $0 <= amount }) ?? true else {
    throw PortfolioIOError.invalid("Sunrise: Kapitalertragsteuer übersteigt den Abrechnungsbetrag")
  }
  let units =
    charge.map {
      [TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR")]
    } ?? []
  let security = try sunriseSecurity(
    name: quote[1], isin: id[1], context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "BUY", date: importDate(id[2]), amount: decimalString(amount),
    currency: "EUR", shares: decimalString(shares), securityID: security.id, units: units,
    note: note)
}

private func sunriseDividend(
  _ rows: SunriseRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(sunriseDividendTitle, "Ausschüttungsanzeige")
  let name = try rows.one(#"^Fondsname: (.+)$"#, "Fondsname")[1]
  let id = try rows.one(
    #"^WKN ?/ ?ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9]) Datum des Ertrags: (\#(sunriseDay))$"#,
    "ISIN und Ertragsdatum")
  let perShare = try sunriseAmount(
    rows.one(#"^Ausschüttung je Anteil: (\#(sunriseNumber))$"#, "Ertrag je Anteil")[1])
  let gross = try sunriseAmount(
    rows.one(#"^Ausschüttung gesamt: (\#(sunriseNumber))$"#, "Ausschüttungsbetrag")[1])
  let net = try sunriseAmount(
    rows.one(#"^Zur Auszahlung kommender Betrag: (\#(sunriseNumber))$"#, "Auszahlungsbetrag")[1])
  let tax = try sunriseAmount(
    rows.one(
      #"^Kapitalertragsteuer \(KESt\) gesamt: (\#(sunriseNumber))$"#, "Kapitalertragsteuer")[1])
  guard perShare > 0, gross > 0, net + tax == gross else {
    throw PortfolioIOError.invalid(
      "Sunrise: Stückertrag, Steuer oder Auszahlungsbetrag ist widersprüchlich")
  }
  let date = try importDate(id[2])
  let shares = decimalString(rounded(gross / perShare, scale: 8))
  let note = try rows.optional(#"\b(Turnus: .+)$"#, "Turnus")?[1]
  let security = try sunriseSecurity(name: name, isin: id[1], context: context, preview: &preview)
  let units =
    net == 0 ? [] : [TransactionUnit(type: "TAX", amount: decimalString(tax), currency: "EUR")]
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: date, amount: decimalString(net == 0 ? gross : net),
    currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
  if net == 0 {
    try appendImportTransaction(
      &preview, context, type: "TAXES", date: date, amount: decimalString(tax), currency: "EUR",
      shares: shares, securityID: security.id)
  } else {
    preview.skippedItems = [
      ImportSkippedItem(
        reason: "Buchung wird nicht unterstützt bzw. benötigt.", date: date, amount: "0",
        currency: "EUR", shares: shares, isin: id[1])
    ]
  }
}
