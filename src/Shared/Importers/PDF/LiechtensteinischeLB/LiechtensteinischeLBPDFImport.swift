import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on LiechtensteinischeLBPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let llbDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let llbMonthDay = #"[0-9]{1,2}\. [A-Za-zäöüÄÖÜ]+ [0-9]{4}"#
let llbNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
let llbSigned = #"-?\#(llbNumber)"#
private let llbSource = "Liechtensteinische Landesbank AG"
private let llbTradeHeading = #"^(?:Storno: )?Börsenabrechnung - Ihr (Kauf|Verkauf)(?: |$)"#
private let llbDividendHeading =
  #"^(?:Bardividende \(Ordentliche Dividende\)|Wahldividende|Rückzahlung von Reserven aus Kapitaleinlagen)$"#
private let llbAccountHeading = #"^Kontoauszug in "#

func isLiechtensteinischeLBDocument(_ raw: String) -> Bool {
  let rows = LLBRows(raw)
  let bank =
    rows.has(#"^Liechtensteinische Landesbank(?: |$)"#)
    || rows.lines.indices.contains {
      rows.lines[$0] == "Liechtensteinische"
        && $0 + 1 < rows.lines.count && rows.lines[$0 + 1] == "Landesbank AG"
    }
  return bank
    && [
      llbTradeHeading, llbDividendHeading, llbAccountHeading, #"^Depoteingang$"#,
      #"^Festgeldanlage$"#,
    ]
    .contains(where: rows.has)
}

func parseLiechtensteinischeLBPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: llbSource)
  do {
    let rows = LLBRows(raw)
    let layouts = [
      llbTradeHeading, llbDividendHeading, llbAccountHeading, #"^Depoteingang$"#,
      #"^Festgeldanlage$"#,
    ]
    .filter(rows.has)
    guard layouts.count == 1, let layout = layouts.first else {
      throw PortfolioIOError.invalid("LLB: Dokumenttyp fehlt oder ist mehrdeutig")
    }
    switch layout {
    case llbTradeHeading:
      guard !rows.has(#"^Storno:"#) else {
        throw PortfolioIOError.invalid("LLB: Storno benötigt die ursprüngliche Buchung")
      }
      try llbTrade(rows, context: context, preview: &preview)
    case llbDividendHeading:
      try llbDividend(rows, context: context, preview: &preview)
    case llbAccountHeading:
      try llbStatement(rows, context: context, preview: &preview)
    case #"^Depoteingang$"#:
      throw PortfolioIOError.invalid("LLB: Depoteingang ohne belegten Einlieferungswert")
    default:
      try llbFixedDeposit(rows, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: llbSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct LLBRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  init(_ lines: ArraySlice<String>) { self.lines = Array(lines) }
  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    let found = matches(pattern)
    guard found.count == 1 else {
      throw PortfolioIOError.invalid("LLB: \(label) fehlt oder ist mehrdeutig")
    }
    return found[0]
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let found = matches(pattern)
    guard found.count <= 1 else {
      throw PortfolioIOError.invalid("LLB: \(label) ist mehrdeutig")
    }
    return found.first
  }
}

func llbValue(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

func llbDate(_ raw: String) throws -> String {
  let months = [
    "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober",
    "November", "Dezember",
  ]
  let fields = raw.split(separator: " ")
  guard fields.count == 3, let day = Int(fields[0].dropLast()),
    let month = months.firstIndex(of: String(fields[1]))
  else {
    throw PortfolioIOError.invalid("LLB: Ungültiges Valutadatum")
  }
  return try importDate(String(format: "%02d.%02d.", day, month + 1) + fields[2])
}

private struct LLBSecurity {
  let name: String
  let isin: String
  let valor: String

  init(_ rows: LLBRows) throws {
    let indices = rows.lines.indices.filter { rows.lines[$0].hasPrefix("Auftragsnummer ") }
    guard indices.count == 1, let index = indices.first, index + 1 < rows.lines.count else {
      throw PortfolioIOError.invalid("LLB: Wertpapierposition ist mehrdeutig")
    }
    name = rows.lines[index + 1]
    isin = try rows.one(#"^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN")[1]
    valor = try rows.one(#"^Valorennummer ([A-Z0-9]{5,9})$"#, "Valorennummer")[1]
  }

  func register(currency: String, context: ImportContext, preview: inout ImportPreview) throws
    -> Security
  {
    let before = preview.securities.count
    var security = try importSecurity(
      &preview, context, name: name, isin: isin, wkn: valor.count == 6 ? valor : nil,
      currency: currency)
    if preview.securities.count > before {
      security.wkn = valor
      preview.securities[before] = security
    }
    guard security.currency == currency, security.isin == nil || security.isin == isin,
      security.isin == isin || security.wkn == nil || security.wkn == valor
    else {
      throw PortfolioIOError.invalid("LLB: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

struct LLBCash {
  let currency: String
  let amount: Decimal
  let date: String
  let debit: Bool

  init(_ rows: LLBRows) throws {
    let fields = try rows.one(
      #"^Zu Ihren (Lasten|Gunsten) Valuta (\#(llbMonthDay)) ([A-Z]{3}) (\#(llbNumber))$"#,
      "Nettobetrag")
    debit = fields[1] == "Lasten"
    date = try llbDate(fields[2])
    currency = fields[3]
    amount = try llbValue(fields[4])
    guard amount > 0 else {
      throw PortfolioIOError.invalid("LLB: Nettobetrag muss positiv sein")
    }
  }
}

private func llbTrade(
  _ rows: LLBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let heading = try rows.one(llbTradeHeading, "Handelsrichtung")
  let bought = heading[1] == "Kauf"
  let settlement = try LLBCash(rows)
  guard settlement.debit == bought else {
    throw PortfolioIOError.invalid("LLB: Kontobewegung widerspricht der Handelsrichtung")
  }
  let quantity = try rows.one(
    #"^Anzahl / Nominal (?:([A-Z]{3}) )?(\#(llbNumber))$"#, "Handelsmenge")
  let nominal = try llbValue(quantity[2], precision: 8)
  let bond = !quantity[1].isEmpty
  let quote: [String]
  if bond {
    quote = try rows.one(#"^Kurs (\#(llbNumber)) %$"#, "Anleihekurs")
  } else {
    quote = try rows.one(#"^Kurs ([A-Z]{3}) (\#(llbNumber))$"#, "Wertpapierkurs")
  }
  let currency = bond ? quantity[1] : quote[1]
  let shares = bond ? nominal / 100 : nominal
  let price = try llbValue(quote[bond ? 1 : 2], precision: 8)
  let detail = try rows.one(
    #"^Abschlussdatum (\#(llbDay))(?: / ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: [A-Z]+)?)?$"#,
    "Handelsdatum")
  let date = try importDate(detail[1] + (detail[2].isEmpty ? "" : " " + detail[2]))
  let accrued = try rows.optional(
    #"^(Marchzinsen [0-9]+ Tage) ([A-Z]{3}) (\#(llbSigned))$"#, "Marchzinsen")
  let interest = try accrued.map { try llbValue($0[3]) } ?? .zero
  guard shares > 0, price > 0, date.prefix(10) <= settlement.date.prefix(10),
    accrued == nil || (bond && accrued?[2] == currency)
  else {
    throw PortfolioIOError.invalid("LLB: Menge, Wertstellung oder Marchzinsen sind widersprüchlich")
  }
  let units = try llbUnits(
    rows, settlement: settlement, securityCurrency: currency, accrued: interest,
    quotedGross: rounded(shares * price), trade: true)
  let order = try rows.one(#"^(Auftragsnummer .+)$"#, "Auftragsnummer")[1]
  let note = order + (accrued.map { " | " + $0[1] + ": " + $0[3] + " " + $0[2] } ?? "")
  let security = try LLBSecurity(rows).register(
    currency: currency, context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: date,
    amount: decimalString(settlement.amount), currency: settlement.currency,
    shares: decimalString(shares),
    securityID: security.id, units: units, note: note)
}

private func llbDividend(
  _ rows: LLBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let settlement = try LLBCash(rows)
  let end = rows.lines.indices.filter {
    rows.lines[$0].hasPrefix("Den Betrag haben wir gutgeschrieben")
  }
  guard !settlement.debit, end.count == 1, let index = end.first else {
    throw PortfolioIOError.invalid("LLB: Dividendenzahlung ist nicht eindeutig")
  }
  let detail = LLBRows(rows.lines[...index])
  let payment = try detail.one(
    #"^Zahlungswert ([A-Z]{3}) (\#(llbNumber))(?: pro Stück)?$"#, "Ertrag je Anteil")
  let quantity = try detail.one(
    #"^Ihr Bestand per \#(llbDay) (\#(llbNumber)) Stück$"#, "Bestand")
  let shares = try llbValue(quantity[1], precision: 8)
  guard shares > 0 else {
    throw PortfolioIOError.invalid("LLB: Dividendenbestand muss positiv sein")
  }
  let units = try llbUnits(detail, settlement: settlement, securityCurrency: payment[1])
  let order = try detail.one(#"^(Auftragsnummer .+)$"#, "Auftragsnummer")[1]
  let exDate = try detail.optional(#"^Ex-Datum (\#(llbDay))$"#, "Ex-Datum")
  let security = try LLBSecurity(detail).register(
    currency: payment[1], context: context, preview: &preview)
  try appendImportTransaction(
    &preview, context, type: "DIVIDENDS", date: settlement.date,
    amount: decimalString(settlement.amount), currency: settlement.currency,
    shares: decimalString(shares),
    securityID: security.id, units: units, note: order)
  if let exDate {
    let date = try importDate(exDate[1])
    guard date <= settlement.date else {
      throw PortfolioIOError.invalid("LLB: Ex-Tag liegt nach der Auszahlung")
    }
    preview.transactions[preview.transactions.count - 1].exDate = date
  }
}

private func llbFixedDeposit(_ rows: LLBRows, preview: inout ImportPreview) throws {
  _ = try rows.one(#"^Festgeldanlage$"#, "Festgeldanlage")
  let debit = try LLBCash(rows)
  let investment = try rows.one(#"^Anlagebetrag ([A-Z]{3}) (\#(llbNumber))$"#, "Anlagebetrag")
  let period = try rows.one(#"^Laufzeit (\#(llbDay)) - (\#(llbDay))$"#, "Laufzeit")
  guard debit.debit, investment[1] == debit.currency, try llbValue(investment[2]) == debit.amount,
    try importDate(period[1]) == debit.date, try importDate(period[2]) > debit.date
  else { throw PortfolioIOError.invalid("LLB: Festgeldanlage und Belastung widersprechen sich") }
  preview.skippedItems = [
    ImportSkippedItem(
      reason: "Buchung wird nicht unterstützt bzw. benötigt.", date: debit.date,
      amount: decimalString(debit.amount), currency: debit.currency, shares: "0")
  ]
  preview.warnings.append("Die Festgeldanlage wird wie in Portfolio Performance ohne Buchung übersprungen.")
}
