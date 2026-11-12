import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on StGallerKantonalbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let sgkbSource = "St.Galler Kantonalbank AG"
private let sgkbTrade = #"^Abrechnung: Ihr (Kauf|Verkauf)$"#
private let sgkbDividend = #"^Barausschüttung$"#
private let sgkbDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let sgkbLongDay = #"[0-9]{1,2}\. [A-Za-zäöüÄÖÜ]+ [0-9]{4}"#
private let sgkbNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#

func isStGallerKantonalbankDocument(_ raw: String) -> Bool {
  let rows = SGKBRows(raw)
  return rows.lines.contains(sgkbSource)
    && (rows.has(sgkbTrade) || rows.has(sgkbDividend))
}

func parseStGallerKantonalbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: sgkbSource)
  do {
    let rows = SGKBRows(raw)
    let trade = rows.has(sgkbTrade)
    let dividend = rows.has(sgkbDividend)
    guard trade != dividend,
      !rows.has(#"^(?:Storno(?:buchung)?|Stornierung|Annullierung)(?: |:|$)"#)
    else {
      throw PortfolioIOError.invalid("SGKB: Dokumenttyp ist mehrdeutig oder nicht unterstützt")
    }
    let reference = try rows.one(#"^(Referenznummer [0-9]+)(?: |$)"#, "Referenznummer")[1]
    let cash = try SGKBCash(rows)
    if trade {
      try sgkbTradeBooking(rows, cash: cash, note: reference, context: context, preview: &preview)
    } else {
      try sgkbDividendBooking(
        rows, cash: cash, note: reference, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: sgkbSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct SGKBRows {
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
      throw PortfolioIOError.invalid("SGKB: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("SGKB: \(label) ist mehrdeutig")
    }
    return items.first
  }

  func index(_ pattern: String, _ label: String) throws -> Int {
    let indices = lines.indices.filter { regexFirst(lines[$0], pattern) != nil }
    guard indices.count == 1, let index = indices.first else {
      throw PortfolioIOError.invalid("SGKB: \(label) fehlt oder ist mehrdeutig")
    }
    return index
  }
}

private func sgkbValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private func sgkbDate(_ raw: String) throws -> String {
  let fields = raw.split(separator: " ")
  let months = [
    "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober",
    "November", "Dezember",
  ]
  guard fields.count == 3, let day = Int(fields[0].dropLast()),
    let month = months.firstIndex(of: String(fields[1]))
  else { throw PortfolioIOError.invalid("SGKB: Datum ist ungültig") }
  return try importDate(String(format: "%02d.%02d.", day, month + 1) + fields[2])
}

private struct SGKBCash {
  let debit: Bool
  let date: String
  let currency: String
  let amount: Decimal

  init(_ rows: SGKBRows) throws {
    let booking = try rows.one(
      #"^(?:Zu Ihren (Lasten|Gunsten) )?Valuta (\#(sgkbDay)) ([A-Z]{3}) (\#(sgkbNumber))$"#,
      "Kontobuchung")
    let direction = try rows.one(
      #"^Total ([A-Z]{3}) (\#(sgkbNumber))(?: Zu Ihren (Lasten|Gunsten))?$"#, "Total")
    let side = booking[1].isEmpty ? direction[3] : booking[1]
    amount = try sgkbValue(booking[4])
    guard !side.isEmpty, direction[3].isEmpty || direction[3] == side, amount > 0 else {
      throw PortfolioIOError.invalid("SGKB: Richtung oder Betrag der Kontobuchung ist unklar")
    }
    debit = side == "Lasten"
    date = try importDate(booking[2])
    currency = booking[3]
  }
}

private struct SGKBPosition {
  let name: String
  let isin: String
  let valor: String
  let shares: Decimal

  init(trade rows: SGKBRows, narrative: String) throws {
    let first = try rows.index(narrative, "Wertpapierblock")
    let end = try rows.index(#"^Währung Betrag$"#, "Wertpapierblock")
    let valorPattern = #"(?:(?: |^)Valoren-Nr\. ([A-Z0-9]{5,9}))$"#
    let isinPattern = #"(?:(?: |^)ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9]))$"#
    let valor = try rows.one(valorPattern, "Valor")[1]
    let isin = try rows.one(isinPattern, "ISIN")[1]
    guard end > first + 2,
      let position = regexFirst(rows.lines[first + 1], #"^(\#(sgkbNumber)) (.+)$"#)
    else { throw PortfolioIOError.invalid("SGKB: Wertpapierposition fehlt") }
    let fragments = ([position[2]] + rows.lines[(first + 2)..<end]).map { part in
      part.replacingOccurrences(of: valorPattern, with: "", options: .regularExpression)
        .replacingOccurrences(of: isinPattern, with: "", options: .regularExpression)
    }.filter { !$0.isEmpty }
    guard (1...2).contains(fragments.count) else {
      throw PortfolioIOError.invalid("SGKB: Wertpapiername ist nicht eindeutig")
    }
    name = fragments.joined(separator: " ")
    self.valor = valor
    self.isin = isin
    shares = try sgkbValue(position[1], precision: 8)
  }

  init(dividend rows: SGKBRows, narrative: String) throws {
    let first = try rows.index(narrative, "Depotbestand")
    let identity = #"^(?:.+ )?Valoren-Nr\.: ([A-Z0-9]{5,9}), ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#
    let end = try rows.index(identity, "Valor und ISIN")
    let ids = try rows.one(identity, "Valor und ISIN")
    guard end - first == 2 || end - first == 3,
      let position = regexFirst(rows.lines[first + 1], #"^(\#(sgkbNumber)) (.+)$"#)
    else { throw PortfolioIOError.invalid("SGKB: Depotbestand ist nicht eindeutig") }
    name = end - first == 3 ? position[2] + " " + rows.lines[end - 1] : position[2]
    valor = ids[1]
    isin = ids[2]
    shares = try sgkbValue(position[1], precision: 8)
  }

  func register(
    quoteCurrency: String, accountCurrency: String, context: ImportContext,
    preview: inout ImportPreview
  ) throws -> Security {
    let index = preview.securities.count
    var security = try importSecurity(
      &preview, context, name: name, isin: isin, wkn: valor.count == 6 ? valor : nil,
      currency: quoteCurrency)
    if preview.securities.count > index {
      security.wkn = valor
      preview.securities[index] = security
    }
    let sameISIN = security.isin == isin
    guard security.currency == quoteCurrency || (sameISIN && security.currency == accountCurrency),
      security.isin == nil || sameISIN, sameISIN || security.wkn == nil || security.wkn == valor
    else {
      throw PortfolioIOError.invalid(
        "SGKB: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

private func sgkbTradeBooking(
  _ rows: SGKBRows, cash: SGKBCash, note: String, context: ImportContext,
  preview: inout ImportPreview
) throws {
  let narrative = #"^Wir haben für Sie am (\#(sgkbLongDay)) (gekauft|verkauft)(?: |$)"#
  let trading = try rows.one(narrative, "Handelstag")
  let bought = try rows.one(sgkbTrade, "Handelsrichtung")[1] == "Kauf"
  let day = try sgkbDate(trading[1])
  let position = try SGKBPosition(trade: rows, narrative: narrative)
  let quotePattern = #"^Kurs ([A-Z]{3}) (\#(sgkbNumber))(?: ([A-Z]{3}) (\#(sgkbNumber)))?$"#
  let quote = try rows.one(quotePattern, "Kurs")
  let currency = quote[1]
  let price = try sgkbValue(quote[2], precision: 8)
  let gross: Decimal
  if quote[3].isEmpty {
    let next = try rows.index(quotePattern, "Kurs") + 1
    guard next < rows.lines.count,
      let amount = regexFirst(rows.lines[next], #"^\#(currency) (\#(sgkbNumber))$"#)
    else { throw PortfolioIOError.invalid("SGKB: Bruttobetrag fehlt") }
    gross = try sgkbValue(amount[1])
  } else {
    guard quote[3] == currency else {
      throw PortfolioIOError.invalid("SGKB: Handelswährungen widersprechen sich")
    }
    gross = try sgkbValue(quote[4])
  }
  let cent = Decimal(string: "0.01")!
  guard currency == cash.currency, bought == cash.debit, bought == (trading[2] == "gekauft"),
    position.shares > 0, price > 0, gross > 0, day <= cash.date,
    abs(rounded(position.shares * price) - gross) <= cent
  else {
    throw PortfolioIOError.invalid("SGKB: Kurs, Menge oder Handelsrichtung ist widersprüchlich")
  }

  let detail = #"^Menge Ausführungszeitpunkt Börsenplatz Währung Kurs$"#
  var date = day
  if rows.has(detail) {
    let start = try rows.index(detail, "Ausführungstabelle")
    let pattern =
      #"^(\#(sgkbNumber)) (\#(sgkbDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2}) .+ ([A-Z]{3}) (\#(sgkbNumber))$"#
    let executions = rows.lines.dropFirst(start + 1).compactMap { regexFirst($0, pattern) }
    guard let first = executions.first else {
      throw PortfolioIOError.invalid("SGKB: Ausführungstabelle enthält keine Buchung")
    }
    var shares = Decimal.zero
    var value = Decimal.zero
    for execution in executions {
      let quantity = try sgkbValue(execution[1], precision: 8)
      let fillPrice = try sgkbValue(execution[5], precision: 8)
      let fillDate = try importDate(execution[2] + " " + execution[3])
      guard execution[4] == currency, fillDate.prefix(10) == day.prefix(10),
        quantity > 0, fillPrice > 0
      else { throw PortfolioIOError.invalid("SGKB: Einzelaufträge widersprechen dem Handelstag") }
      shares += quantity
      value += quantity * fillPrice
    }
    guard shares == position.shares, abs(rounded(value) - gross) <= cent else {
      throw PortfolioIOError.invalid(
        "SGKB: Summe der Ausführungen stimmt nicht mit der Abrechnung überein")
    }
    date = try importDate(first[2] + " " + first[3])
  } else if rows.has(#"Details siehe Folgeseite"#) {
    throw PortfolioIOError.invalid("SGKB: Ausführungstabelle der Folgeseite fehlt")
  }

  let security = try position.register(
    quoteCurrency: currency, accountCurrency: cash.currency, context: context, preview: &preview)
  let units = try sgkbUnits(rows, gross: gross, currency: currency, cash: cash, security: security)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(cash.amount),
    currency: cash.currency, shares: decimalString(position.shares), securityID: security.id,
    units: units, note: note)
}

private func sgkbDividendBooking(
  _ rows: SGKBRows, cash: SGKBCash, note: String, context: ImportContext,
  preview: inout ImportPreview
) throws {
  _ = try rows.one(sgkbDividend, "Barausschüttung")
  let narrative = #"^Ihr Depotbestand per Ex-Datum (\#(sgkbLongDay)):$"#
  let exDate = try sgkbDate(rows.one(narrative, "Ex-Tag")[1])
  let position = try SGKBPosition(dividend: rows, narrative: narrative)
  let quote = try rows.one(
    #"^Ausschüttung: ([A-Z]{3}) (\#(sgkbNumber))$"#, "Ausschüttung je Anteil")
  let detail = try rows.one(#"^Betrag ([A-Z]{3}) (\#(sgkbNumber))$"#, "Bruttodividende")
  let gross = try sgkbValue(detail[2])
  guard !cash.debit, detail[1] == quote[1], exDate <= cash.date, gross > 0, position.shares > 0,
    try sgkbValue(quote[2], precision: 8) > 0
  else {
    throw PortfolioIOError.invalid("SGKB: Ausschüttung, Währung oder Ex-Tag ist widersprüchlich")
  }
  let security = try position.register(
    quoteCurrency: quote[1], accountCurrency: cash.currency, context: context, preview: &preview)
  let units = try sgkbUnits(rows, gross: gross, currency: quote[1], cash: cash, security: security)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: cash.date, amount: decimalString(cash.amount),
    currency: cash.currency, shares: decimalString(position.shares), securityID: security.id,
    units: units, note: note)
  preview.transactions[preview.transactions.count - 1].exDate = exDate
}

private func sgkbUnits(
  _ rows: SGKBRows, gross: Decimal, currency: String, cash: SGKBCash, security: Security
) throws -> [TransactionUnit] {
  let patterns = [
    ("TAX", #"Eidg\. Stempelsteuer(?: ?\(.+\))?"#),
    ("TAX", #"Zusätzlicher Steuerrückbehalt(?: ?\(.+\))?"#),
    ("TAX", #"Quellensteuer \#(sgkbNumber)%"#),
    ("FEE", #"Ausführungsgebühr(?: [A-Z0-9]+)?"#),
    ("FEE", "Courtage"),
    ("FEE", "Fremde Courtage"),
  ]
  var taxesAndFees: [(type: String, value: Decimal)] = []
  for (type, label) in patterns {
    guard
      let row = try rows.optional(
        "^" + label + #" ([A-Z]{3}) (-?\#(sgkbNumber))$"#, "Kostenposition")
    else { continue }
    guard row[1] == currency else {
      throw PortfolioIOError.invalid("SGKB: Währung einer Kostenposition ist nicht zugeordnet")
    }
    let amount = abs(try sgkbValue(row[2]))
    if amount > 0 { taxesAndFees.append((type, amount)) }
  }
  let total = try rows.one(
    #"^Total ([A-Z]{3}) (\#(sgkbNumber))(?: Zu Ihren (?:Lasten|Gunsten))?$"#, "Total")
  let amounts = taxesAndFees.reduce(Decimal.zero) { $0 + $1.value }
  let net = gross + (cash.debit ? amounts : -amounts)
  guard total[1] == currency, net > 0, try net == sgkbValue(total[2]) else {
    throw PortfolioIOError.invalid("SGKB: Brutto, Abzüge und Total widersprechen sich")
  }
  let conversion = try rows.optional(
    #"^Umrechnungskurs ([A-Z]{3})/([A-Z]{3}) (\#(sgkbNumber))$"#, "Umrechnungskurs")
  if cash.currency == currency {
    guard conversion == nil, cash.amount == net else {
      throw PortfolioIOError.invalid("SGKB: Kontobuchung und Abrechnung widersprechen sich")
    }
    return taxesAndFees.map {
      TransactionUnit(type: $0.type, amount: decimalString($0.value), currency: cash.currency)
    }
  }
  guard let conversion, conversion[1] == cash.currency, conversion[2] == currency else {
    throw PortfolioIOError.invalid("SGKB: Kurswährungen widersprechen der Kontobuchung")
  }
  let rate = try sgkbValue(conversion[3], precision: 12)
  guard rate > 0, rounded(net / rate) == cash.amount else {
    throw PortfolioIOError.invalid("SGKB: Umgerechnetes Total widerspricht der Kontobuchung")
  }
  let reciprocal = rounded(1 / rate, scale: 10)
  guard reciprocal > 0 else {
    throw PortfolioIOError.invalid("SGKB: Wechselkurs liegt außerhalb des Bereichs")
  }
  let rateString = decimalString(reciprocal)
  let useForex = security.currency != cash.currency
  let units = taxesAndFees.map {
    TransactionUnit(
      type: $0.type, amount: decimalString(rounded($0.value / rate)), currency: cash.currency,
      forexAmount: useForex ? decimalString($0.value) : nil,
      forexCurrency: useForex ? currency : nil, exchangeRate: useForex ? rateString : nil)
  }
  guard useForex else { return units }
  let grossUnit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(rounded(gross / rate)), currency: cash.currency,
    forexAmount: decimalString(gross), forexCurrency: currency, exchangeRate: rateString)
  return [grossUnit] + units
}
