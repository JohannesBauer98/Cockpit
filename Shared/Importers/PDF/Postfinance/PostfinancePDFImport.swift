import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on PostfinancePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let postfinanceDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let postfinanceNumber = #"(?:[0-9]{1,3}(?:[ '’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let postfinanceIssuer = #"^(?:PostFinance(?: AG)?(?: |$)|(?:www\.)?postfinance\.ch(?: |$))"#
private let postfinanceTradeTitle =
  #"^(?:Börsentransaktion|Transaktionsabrechnung): (Kauf|Verkauf|Zeichnung|Fondssparplan|Rücknahme)(?: |$)"#
private let postfinanceDividendTitle =
  #"^(?:Dividende|Kapitalgewinn|Ausschüttung) (?:Unsere Referenz:|Seite:)"#
private let postfinanceFeeTitle = #"^(Jahresgebühr|Depotgebühr) Unsere Referenz: (.+)$"#
private let postfinanceSource = "PostFinance AG"

func isPostfinanceDocument(_ raw: String) -> Bool {
  let rows = PostfinanceRows(raw)
  return rows.lines.contains {
    regexFirst($0, postfinanceIssuer, options: .caseInsensitive) != nil
  }
    && rows.has(
      #"^(?:Börsentransaktion:|Transaktionsabrechnung:|Transaktion:|Krypto Datum:|Dividende Unsere Referenz:|Kapitalgewinn Unsere Referenz:|Ausschüttung Seite:|Zahlungsverkehr - |Jahresgebühr Unsere Referenz:|Depotgebühr Unsere Referenz:|Gebührenbelastung|Zinsabschluss |Kontoauszug )"#
    )
}

func parsePostfinancePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: postfinanceSource)
  do {
    let rows = PostfinanceRows(raw)
    let trade = rows.has(postfinanceTradeTitle)
    let crypto = rows.has(#"^Krypto Datum:"#)
    let dividend = rows.has(postfinanceDividendTitle)
    let payment = rows.has(#"^Zahlungsverkehr - (?:Gutschrift|Belastung) "#)
    let fee = rows.has(postfinanceFeeTitle) || rows.has(#"^Gebührenbelastung Seite:"#)
    let interest = rows.has(#"^Zinsabschluss \#(postfinanceDay) "#)
    let statement = rows.has(#"^Kontoauszug \#(postfinanceDay) "#)
    guard [trade, crypto, dividend, payment, fee, interest, statement].filter({ $0 }).count == 1,
      !rows.lines.contains(where: {
        regexFirst(
          $0, #"^(?:Storno(?:buchung)?|Stornierung|Annullierung)(?: |:|$)"#,
          options: .caseInsensitive) != nil
      })
    else {
      throw PortfolioIOError.invalid(
        "PostFinance: Dokumentart ist mehrdeutig oder nicht unterstützt")
    }
    if trade || crypto {
      try postfinanceTrade(rows, crypto: crypto, context: context, preview: &preview)
    } else if dividend {
      try postfinanceDividend(rows, context: context, preview: &preview)
    } else if payment || fee {
      try postfinanceCashAdvice(rows, payment: payment, context: context, preview: &preview)
    } else if interest {
      try postfinanceInterest(rows, context: context, preview: &preview)
    } else {
      try postfinanceAccount(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: postfinanceSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct PostfinanceRows {
  let lines: [String]

  init(_ raw: String) {
    let original = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    lines = original.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
  }

  func matches(_ pattern: String, options: NSRegularExpression.Options = []) -> [[String]] {
    lines.compactMap { regexFirst($0, pattern, options: options) }
  }

  func has(_ pattern: String) -> Bool {
    lines.contains { regexFirst($0, pattern) != nil }
  }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    let found = matches(pattern)
    guard found.count == 1 else {
      throw PortfolioIOError.invalid("PostFinance: \(label) fehlt oder ist mehrdeutig")
    }
    return found[0]
  }

  func index(_ pattern: String, _ label: String) throws -> Int {
    let found = lines.indices.filter { regexFirst(lines[$0], pattern) != nil }
    guard found.count == 1, found[0] + 1 < lines.count else {
      throw PortfolioIOError.invalid("PostFinance: \(label) fehlt oder ist mehrdeutig")
    }
    return found[0]
  }
}

func postfinanceAmount(_ raw: String, precision: Int = 2) throws -> String {
  try importNumber(raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision)
}

struct PostfinanceMoney {
  let currency: String
  let amount: Decimal

  init(currency: String, amount: String) throws {
    self.currency = currency
    self.amount = decimalValue(try postfinanceAmount(amount))
  }

  init(_ captures: [String]) throws {
    try self.init(currency: captures[1], amount: captures[2])
  }
}

private struct PostfinanceSecurity {
  let isin: String?
  let ticker: String?
  let name: String
  let currency: String
  let shares: String

  init(isin: String? = nil, ticker: String? = nil, name: String, currency: String, shares: String)
    throws
  {
    self.isin = isin
    self.ticker = ticker
    self.name = name
    self.currency = currency
    self.shares = try postfinanceAmount(shares, precision: 8)
    guard decimalValue(self.shares) > 0 else {
      throw PortfolioIOError.invalid("PostFinance: Stückzahl muss positiv sein")
    }
  }

  func register(_ preview: inout ImportPreview, _ context: ImportContext) throws -> Security {
    let security = try importSecurity(
      &preview, context, name: name, isin: isin, ticker: ticker, currency: currency)
    guard security.currency == currency, security.isin == nil || security.isin == isin,
      ticker == nil || security.ticker == nil || security.ticker == ticker
    else {
      throw PortfolioIOError.invalid(
        "PostFinance: Wertpapierkennung oder Währung ist widersprüchlich")
    }
    return security
  }
}

private func postfinanceTrade(
  _ rows: PostfinanceRows, crypto: Bool, context: ImportContext, preview: inout ImportPreview
) throws {
  let bought: Bool
  let position: PostfinanceSecurity
  let date: String
  let gross: PostfinanceMoney
  let note: String?
  let legacy = rows.has(#"^Anzahl Preis Betrag$"#)
  if crypto {
    _ = try rows.one(#"^Transaktion: Kauf(?: |$)"#, "Kryptokauf")
    let index = try rows.index(#"^Position Anzahl Währung Kurs Betrag$"#, "Kryptoposition")
    guard
      let row = regexFirst(
        rows.lines[index + 1],
        #"^(.+?) ([A-Z0-9]{1,5}(?:[-/][A-Z0-9]{1,5})?) (\#(postfinanceNumber)) ([A-Z]{3}) \#(postfinanceNumber)$"#
      )
    else { throw PortfolioIOError.invalid("PostFinance: Kryptowert fehlt") }
    position = try PostfinanceSecurity(
      ticker: row[2], name: row[1], currency: row[4], shares: row[3])
    bought = true
    date = try rows.one(
      #"^Ihr Auftrag wurde wie folgt am (\#(postfinanceDay)) ausgeführt:"#, "Handelstag")[1]
    gross = try PostfinanceMoney(
      rows.one(
        #"^Kurswert in Handelswährung ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Kurswert"))
    note = try rows.one(#"^Kryptoportfolio [0-9-]+ (Auftrag [0-9]+)$"#, "Auftrag")[1]
  } else {
    let titles = rows.matches(postfinanceTradeTitle)
    guard let type = titles.first?[1], titles.allSatisfy({ $0[1] == type }) else {
      throw PortfolioIOError.invalid("PostFinance: Handelsrichtung ist mehrdeutig")
    }
    bought = type != "Verkauf" && type != "Rücknahme"
    if legacy {
      let index = try rows.index(#"^Anzahl Preis Betrag$"#, "Ausführungsposition")
      let security = try rows.one(#"^(.+) ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9]) .+$"#, "Wertpapier")
      guard
        let row = regexFirst(
          rows.lines[index + 1],
          #"^(\#(postfinanceNumber)) \#(postfinanceNumber) ([A-Z]{3}) (\#(postfinanceNumber))$"#)
      else { throw PortfolioIOError.invalid("PostFinance: Ausführungswerte fehlen") }
      position = try PostfinanceSecurity(
        isin: security[2], name: security[1], currency: row[2], shares: row[1])
      date = try rows.one(
        #"^.* (?:Kaufauftrag|Verkaufsauftrag) vom (\#(postfinanceDay)) "#, "Handelstag")[1]
      gross = try PostfinanceMoney(currency: row[2], amount: row[3])
      note =
        "Ref.-Nr.: "
        + (try rows.one(
          #"^Börsentransaktion: (?:Kauf|Verkauf) Unsere Referenz: (.+)$"#, "Referenz")[1])
    } else {
      let index = try rows.index(
        #"^Position (?:Anteile|Stückzahl) Währung Kurs(?: |$)"#, "Ausführungsposition")
      guard
        let row = regexFirst(
          rows.lines[index + 1],
          #"^(.+?) (?:([A-Z]{3}) )?(\#(postfinanceNumber)) ([A-Z]{3}) \#(postfinanceNumber)$"#),
        row[2].isEmpty || row[2] == row[4],
        index + 2 < rows.lines.count,
        let isin = regexFirst(rows.lines[index + 2], #"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#)
      else {
        throw PortfolioIOError.invalid("PostFinance: Ausführungswerte oder Wertpapier fehlen")
      }
      _ = try rows.one(#"^ISIN [A-Z]{2}[A-Z0-9]{9}[0-9]$"#, "Wertpapier")
      position = try PostfinanceSecurity(
        isin: isin[1], name: row[1], currency: row[4], shares: row[3])
      date = try rows.one(
        #"^(?:E-Vermögensverwaltung|Selfservice Fonds|(?:ganzer )?Bestand) Datum: (\#(postfinanceDay))$"#,
        "Handelstag")[1]
      gross = try PostfinanceMoney(
        rows.one(
          #"^Kurswert in Handelswährung ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Kurswert"))
      note = try rows.one(#"^(?:Depot [0-9-]+ )?(Auftrag [0-9]+)$"#, "Auftrag")[1]
    }
  }

  let cash: PostfinanceMoney
  if legacy {
    let row = try rows.one(
      #"^Zu Ihren (Lasten|Gunsten) ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Nettobetrag")
    guard (row[1] == "Lasten") == bought else {
      throw PortfolioIOError.invalid("PostFinance: Kontobewegung widerspricht der Handelsrichtung")
    }
    cash = try PostfinanceMoney(currency: row[2], amount: row[3])
  } else {
    let settlement = try postfinanceSettlement(rows)
    guard settlement.debit == bought else {
      throw PortfolioIOError.invalid("PostFinance: Kontobewegung widerspricht der Handelsrichtung")
    }
    cash = settlement.cash
  }
  guard gross.currency == position.currency, cash.amount > 0, gross.amount > 0 else {
    throw PortfolioIOError.invalid(
      "PostFinance: Kurswert oder Nettobetrag widersprechen der Ausführung")
  }

  let units = try postfinanceTradeUnits(
    rows, gross: gross, cash: cash, bought: bought, legacy: legacy)
  let security = try position.register(&preview, context)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: importDate(date),
    amount: decimalString(cash.amount), currency: cash.currency, shares: position.shares,
    securityID: security.id, units: units, note: note)
}

func postfinanceSettlement(_ rows: PostfinanceRows) throws -> (
  cash: PostfinanceMoney, date: String, debit: Bool
) {
  let row = try rows.one(
    #"^Der Totalbetrag von ([A-Z]{3}) (\#(postfinanceNumber)) (?:wurde|wird) Ihrem Konto .+ mit Valuta (\#(postfinanceDay)) (belastet|gutgeschrieben|gutgeschrie-)(?:\s*\.)?$"#,
    "Kontobelastung oder Gutschrift")
  return (try PostfinanceMoney(row), row[3], row[4] == "belastet")
}

private func postfinanceDividend(
  _ rows: PostfinanceRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let position: PostfinanceSecurity
  let date: String
  let cash = try PostfinanceMoney(
    rows.one(
      #"^Total ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Nettobetrag"))
  if rows.has(#"^Position (?:Anzahl|Stückzahl)$"#) {
    let index = try rows.index(#"^Position (?:Anzahl|Stückzahl)$"#, "Ertragsposition")
    guard let row = regexFirst(rows.lines[index + 1], #"^(.+?) (\#(postfinanceNumber))$"#),
      index + 2 < rows.lines.count,
      let id = regexFirst(rows.lines[index + 2], #"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#)
    else { throw PortfolioIOError.invalid("PostFinance: Ertragsposition fehlt") }
    let income = try rows.one(
      #"^Ausschüttung ([A-Z]{3}) \#(postfinanceNumber)$"#, "Ausschüttung je Anteil")
    position = try PostfinanceSecurity(
      isin: id[1], name: row[1], currency: income[1], shares: row[2])
    let settlement = try postfinanceSettlement(rows)
    guard !settlement.debit, settlement.cash.currency == cash.currency,
      settlement.cash.amount == cash.amount
    else {
      throw PortfolioIOError.invalid("PostFinance: Gutschrift stimmt nicht mit dem Netto überein")
    }
    date = settlement.date
  } else {
    let inline = rows.matches(
      #"^(.+?) ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9]) ?NKN: [0-9]+ (\#(postfinanceNumber))$"#)
    let id: String
    let name: String
    let statedShares: String
    if let item = inline.first, inline.count == 1 {
      (id, name, statedShares) = (item[2], item[1], item[3])
    } else {
      let item = try rows.one(#"^(.+?) NKN: [0-9]+ (\#(postfinanceNumber))$"#, "Ertragsposition")
      (id, name, statedShares) = (
        try rows.one(#"^ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN")[1], item[1], item[2]
      )
    }
    let shares = try rows.one(#"^Anzahl (\#(postfinanceNumber))$"#, "Stückzahl")[1]
    guard
      try postfinanceAmount(shares, precision: 8) == postfinanceAmount(statedShares, precision: 8)
    else {
      throw PortfolioIOError.invalid("PostFinance: abweichende Ertragsstückzahl")
    }
    let income = try rows.one(
      #"^(?:Dividende|Kapitalgewinn) \#(postfinanceNumber) ([A-Z]{3})$"#, "Ertrag je Anteil")
    position = try PostfinanceSecurity(isin: id, name: name, currency: income[1], shares: shares)
    date = try rows.one(#"^Valutadatum (\#(postfinanceDay))$"#, "Ertragsvaluta")[1]
  }
  let gross = try PostfinanceMoney(
    rows.one(
      #"^Betrag ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Bruttoertrag"))
  let charges = try postfinanceCharges(rows)
  guard position.currency == cash.currency, gross.currency == cash.currency, cash.amount > 0,
    charges.allSatisfy({ $0.money.currency == cash.currency }),
    gross.amount - charges.reduce(Decimal.zero, { $0 + $1.money.amount }) == cash.amount
  else {
    throw PortfolioIOError.invalid(
      "PostFinance: Bruttoertrag, Abzüge und Gutschrift widersprechen sich")
  }
  let reference = try rows.one(#"^.+ (?:Unsere Referenz:|Referenznummer) (.+)$"#, "Referenz")[1]
  let security = try position.register(&preview, context)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: importDate(date),
    amount: decimalString(cash.amount),
    currency: cash.currency, shares: position.shares, securityID: security.id,
    units: charges.map { $0.unit }, note: "Ref.-Nr.: " + reference)
}

private func postfinanceCashAdvice(
  _ rows: PostfinanceRows, payment: Bool, context: ImportContext, preview: inout ImportPreview
) throws {
  let cash: PostfinanceMoney
  let date: String
  let type: String
  let note: String
  if payment {
    let title = try rows.one(
      #"^Zahlungsverkehr - (Gutschrift|Belastung) Unsere Referenz: (.+)$"#, "Referenz")
    cash = try PostfinanceMoney(
      rows.one(#"^Total ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Zahlungsbetrag"))
    date = try rows.one(#"^Valutadatum (\#(postfinanceDay))$"#, "Valuta")[1]
    type = title[1] == "Gutschrift" ? "DEPOSIT" : "REMOVAL"
    note = "Ref.-Nr.: " + title[2]
  } else if rows.has(postfinanceFeeTitle) {
    let title = try rows.one(postfinanceFeeTitle, "Gebührenreferenz")
    cash = try PostfinanceMoney(
      rows.one(#"^Betrag belastet ([A-Z]{3}) (\#(postfinanceNumber))$"#, "Gebühr"))
    date = try rows.one(#"^Valutadatum (\#(postfinanceDay))$"#, "Valuta")[1]
    type = "FEES"
    note = title[1] + " | Ref.-Nr.: " + title[2]
  } else {
    let settlement = try postfinanceSettlement(rows)
    let total = try rows.one(#"^Total (\#(postfinanceNumber))$"#, "Gesamtgebühr")[1]
    guard settlement.debit, try decimalValue(postfinanceAmount(total)) == settlement.cash.amount
    else {
      throw PortfolioIOError.invalid(
        "PostFinance: Gebührenbetrag stimmt nicht mit der Belastung überein")
    }
    let invoice = try rows.one(#"^Depot [0-9-]+ Rechnungsnummer (.+)$"#, "Rechnungsnummer")[1]
    let period = try rows.one(
      #"^Abrechnung vom (\#(postfinanceDay)) bis (\#(postfinanceDay)) :$"#, "Gebührenzeitraum")
    cash = settlement.cash
    date = settlement.date
    type = "FEES"
    note = "R-Nr.: " + invoice + " | " + period[1] + " - " + period[2]
  }
  guard cash.amount > 0 else {
    throw PortfolioIOError.invalid("PostFinance: Betrag muss positiv sein")
  }
  try appendImportTransaction(
    &preview, context, type: type, date: importDate(date), amount: decimalString(cash.amount),
    currency: cash.currency, note: note)
}
