import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on HypothekarbankLenzburgAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let hblDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let hblNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
let hblAmount = #"-?\#(hblNumber)"#
private let hblSource = "Hypothekarbank Lenzburg AG"
private let hblTradeHeading = #"^Börse / (Kauf|Verkauf|Zeichnung|Rücknahme)(?: |$)"#
private let hblRedemptionHeading = #"^Titelrückzahlung(?: |$)"#
private let hblDividendHeading = #"^(?:Ertragsausschüttung|Dividendenzahlung)(?: |$)"#
private let hblPayment = #"(?:^| )Zahlbar Datum: (\#(hblDay))$"#

func isHypothekarbankLenzburgDocument(_ raw: String) -> Bool {
  let rows = HBLRows(raw)
  return rows.lines.contains(hblSource)
    && [hblTradeHeading, hblRedemptionHeading, hblDividendHeading].contains(where: rows.has)
}

func parseHypothekarbankLenzburgPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: hblSource)
  do {
    let rows = HBLRows(raw)
    let kinds = [hblTradeHeading, hblRedemptionHeading, hblDividendHeading].filter(rows.has)
    guard kinds.count == 1, let kind = kinds.first,
      !rows.has(#"^(?:Storno(?:buchung)?|Stornierung|Annullierung)(?: |:|$)"#)
    else {
      throw PortfolioIOError.invalid("HBL: Dokumenttyp ist mehrdeutig oder nicht unterstützt")
    }
    if kind == hblDividendHeading {
      try hblIncome(rows, context: context, preview: &preview)
    } else {
      try hblTrade(
        rows, redemption: kind == hblRedemptionHeading, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: hblSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct HBLRows {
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
      throw PortfolioIOError.invalid("HBL: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("HBL: \(label) ist mehrdeutig")
    }
    return items.first
  }
}

func hblValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct HBLPosition {
  let name: String
  let valor: String
  let isin: String
  let currency: String
  let shares: Decimal

  init(_ rows: HBLRows, currency: String, income: Bool) throws {
    let pattern = #"^(\#(hblNumber)) (.+?) Depotstelle(?::| )(?: |[0-9])"#
    let indices = rows.lines.indices.filter { regexFirst(rows.lines[$0], pattern) != nil }
    guard indices.count == 1, let index = indices.first, index + 1 < rows.lines.count,
      let position = regexFirst(rows.lines[index], pattern)
    else { throw PortfolioIOError.invalid("HBL: Wertpapierposition fehlt oder ist mehrdeutig") }
    let ids = try rows.one(
      #"^Valor: ([A-Z0-9]{5,9}) / ([A-Z]{2}[A-Z0-9]{9}[0-9])(?: |$)"#, "Valor und ISIN")
    shares = try hblValue(position[1], precision: 8)
    guard shares > 0 else { throw PortfolioIOError.invalid("HBL: Stückzahl muss positiv sein") }
    let next = rows.lines[index + 1]
    var name = position[2]
    if income {
      if regexFirst(next, #"^([A-Z]{3}) Zahlbar Datum:"#) != nil,
        let simplified = regexFirst(name, #"^(?:[A-Za-z]{3}\.)?[A-Za-z]{3} (.+)$"#)
      {
        name = simplified[1]
      }
      if let nominal = regexFirst(name, #"^(.+ Nom\.) ([A-Z]{3})(?: \#(hblNumber))?$"#) {
        guard nominal[2] == currency else {
          throw PortfolioIOError.invalid("HBL: Nennwertwährung widerspricht der Ausschüttung")
        }
        name = nominal[1]
      }
      if let payout = regexFirst(next, #"^([A-Z]{3})(?: \#(hblNumber))? Zahlbar Datum:"#),
        payout[1] != currency
      {
        throw PortfolioIOError.invalid("HBL: Zahlungswährung widerspricht der Ausschüttung")
      }
    }
    self.name = name
    self.currency = currency
    valor = ids[1]
    isin = ids[2]
  }

  func register(
    accountCurrency: String, context: ImportContext, preview: inout ImportPreview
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
      throw PortfolioIOError.invalid("HBL: Valor, ISIN oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

struct HBLCash {
  let debit: Bool
  let date: String
  let currency: String
  let amount: Decimal

  init(_ rows: HBLRows) throws {
    let fields = try rows.one(
      #"^(Belastung|Gutschrift) .+? Valuta (\#(hblDay)) ([A-Z]{3}) (\#(hblNumber))$"#,
      "Nettobuchung")
    debit = fields[1] == "Belastung"
    date = try importDate(fields[2])
    currency = fields[3]
    amount = try hblValue(fields[4])
    guard amount > 0 else { throw PortfolioIOError.invalid("HBL: Nettobetrag muss positiv sein") }
  }
}

private struct HBLGross {
  let currency: String
  let price: Decimal
  let amount: Decimal

  init(_ fields: [String]) throws {
    guard fields[1] == fields[3] else {
      throw PortfolioIOError.invalid(
        "HBL: Kurs und Brutto sind in unterschiedlichen Währungen ausgewiesen")
    }
    currency = fields[1]
    price = try hblValue(fields[2], precision: 8)
    amount = try hblValue(fields[4])
  }

  func validate(_ shares: Decimal) throws {
    guard price > 0, amount > 0,
      abs(rounded(price * shares) - amount) <= Decimal(string: "0.01")!
    else {
      throw PortfolioIOError.invalid("HBL: Stückzahl, Kurs und Bruttobetrag widersprechen sich")
    }
  }
}

private func hblTrade(
  _ rows: HBLRows, redemption: Bool, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(#"^Ihr Betreuerteam:"#, "Abrechnungskopf")
  let cash = try HBLCash(rows)
  let quote: HBLGross
  let date: String
  let bought: Bool
  let quantity: Decimal?
  if redemption {
    _ = try rows.one(hblRedemptionHeading, "Titelrückzahlung")
    _ = try rows.one(#"^Aufgrund Ihres Bestandes "#, "Bestandsangabe")
    bought = false
    date = try importDate(rows.one(hblPayment, "Rückzahlungsdatum")[1])
    quantity = nil
    quote = try HBLGross(
      rows.one(
        #"^Brutto zu ([A-Z]{3}) (\#(hblNumber)) ([A-Z]{3}) (\#(hblNumber))$"#, "Kurswert"))
  } else {
    let heading = try rows.one(hblTradeHeading, "Handelsrichtung")
    let trade = try rows.one(
      #"^Wir haben am (\#(hblDay)) (?:.* )?für Sie (gekauft|verkauft)$"#, "Handelstag")
    bought = heading[1] == "Kauf" || heading[1] == "Zeichnung"
    guard bought == (trade[2] == "gekauft") else {
      throw PortfolioIOError.invalid("HBL: Handelsrichtung ist widersprüchlich")
    }
    date = try importDate(trade[1])
    let priced = try rows.one(
      #"^Menge (\#(hblNumber)) Kurs ([A-Z]{3}) (\#(hblNumber)) ([A-Z]{3}) (\#(hblNumber))$"#,
      "Ausführung")
    quantity = try hblValue(priced[1], precision: 8)
    quote = try HBLGross([priced[0]] + priced.dropFirst(2))
  }
  let position = try HBLPosition(rows, currency: quote.currency, income: false)
  try quote.validate(position.shares)
  guard bought == cash.debit, date <= cash.date, !redemption || date == cash.date,
    quantity.map({ $0 == position.shares }) ?? true
  else {
    throw PortfolioIOError.invalid("HBL: Kontobuchung, Valuta oder Stückzahl ist widersprüchlich")
  }
  let result = try hblUnits(
    rows, gross: quote.amount, currency: quote.currency, cash: cash, trade: true)
  let note = try rows.one(#"(Transaktion [0-9]+(?:-[0-9]+)?)$"#, "Transaktionsreferenz")[1]
  let security = try position.register(
    accountCurrency: cash.currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(cash.amount),
    currency: cash.currency, shares: decimalString(position.shares), securityID: security.id,
    units: hblSecurityUnits(result.units, security: security, cash: cash), note: note)
  preview.warnings += result.warnings
}

private func hblIncome(
  _ rows: HBLRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(hblDividendHeading, "Ertragsabrechnung")
  _ = try rows.one(#"^Aufgrund Ihres Bestandes "#, "Bestandsangabe")
  let cash = try HBLCash(rows)
  let date = try importDate(rows.one(hblPayment, "Zahltag")[1])
  let gross = try HBLGross(
    rows.one(
      #"^Brutto zu ([A-Z]{3}) (\#(hblNumber)) ([A-Z]{3}) (\#(hblNumber))$"#, "Bruttoertrag"))
  let position = try HBLPosition(rows, currency: gross.currency, income: true)
  try gross.validate(position.shares)
  guard !cash.debit, date == cash.date else {
    throw PortfolioIOError.invalid("HBL: Dividendenvaluta oder Gutschrift ist widersprüchlich")
  }
  let result = try hblUnits(
    rows, gross: gross.amount, currency: gross.currency, cash: cash, trade: false)
  let reference = try rows.one(
    #"^(?:(.+) )?(Transaktion [0-9]+(?:-[0-9]+)?)$"#, "Transaktionsreferenz")
  let note = [reference[1], reference[2]].filter { !$0.isEmpty }.joined(separator: " | ")
  let security = try position.register(
    accountCurrency: cash.currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: date, amount: decimalString(cash.amount),
    currency: cash.currency, shares: decimalString(position.shares), securityID: security.id,
    units: hblSecurityUnits(result.units, security: security, cash: cash), note: note)
  preview.warnings += result.warnings
  if let ex = try rows.optional(#"(?:^| )Ex Datum: (\#(hblDay))$"#, "Ex-Tag") {
    let exDate = try importDate(ex[1])
    guard exDate <= date else {
      throw PortfolioIOError.invalid("HBL: Ex-Tag liegt nach der Auszahlung")
    }
    preview.transactions[preview.transactions.count - 1].exDate = exDate
  }
}
