import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on ZuercherKantonalbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let zkbSource = "Zürcher Kantonalbank"
private let zkbTradeHeading =
  #"^(?:Storno: )?(?:Ihr (?:Kauf|Verkauf)|Abrechnung von Wertschriften)$"#
private let zkbDividendHeading = #"^(?:Storno: )?Ertragsabrechnung \(Eingang vorbehalten\)$"#
private let zkbDate = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let zkbNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let zkbIdentity = #"^Valor ([A-Z0-9]{5,9}) / ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#

func isZuercherKantonalbankDocument(_ raw: String) -> Bool {
  let rows = ZKBRows(raw)
  return rows.has(#"^(?:der )?Zürcher Kantonalbank$"#)
    && (rows.has(zkbTradeHeading) || rows.has(zkbDividendHeading))
}

func parseZuercherKantonalbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: zkbSource)
  do {
    let rows = ZKBRows(raw)
    let trade = rows.has(zkbTradeHeading)
    let dividend = rows.has(zkbDividendHeading)
    guard trade != dividend,
      !rows.has(#"^(?:Storno(?:buchung)?|Stornierung|Annullierung)(?: |:|$)"#)
    else {
      throw PortfolioIOError.invalid("ZKB: Dokumenttyp ist mehrdeutig oder nicht unterstützt")
    }
    if trade {
      try zkbTrade(rows, context: context, preview: &preview)
    } else {
      try zkbDividend(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: zkbSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct ZKBRows {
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
      throw PortfolioIOError.invalid("ZKB: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("ZKB: \(label) ist mehrdeutig")
    }
    return items.first
  }

  func following(_ pattern: String, _ label: String) throws -> String {
    let indices = lines.indices.filter { regexFirst(lines[$0], pattern) != nil }
    guard indices.count == 1, let index = indices.first, index + 1 < lines.count else {
      throw PortfolioIOError.invalid("ZKB: \(label) fehlt oder ist mehrdeutig")
    }
    return lines[index + 1]
  }
}

private func zkbValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct ZKBPosition {
  let name: String
  let valor: String
  let isin: String?
  let currency: String
  let shares: Decimal

  func register(context: ImportContext, preview: inout ImportPreview) throws -> Security {
    if isin == nil, valor.count != 6 {
      let candidates = context.existingSecurities.filter { $0.wkn == valor }
      let active = candidates.filter { $0.retired != true }
      let eligible = active.isEmpty ? candidates : active
      if let matched = eligible.first {
        guard eligible.count == 1, matched.currency == currency else {
          throw PortfolioIOError.invalid("ZKB: Valor oder Währung ist im Bestand nicht eindeutig")
        }
        return matched
      }
    }
    let index = preview.securities.count
    var security = try importSecurity(
      &preview, context, name: name, isin: isin, wkn: valor.count == 6 ? valor : nil,
      currency: currency)
    if preview.securities.count > index {
      security.wkn = valor
      preview.securities[index] = security
    }
    let sameISIN = isin != nil && security.isin == isin
    guard security.currency == currency, isin == nil || security.isin == nil || sameISIN,
      sameISIN || security.wkn == nil || security.wkn == valor
    else {
      throw PortfolioIOError.invalid("ZKB: Valor, ISIN oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

private struct ZKBCash {
  let debit: Bool
  let date: String
  let amount: Decimal

  init(_ rows: ZKBRows) throws {
    let fields = try rows.one(
      #"^Total zu Ihren (Lasten|Gunsten) Valuta (\#(zkbDate)) (\#(zkbNumber))$"#,
      "Nettobuchung")
    debit = fields[1] == "Lasten"
    date = try importDate(fields[2])
    amount = try zkbValue(fields[3])
  }
}

private struct ZKBRate {
  let rate: Decimal
  let currency: String

  init?(_ rows: ZKBRows, foreign: String) throws {
    // The tax information includes “Vom” after the net amount, regardless of currency.
    guard
      let values = try rows.optional(
        #"^zum Kurs von ([A-Z]{3})(?: ?/ ?| )([A-Z]{3}) (\#(zkbNumber)) ([A-Z]{3})$"#,
        "Abrechnungskurs")
    else { return nil }
    let rate = try zkbValue(values[3], precision: 12)
    guard rate > 0, values[1] == foreign, values[1] != values[2], values[2] == values[4] else {
      throw PortfolioIOError.invalid("ZKB: Abrechnungskurs oder Währungspaar ist widersprüchlich")
    }
    self.rate = rate
    currency = values[2]
  }
}

private func zkbTrade(
  _ rows: ZKBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let heading = try rows.one(zkbTradeHeading, "Handelsrichtung")
  let bought = heading[0] != "Ihr Verkauf"
  if heading[0] == "Abrechnung von Wertschriften", rows.has(#"^Zeichnungen$"#) {
    try zkbSubscription(rows, context: context, preview: &preview)
    return
  }
  let issue = heading[0] == "Abrechnung von Wertschriften"
  guard issue == rows.has(#"^Ausgabe$"#) else {
    throw PortfolioIOError.invalid("ZKB: Fondsbewegung ist nicht eindeutig")
  }
  let ids = try rows.one(zkbIdentity, "Valor und ISIN")
  let currencies = try rows.one(#"^Stück ([A-Z]{3}) ([A-Z]{3})$"#, "Handelswährungen")
  let quote = try rows.one(
    #"^(\#(zkbNumber)) zu (\#(zkbNumber)) (\#(zkbNumber))$"#, "Ausführung")
  let amount = try zkbValue(quote[3])
  let shares = try zkbValue(quote[1], precision: 8)
  let price = try zkbValue(quote[2], precision: 8)
  let date = try importDate(
    rows.one(#"^Abschluss per: (\#(zkbDate))(?: |$)"#, "Handelstag")[1])
  let cash = try ZKBCash(rows)
  let rate = try ZKBRate(rows, foreign: currencies[1])
  let currency = rate?.currency ?? currencies[2]
  let name: String
  if issue {
    let detail = try rows.one(#"^Anteile .* ([A-Z]{3})- (.*) -.+$"#, "Fondsposition")
    guard detail[1] == currencies[1] else {
      throw PortfolioIOError.invalid("ZKB: Fondswährung widerspricht der Ausführung")
    }
    name = detail[2]
  } else {
    name = try rows.following(#"^Abwicklungs-Nr\. "#, "Wertpapierbezeichnung")
  }
  guard amount > 0, shares > 0, price > 0, cash.debit == bought, date <= cash.date,
    abs(rounded(shares * price) - amount) <= Decimal(string: "0.01")!,
    currencies[2] == currencies[1] || currencies[2] == currency
  else {
    throw PortfolioIOError.invalid(
      "ZKB: Ausführung, Handelsrichtung oder Wertstellung ist widersprüchlich")
  }
  let units = try zkbUnits(
    rows, cash: cash, gross: amount, foreign: currencies[1], currency: currency, rate: rate,
    trade: true)
  let position = ZKBPosition(
    name: name, valor: ids[1], isin: ids[2], currency: currencies[1], shares: shares)
  let security = try position.register(context: context, preview: &preview)
  let reference = try rows.optional(
    #"^(Abwicklungs-Nr\. [^/]+?)(?: / (Auftrags-Nr\. .+))?$"#, "Abwicklungsreferenz")
  let order = try rows.optional(#"^(Auftrags-Nr\. .+)$"#, "Auftragsreferenz")
  let attachedOrder = reference.flatMap { $0[2].isEmpty ? nil : $0[2] }
  guard attachedOrder == nil || order == nil else {
    throw PortfolioIOError.invalid("ZKB: Auftragsreferenz ist mehrdeutig")
  }
  let note = [reference?[1], order?[1] ?? attachedOrder].compactMap { $0 }
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(cash.amount),
    currency: currency, shares: decimalString(position.shares), securityID: security.id,
    units: units,
    note: note.isEmpty ? nil : note.joined(separator: " | "))
}

private func zkbSubscription(
  _ rows: ZKBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(#"^Zeichnungen$"#, "Zeichnung")
  guard !rows.has(#"^(?:Ausgabe$|Total zu Ihren |Valor .+ / ISIN )"#) else {
    throw PortfolioIOError.invalid(
      "ZKB: Zeichnung und weitere Fondsbewegung sind nicht eindeutig getrennt")
  }
  let title = try rows.one(
    #"^Valor Bezeichnung Anzahl Kurs ([A-Z]{3}) Datum Total ([A-Z]{3})$"#,
    "Zeichnungswährungen")
  let position = try rows.one(
    #"^([A-Z0-9]{5,9}) (.+?) (\#(zkbNumber)) (\#(zkbNumber)) (\#(zkbDate)) (\#(zkbNumber))$"#,
    "Zeichnungsposition")
  let cash = try zkbValue(
    rows.one(#"^Total Belastung Zeichnungen (\#(zkbNumber))$"#, "Zeichnungsbetrag")[1])
  let shares = try zkbValue(position[3], precision: 8)
  let price = try zkbValue(position[4], precision: 8)
  guard title[1] == title[2], cash > 0, shares > 0, price > 0,
    try cash == zkbValue(position[6]), rounded(shares * price) == cash
  else {
    throw PortfolioIOError.invalid("ZKB: Zeichnungsposition und Belastung widersprechen sich")
  }
  let item = ZKBPosition(
    name: position[2], valor: position[1], isin: nil, currency: title[1], shares: shares)
  let security = try item.register(context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "BUY", date: importDate(position[5]), amount: decimalString(cash),
    currency: title[1], shares: decimalString(item.shares), securityID: security.id)
}

private func zkbDividend(
  _ rows: ZKBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(zkbDividendHeading, "Ertragsabrechnung")
  let item = try rows.one(#"^Stück (\#(zkbNumber)) (.+)$"#, "Dividendenbestand")
  let ids = try rows.one(zkbIdentity, "Valor und ISIN")
  let quote = try rows.one(#"^Dividendensatz ([A-Z]{3}) (\#(zkbNumber))$"#, "Dividendensatz")
  let gross = try zkbValue(rows.one(#"^Bruttobetrag (\#(zkbNumber))$"#, "Bruttodividende")[1])
  let shares = try zkbValue(item[1], precision: 8)
  let date = try rows.one(#"^Zahlbar (\#(zkbDate))$"#, "Zahlungsdatum")
  let source = try rows.following(#"^Zahlbar \#(zkbDate)$"#, "Dividendenwährung")
  let rate = try ZKBRate(rows, foreign: quote[1])
  let cash = try ZKBCash(rows)
  guard !cash.debit, try cash.date == importDate(date[1]), source == quote[1], gross > 0,
    shares > 0,
    try abs(rounded(shares * zkbValue(quote[2], precision: 8)) - gross) <= Decimal(string: "0.01")!
  else {
    throw PortfolioIOError.invalid("ZKB: Dividendenbetrag, Währung oder Valuta ist widersprüchlich")
  }
  let currency = rate?.currency ?? source
  let units = try zkbUnits(
    rows, cash: cash, gross: gross, foreign: source, currency: currency, rate: rate)
  let position = ZKBPosition(
    name: item[2], valor: ids[1], isin: ids[2], currency: quote[1], shares: shares)
  let security = try position.register(context: context, preview: &preview)
  let note = try rows.optional(#"^(Abwicklungs-Nr\. .+?) / .+$"#, "Abwicklungsreferenz")
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: cash.date, amount: decimalString(cash.amount),
    currency: currency, shares: decimalString(position.shares), securityID: security.id,
    units: units, note: note?[1])
  if let ex = try rows.optional(#"^Ex-Tag (\#(zkbDate))$"#, "Ex-Tag") {
    let exDate = try importDate(ex[1])
    guard exDate <= cash.date else {
      throw PortfolioIOError.invalid("ZKB: Ex-Tag liegt nach der Auszahlung")
    }
    preview.transactions[preview.transactions.count - 1].exDate = exDate
  }
}

private func zkbUnits(
  _ rows: ZKBRows, cash: ZKBCash, gross: Decimal, foreign: String, currency: String,
  rate: ZKBRate?, trade: Bool = false
) throws -> [TransactionUnit] {
  let types = [
    ("TAX", "[0-9]+% Quellensteuer"),
    ("TAX", "[0-9]+% Zusätzlicher Steuerrückbehalt"),
    ("TAX", #"Eidg\. Abgaben"#),
    ("TAX", "UK Stamp Tax"),
    ("TAX", ".* Finanztransaktionssteuer .+"),
    ("FEE", "Fremde Kommission"),
    ("FEE", "Ausführungsgebühr"),
  ]
  var sum = Decimal.zero
  var units: [TransactionUnit] = []
  for (type, label) in types {
    guard let row = try rows.optional("^" + label + #" (\#(zkbNumber))$"#, "Kostenposition") else {
      continue
    }
    let amount = try zkbValue(row[1])
    if amount == 0 { continue }
    sum += amount
    if let rate {
      units.append(
        TransactionUnit(
          type: type, amount: decimalString(rounded(amount * rate.rate)), currency: currency,
          forexAmount: decimalString(amount), forexCurrency: foreign,
          exchangeRate: decimalString(rate.rate)))
    } else {
      units.append(TransactionUnit(type: type, amount: decimalString(amount), currency: currency))
    }
  }
  let signedCosts = cash.debit ? sum : -sum
  let expected = gross + signedCosts
  let printed = try rows.optional(#"^Total (\#(zkbNumber))$"#, "Abrechnungsbetrag vor Umrechnung")
  guard expected > 0,
    try printed.map({ try zkbValue($0[1]) == expected }) ?? true
  else { throw PortfolioIOError.invalid("ZKB: Brutto, Abzüge und Total widersprechen sich") }
  guard let rate else {
    guard currency == foreign, cash.amount == expected else {
      throw PortfolioIOError.invalid(
        "ZKB: Betrag und Kontowährung sind ohne Umrechnung nicht abstimmbar")
    }
    return units
  }
  let converted = rounded(gross * rate.rate)
  let charges = units.reduce(Decimal.zero, { $0 + decimalValue($1.amount) })
  let corrected = cash.amount + (cash.debit ? -charges : charges)
  guard printed != nil, rounded(expected * rate.rate) == cash.amount,
    abs(corrected - converted) <= Decimal(string: "0.01")!
  else { throw PortfolioIOError.invalid("ZKB: Umrechnung und Nettobuchung widersprechen sich") }
  let grossUnit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(trade ? corrected : converted), currency: currency,
    forexAmount: decimalString(gross), forexCurrency: foreign,
    exchangeRate: decimalString(rate.rate))
  return trade && corrected != converted ? units + [grossUnit] : [grossUnit] + units
}
