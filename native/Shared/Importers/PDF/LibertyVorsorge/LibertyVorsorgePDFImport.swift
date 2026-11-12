import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on LibertyVorsorgeAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let libertySource = "Liberty Vorsorge AG"
private let libertyDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let libertyNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let libertyTradeTitle = #"^Börsenabrechnung-(?:Zeichnung|Rücknahme)?(Kauf|Verkauf)$"#
private let libertyIncomeTitle = #"^(?:Ausschüttung|Kapitalgewinn)$"#

func isLibertyVorsorgeDocument(_ raw: String) -> Bool {
  let rows = LibertyRows(raw)
  return rows.has(#"^Liberty(?:VorsorgeAG|3aVorsorgestiftung)$"#)
    && (rows.has(libertyTradeTitle) || rows.has(libertyIncomeTitle))
}

func parseLibertyVorsorgePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: libertySource)
  do {
    let rows = LibertyRows(raw)
    let trade = rows.has(libertyTradeTitle)
    let income = rows.has(libertyIncomeTitle)
    guard trade != income, !rows.has(#"^(?:Storno|Stornierung|Annullierung)"#) else {
      throw PortfolioIOError.invalid(
        "Liberty: Abrechnungstyp ist mehrdeutig oder nicht unterstützt")
    }
    if trade {
      try libertyTrade(rows, context: context, preview: &preview)
    } else {
      try libertyIncome(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: libertySource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct LibertyRows {
  let original: [String]
  let compact: [String]

  init(_ raw: String) {
    original = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    compact = original.map { $0.filter { !$0.isWhitespace } }
  }

  func matches(_ pattern: String) -> [[String]] { compact.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { compact.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    guard let value = try optional(pattern, label) else {
      throw PortfolioIOError.invalid("Liberty: \(label) fehlt")
    }
    return value
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("Liberty: \(label) ist mehrdeutig")
    }
    return items.first
  }

  func index(_ pattern: String, _ label: String) throws -> Int {
    let matches = compact.indices.filter { regexFirst(compact[$0], pattern) != nil }
    guard matches.count == 1, let position = matches.first else {
      throw PortfolioIOError.invalid("Liberty: \(label) fehlt oder ist mehrdeutig")
    }
    return position
  }

  func name(_ fragments: [String], withOCRSpacing: Bool) -> String {
    fragments.enumerated().map { index, line in
      let text =
        withOCRSpacing && index == 0
        ? line.replacingOccurrences(of: #"(?<=\S) (?=\S)"#, with: "", options: .regularExpression)
        : line
      return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.joined(separator: " ")
  }
}

private func libertyAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct LibertyPosition {
  let name: String
  let isin: String
  let valor: String
  let shares: Decimal

  init(_ rows: LibertyRows, name: String, shares: String) throws {
    self.name = name
    self.shares = try libertyAmount(shares, precision: 8)
    isin = try rows.one(#"^ISIN:([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN")[1]
    valor = try rows.one(#"^Valor:([A-Z0-9]{5,9})(?:Coupons-Nummer:.+)?$"#, "Valor")[1]
    guard !name.isEmpty, self.shares > 0 else {
      throw PortfolioIOError.invalid("Liberty: Name oder Stückzahl fehlt")
    }
  }

  func register(
    currency: String, accountCurrency: String, context: ImportContext, preview: inout ImportPreview
  ) throws -> Security {
    let index = preview.securities.count
    var security = try importSecurity(
      &preview, context, name: name, isin: isin, wkn: valor.count == 6 ? valor : nil,
      currency: currency)
    if preview.securities.count > index {
      security.wkn = valor
      preview.securities[index] = security
    }
    let sameISIN = security.isin == isin
    guard security.currency == currency || (sameISIN && security.currency == accountCurrency),
      security.isin == nil || sameISIN, sameISIN || security.wkn == nil || security.wkn == valor
    else {
      throw PortfolioIOError.invalid("Liberty: Valor, ISIN oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

private func libertyTrade(
  _ rows: LibertyRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let heading = try rows.one(libertyTradeTitle, "Handelsrichtung")
  let bought = heading[1] == "Kauf"
  let narrative = #"^WirhabenfürSieam(\#(libertyDay))(gekauft|gezeichnet|verkauft)$"#
  let traded = try rows.one(narrative, "Handelstag")
  let start = try rows.index(narrative, "Wertpapierposition")
  let value = try rows.index(#"^Valor:"#, "Valor")
  guard value - start == 3 || value - start == 4,
    let quantity = regexFirst(
      rows.compact[start + 1], #"^(\#(libertyNumber))(?:Anteile|Anlagefonds).*$"#)
  else { throw PortfolioIOError.invalid("Liberty: Wertpapierposition fehlt") }
  let name = rows.name(
    Array(rows.original[(start + 2)..<value]),
    withOCRSpacing: !rows.original[start].hasPrefix("Wir haben für Sie am "))
  let position = try LibertyPosition(rows, name: name, shares: quantity[1])
  let execution = try rows.index(#"^Menge/NominalBörsenplatzPreis$"#, "Ausführungstabelle") + 1
  guard execution < rows.original.count,
    let quoted = regexFirst(
      rows.original[execution],
      #"^(\#(libertyNumber)) .+ (\#(libertyNumber))$"#)
  else { throw PortfolioIOError.invalid("Liberty: Menge oder Kurs in der Ausführung fehlt") }
  let gross = try rows.one(#"^TotalKurswert([A-Z]{3})(-?\#(libertyNumber))$"#, "Kurswert")
  let signedGross = try libertyAmount(gross[2])
  let price = try libertyAmount(quoted[2], precision: 8)
  let date = try importDate(traded[1])
  let valueDate = try importDate(rows.one(#"^Valuta(\#(libertyDay))$"#, "Valuta")[1])
  let order = try rows.one(#"^(Auftragsnummer)([A-Z0-9]+(?:-[A-Z0-9]+)?)$"#, "Auftragsnummer")
  guard bought == (signedGross < 0), bought == (traded[2] != "verkauft"), date <= valueDate,
    signedGross != 0, price > 0, try libertyAmount(quoted[1], precision: 8) == position.shares,
    rounded(position.shares * price) == abs(signedGross)
  else {
    throw PortfolioIOError.invalid(
      "Liberty: Kurswert, Valuta oder Handelsrichtung ist widersprüchlich")
  }
  let result = try libertyFinancials(
    rows, foreign: gross[1], gross: abs(signedGross), bought: bought)
  let security = try position.register(
    currency: gross[1], accountCurrency: result.currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(result.amount),
    currency: result.currency, shares: decimalString(position.shares), securityID: security.id,
    units: result.units(securityCurrency: security.currency), note: order[1] + " " + order[2])
}

private func libertyIncome(
  _ rows: LibertyRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(libertyIncomeTitle, "Ertragsart")
  let start = try rows.index(#"^Wirbeziehenuns"#, "Ertragsposition")
  let end = try rows.index(#"^Valor:"#, "Valor")
  guard end - start == 3 || end - start == 4,
    let nameLine = regexFirst(
      rows.original[start + 2],
      #"^(.+?)\s+Z\s*a\s*h\s*l\s*b\s*a\s*r\s*D\s*a\s*t\s*u\s*m\s*:\s*\#(libertyDay)$"#)
  else { throw PortfolioIOError.invalid("Liberty: Ertragsposition fehlt") }
  let names = [nameLine[1]] + (end - start == 4 ? [rows.original[end - 1]] : [])
  let quote = try rows.one(
    #"^Bestand:(\#(libertyNumber))zu([A-Z]{3})(\#(libertyNumber))$"#, "Ertrag je Anteil")
  let position = try LibertyPosition(
    rows,
    name: rows.name(names, withOCRSpacing: !rows.original[start].hasPrefix("Wir beziehen uns")),
    shares: quote[1])
  let gross = try rows.one(#"^Brutto([A-Z]{3})(\#(libertyNumber))$"#, "Bruttoertrag")
  let grossAmount = try libertyAmount(gross[2])
  let price = try libertyAmount(quote[3], precision: 8)
  let date = try importDate(
    rows.one(
      #"^UnsereGutschrifterfolgtauf.*per(\#(libertyDay))$"#, "Gutschriftdatum")[1])
  let payDate = try importDate(rows.one(#"ZahlbarDatum:(\#(libertyDay))$"#, "Zahltag")[1])
  let ex = try rows.optional(#"ExDatum:(\#(libertyDay))$"#, "Ex-Tag")
  let exDate = try ex.map { try importDate($0[1]) }
  let reference = try rows.one(#"UnsereReferenz([A-Z0-9/.-]+)$"#, "Referenz")[1]
  guard gross[1] == quote[2], date == payDate, price > 0, grossAmount > 0,
    rounded(price * position.shares) == grossAmount, exDate.map({ $0 <= date }) ?? true
  else {
    throw PortfolioIOError.invalid("Liberty: Ertrag, Zahlbetrag oder Datum ist widersprüchlich")
  }
  let result = try libertyFinancials(rows, foreign: gross[1], gross: grossAmount, bought: false)
  let security = try position.register(
    currency: gross[1], accountCurrency: result.currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: date, amount: decimalString(result.amount),
    currency: result.currency, shares: decimalString(position.shares), securityID: security.id,
    units: result.units(securityCurrency: security.currency), note: "Ref.-Nr.: " + reference)
  preview.transactions[preview.transactions.count - 1].exDate = exDate
}

private struct LibertyFinancials {
  let currency: String
  let amount: Decimal
  let grossUnit: TransactionUnit?
  let charges: [TransactionUnit]

  func units(securityCurrency: String) -> [TransactionUnit] {
    if securityCurrency == currency {
      return charges.map {
        TransactionUnit(type: $0.type, amount: $0.amount, currency: $0.currency)
      }
    }
    return [grossUnit].compactMap { $0 } + charges
  }
}

private func libertyFinancials(
  _ rows: LibertyRows, foreign: String, gross: Decimal, bought: Bool
) throws -> LibertyFinancials {
  let net = try rows.one(#"^Netto([A-Z]{3})(-?\#(libertyNumber))$"#, "Nettobetrag")
  let signed = try libertyAmount(net[2])
  let labels = [
    ("TAX", "[0-9]+%Verrechnungssteuer"),
    ("TAX", "Stempel"),
    ("FEE", "AndereSpesen"),
  ]
  var deductions: [(String, Decimal)] = []
  for (type, label) in labels {
    guard let row = try rows.optional("^" + label + #"([A-Z]{3})-(\#(libertyNumber))$"#, "Abzug")
    else { continue }
    guard row[1] == foreign else {
      throw PortfolioIOError.invalid("Liberty: Abzug steht in nicht zugeordneter Währung")
    }
    deductions.append((type, try libertyAmount(row[2])))
  }
  let amount = abs(signed)
  let charges = deductions.reduce(Decimal.zero) { $0 + $1.1 }
  guard net[1] == foreign, amount > 0, bought == (signed < 0),
    gross + (bought ? charges : -charges) == amount
  else {
    throw PortfolioIOError.invalid(
      "Liberty: Netto und Abzüge stimmen nicht mit dem Kurswert überein")
  }
  guard
    let exchange = try rows.optional(
      #"^Change([A-Z]{3})/([A-Z]{3})(\#(libertyNumber))([A-Z]{3})(-?\#(libertyNumber))$"#,
      "Wechselkurs")
  else {
    return LibertyFinancials(
      currency: foreign, amount: amount, grossUnit: nil,
      charges: deductions.map {
        TransactionUnit(type: $0.0, amount: decimalString($0.1), currency: foreign)
      })
  }
  let currency = exchange[2]
  let rate = try libertyAmount(exchange[3], precision: 12)
  let printed = try libertyAmount(exchange[5])
  guard exchange[1] == foreign, currency == exchange[4], currency != foreign,
    rate > 0, printed != 0, bought == (printed < 0), rounded(signed * rate) == printed
  else {
    throw PortfolioIOError.invalid(
      "Liberty: Währungspaar oder umgerechneter Nettobetrag widerspricht der Abrechnung")
  }
  let rateText = decimalString(rate)
  let value = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(rounded(gross * rate)), currency: currency,
    forexAmount: decimalString(gross), forexCurrency: foreign, exchangeRate: rateText)
  let converted = deductions.map {
    TransactionUnit(
      type: $0.0, amount: decimalString(rounded($0.1 * rate)), currency: currency,
      forexAmount: decimalString($0.1), forexCurrency: foreign, exchangeRate: rateText)
  }
  return LibertyFinancials(
    currency: currency, amount: abs(printed), grossUnit: value, charges: converted)
}
