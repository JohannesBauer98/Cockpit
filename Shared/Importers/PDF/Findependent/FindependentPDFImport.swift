import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on FindependentAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let findependentSource = "Findependent AG"
private let findependentTradeTitle = #"^ETF-(Kauf|Verkauf)$"#
private let findependentDividendTitle = #"^Ertragsausschüttung$"#
private let findependentCashTitle = #"^Deinem Konto wurde (gut(?:ge)?schrieben|belastet):$"#
private let findependentFooter = #"^Erstellt am: .+ ([0-9]+) von ([0-9]+)$"#
private let findependentDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let findependentNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#

func isFindependentDocument(_ raw: String) -> Bool {
  let rows = FindependentRows(raw)
  return rows.lines.contains(findependentSource)
    && [findependentTradeTitle, findependentDividendTitle, findependentCashTitle].contains(
      where: rows.has)
}

func parseFindependentPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: findependentSource)
  do {
    let rows = FindependentRows(raw)
    guard !rows.has(#"^(?:Storno(?:buchung)?|Stornierung|Annullierung)(?: |:|$)"#) else {
      throw PortfolioIOError.invalid("Findependent: Storno benötigt die ursprüngliche Buchung")
    }
    let boundaries = rows.lines.indices.filter {
      regexFirst(rows.lines[$0], findependentFooter) != nil
    }
    guard !boundaries.isEmpty, boundaries.last == rows.lines.indices.last else {
      throw PortfolioIOError.invalid("Findependent: Abrechnungsabschluss fehlt")
    }
    var start = rows.lines.startIndex
    let pages = boundaries.map { end in
      let page = FindependentRows(lines: rows.lines[start...end])
      start = end + 1
      return page
    }
    if pages.count > 1 { try findependentValidateBundle(pages) }
    for page in pages {
      guard page.lines.contains(findependentSource) else {
        throw PortfolioIOError.invalid("Findependent: Absender einer Abrechnung fehlt")
      }
      let kinds = [findependentTradeTitle, findependentDividendTitle, findependentCashTitle]
        .filter(page.has)
      guard kinds.count == 1, let kind = kinds.first else {
        throw PortfolioIOError.invalid("Findependent: Abrechnungstyp fehlt oder ist mehrdeutig")
      }
      switch kind {
      case findependentTradeTitle: try findependentTrade(page, context: context, preview: &preview)
      case findependentDividendTitle:
        try findependentDividend(page, context: context, preview: &preview)
      default: try findependentCash(page, context: context, preview: &preview)
      }
    }
    return preview
  } catch {
    var failed = ImportPreview(source: findependentSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct FindependentRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  init(lines: ArraySlice<String>) { self.lines = Array(lines) }
  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    guard let item = try optional(pattern, label) else {
      throw PortfolioIOError.invalid("Findependent: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("Findependent: \(label) ist mehrdeutig")
    }
    return items.first
  }
}

private func findependentValidateBundle(_ pages: [FindependentRows]) throws {
  let accounts = try pages.map { page -> [String] in
    let footer = try page.one(findependentFooter, "Seitenzahl")
    let portfolio = try page.one(#" Portfolio-Nr\. ([0-9.]+)$"#, "Portfolionummer")[1]
    let iban = try page.one(#" IBAN ([A-Z0-9 ]+)$"#, "Kontonummer")[1].filter { !$0.isWhitespace }
    return [portfolio, iban, footer[1], footer[2]]
  }
  guard let first = accounts.first,
    pages.allSatisfy({ $0.has(findependentTradeTitle) }),
    accounts.allSatisfy({ $0[0] == first[0] && $0[1] == first[1] && $0[3] == first[3] }),
    zip(accounts, accounts.dropFirst()).allSatisfy({
      guard let earlier = Int($0[2]), let later = Int($1[2]) else { return false }
      return earlier < later
    })
  else {
    throw PortfolioIOError.invalid(
      "Findependent: ETF-Abrechnungen gehören nicht eindeutig zum selben Konto")
  }
}

private func findependentAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct FindependentPosition {
  let name: String
  let isin: String
  let shares: Decimal
  let date: String

  init(_ rows: FindependentRows) throws {
    name = try rows.one(#"^ETF-Name (.+)$"#, "ETF-Name")[1]
    isin = try rows.one(#"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN")[1]
    shares = try findependentAmount(
      rows.one(#"^Anzahl Anteile (\#(findependentNumber))$"#, "Anzahl Anteile")[1], precision: 8)
    date = try importDate(rows.one(#"^Valuta (\#(findependentDay))$"#, "Valuta")[1])
    guard shares > 0 else {
      throw PortfolioIOError.invalid("Findependent: Stückzahl muss positiv sein")
    }
  }

  func register(
    currency: String, accountCurrency: String, context: ImportContext, preview: inout ImportPreview
  ) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard
      security.currency == currency
        || (security.isin == isin && security.currency == accountCurrency),
      security.isin == nil || security.isin == isin
    else {
      throw PortfolioIOError.invalid(
        "Findependent: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

private func findependentUnits(
  _ rows: FindependentRows, currency: String, debit: Bool
) throws -> [TransactionUnit] {
  let costs = [
    ("TAX", #"Verrechnungssteuer \([0-9]+%\)"#),
    ("TAX", "Stempelabgaben"),
    ("FEE", "Wechselkursaufschlag"),
    ("FEE", "Börsenabgaben"),
  ]
  return try costs.compactMap { type, label in
    guard
      let row = try rows.optional(
        "^" + label + #" ([A-Z]{3}) (-?\#(findependentNumber))$"#, "Kostenposition")
    else { return nil }
    let signed = try findependentAmount(row[2])
    guard row[1] == currency, signed == 0 || (signed > 0) == debit else {
      throw PortfolioIOError.invalid(
        "Findependent: Vorzeichen oder Währung eines Abzugs ist widersprüchlich")
    }
    return TransactionUnit(type: type, amount: decimalString(abs(signed)), currency: currency)
  }
}

private func findependentTrade(
  _ rows: FindependentRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let bought = try rows.one(findependentTradeTitle, "Handelsrichtung")[1] == "Kauf"
  let position = try FindependentPosition(rows)
  let price = try rows.one(
    #"^Preis pro Anteil ([A-Z]{3}) (\#(findependentNumber))$"#, "Anteilspreis")
  let cash = try rows.one(
    #"^(Verrechneter|Gutgeschriebener) Betrag ([A-Z]{3}) (\#(findependentNumber))$"#, "Kontobetrag")
  let quote = try rows.one(
    #"^(Kaufpreis|Verkaufspreis) ([A-Z]{3}) ([A-Z]{3}) (\#(findependentNumber))$"#, "Bruttobetrag")
  let gross = try findependentAmount(quote[4])
  let paid = try findependentAmount(cash[3])
  let perShare = try findependentAmount(price[2], precision: 8)
  let currency = cash[2]
  let foreign = price[1]
  guard bought == (cash[1] == "Verrechneter"), bought == (quote[1] == "Kaufpreis"),
    quote[2] == currency, quote[3] == currency, gross > 0, paid > 0, perShare > 0
  else {
    throw PortfolioIOError.invalid("Findependent: Kaufpreis oder Kontobewegung ist widersprüchlich")
  }
  let charges = try findependentUnits(rows, currency: currency, debit: bought)
  let totalCharges = charges.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  guard gross + (bought ? totalCharges : -totalCharges) == paid else {
    throw PortfolioIOError.invalid(
      "Findependent: Brutto, Abzüge und Kontobetrag widersprechen sich")
  }

  let security = try position.register(
    currency: foreign, accountCurrency: currency, context: context, preview: &preview)
  var units: [TransactionUnit] = []
  let exchange = try rows.optional(
    #"^Wechselkurs ([A-Z]{3})/([A-Z]{3}) (\#(findependentNumber))$"#, "Wechselkurs")
  let original = try rows.optional(
    #"^(Kaufpreis|Verkaufspreis) total ([A-Z]{3}) (\#(findependentNumber))$"#,
    "Kurswert in Fremdwährung")
  if foreign == currency {
    guard exchange == nil, original == nil, rounded(perShare * position.shares) == gross else {
      throw PortfolioIOError.invalid(
        "Findependent: Anteilspreis und Kurswert sind nicht abstimmbar")
    }
  } else {
    guard let exchange, let original, exchange[1] == currency, exchange[2] == foreign,
      original[1] == quote[1], original[2] == foreign
    else {
      throw PortfolioIOError.invalid("Findependent: Fremdwährung oder Wechselkurs ist unklar")
    }
    let rate = try findependentAmount(exchange[3], precision: 12)
    let originalGross = try findependentAmount(original[3])
    guard rate > 0, originalGross > 0, rounded(perShare * position.shares) == originalGross,
      abs(rounded(originalGross * rate) - gross) <= Decimal(string: "0.01")!
    else {
      throw PortfolioIOError.invalid(
        "Findependent: Kurswert und Währungsumrechnung widersprechen sich")
    }
    if security.currency != currency {
      units.append(
        TransactionUnit(
          type: "GROSS_VALUE", amount: decimalString(gross), currency: currency,
          forexAmount: decimalString(originalGross), forexCurrency: foreign,
          exchangeRate: decimalString(rate)))
    }
  }
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: position.date,
    amount: decimalString(paid),
    currency: currency, shares: decimalString(position.shares), securityID: security.id,
    units: units + charges)
}

private func findependentDividend(
  _ rows: FindependentRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(findependentDividendTitle, "Ausschüttung")
  let position = try FindependentPosition(rows)
  let quote = try rows.one(
    #"^(?:Bruttoertrag|Ertrag) pro Anteil ([A-Z]{3}) (\#(findependentNumber))$"#, "Ertrag je Anteil"
  )
  let total = try rows.one(
    #"^Ertrag total ([A-Z]{3}) ([A-Z]{3}) (\#(findependentNumber))$"#, "Ausschüttung")
  let currency = total[2]
  let paid = try findependentAmount(total[3])
  let perShare = try findependentAmount(quote[2], precision: 8)
  let gross = rounded(position.shares * perShare)
  let declared = try rows.optional(
    #"^Bruttoertrag total ([A-Z]{3}) (\#(findependentNumber))$"#, "Bruttoertrag")
  let charges = try findependentUnits(rows, currency: currency, debit: false)
  guard currency == quote[1], currency == total[1], paid > 0, perShare > 0,
    try declared.map({ try $0[1] == currency && findependentAmount($0[2]) == gross }) ?? true,
    gross - charges.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == paid
  else {
    throw PortfolioIOError.invalid(
      "Findependent: Ausschüttungsbetrag stimmt nicht mit Brutto und Abzügen überein")
  }

  let security = try position.register(
    currency: currency, accountCurrency: currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: position.date, amount: decimalString(paid),
    currency: currency, shares: decimalString(position.shares), securityID: security.id,
    units: charges)
}

private func findependentCash(
  _ rows: FindependentRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let direction = try rows.one(findependentCashTitle, "Kontobewegung")
  let purpose = try rows.one(
    #"^(Einzahlung|Willkommensbonus von findependent|Depotgebühren an .+|Verwaltungsgebühren an .+|Gebührenerstattung von .+)$"#,
    "Buchungsart")[1]
  let date = try importDate(rows.one(#"^Valuta (\#(findependentDay))$"#, "Valuta")[1])
  let reason = try rows.optional(#"^Zahlungsgrund (.+)$"#, "Zahlungsgrund")?[1]
  let movement: [String]
  let type: String
  let note: String?
  if direction[1] == "belastet" {
    let detail = try rows.one(
      #"^(Depotgebühren|Verwaltungsgebühren) ([A-Z]{3}) (\#(findependentNumber))$"#, "Gebühr")
    let period = try rows.one(
      #"^Periode (\#(findependentDay)) - (\#(findependentDay))$"#, "Gebührenperiode")
    guard purpose.hasPrefix(detail[1] + " an "), try importDate(period[1]) <= importDate(period[2])
    else {
      throw PortfolioIOError.invalid(
        "Findependent: Gebührenzweck oder Zeitraum ist widersprüchlich")
    }
    movement = [detail[0], detail[2], detail[3]]
    type = "FEES"
    note = [reason, detail[1], period[1] + " - " + period[2]].compactMap { $0 }.joined(
      separator: " ")
  } else {
    movement = try rows.one(
      #"^Betrag ([A-Z]{3}) (\#(findependentNumber))$"#, "Kontobetrag")
    if purpose.hasPrefix("Gebührenerstattung von ") {
      type = "FEES_REFUND"
    } else {
      guard purpose == "Einzahlung" || purpose == "Willkommensbonus von findependent" else {
        throw PortfolioIOError.invalid("Findependent: Gutschrift passt nicht zur Buchungsart")
      }
      type = "DEPOSIT"
    }
    note = reason
  }
  let paid = try findependentAmount(movement[2])
  guard paid > 0 else {
    throw PortfolioIOError.invalid("Findependent: Buchungsbetrag muss positiv sein")
  }
  try appendImportTransaction(
    &preview, context, type: type, date: date, amount: decimalString(paid), currency: movement[1],
    note: note)
}
