import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on RenaultBankDirektPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let renaultSource = "Renault Bank direkt"
let renaultShortDay = #"[0-9]{2}\.[0-9]{2}\."#
let renaultDay = #"\#(renaultShortDay)[0-9]{4}"#
let renaultNumber = #"[0-9][0-9.,]*"#
private let renaultStatementTitle = #"(?i)\bKontoauszug (?:Nr\.|Tagesgeld\b)"#
private let renaultTable =
  #"^Datum Informationen Referenz Betrag in ([A-Z]{3}) Valuta Kontostand in ([A-Z]{3})$"#
private let renaultAccount = #"^([A-Z]{3})-Konto Kontonummer [0-9 ]+$"#

func isRenaultBankDirektDocument(_ raw: String) -> Bool {
  let rows = RenaultRows(raw)
  return rows.has(#"^(?:305 200 37$|Renault Bank direkt\b)|\bBIC:?\s+(?:RCIDDE3NPAY|RCNOATW1)\b"#)
    && rows.has(renaultStatementTitle)
}

func parseRenaultBankDirektPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: renaultSource)
  do {
    let rows = RenaultRows(raw)
    let modern = rows.has(renaultTable)
    let short = rows.has(renaultAccount)
    let legacy = rows.lines.contains { renaultCompact($0).hasPrefix("ALTERKONTOSTANDVOM") }
    guard [modern, short, legacy].filter({ $0 }).count == 1 else {
      throw renaultError("Kontoauszugslayout ist mehrdeutig oder unbekannt")
    }
    let statement =
      modern
      ? try renaultFullDateStatement(rows, tablePattern: renaultTable)
      : try renaultShortDateStatement(rows, accountPattern: renaultAccount, legacy: legacy)
    for booking in statement.bookings.sorted(by: { $0.order < $1.order }) {
      try appendImportTransaction(
        &preview, context, type: booking.type, date: booking.date,
        amount: decimalString(booking.amount), currency: statement.currency, units: booking.units,
        note: booking.note)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: renaultSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct RenaultRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in
      regexFirst(line, pattern).map { (index, $0) }
    }
    guard matches.count == 1, let match = matches.first else {
      throw renaultError("\(label) fehlt oder ist mehrdeutig")
    }
    return match
  }

  func verifyPages(_ pattern: String) throws {
    let pages = lines.compactMap { regexFirst($0, pattern) }
    guard !pages.isEmpty,
      pages.enumerated().allSatisfy({
        Int($0.element[1]) == $0.offset + 1 && Int($0.element[2]) == pages.count
      })
    else { throw renaultError("Seitenfolge ist unvollständig oder mehrdeutig") }
  }
}

struct RenaultBooking {
  let type: String
  let date: String
  let amount: Decimal
  let note: String?
  var units: [TransactionUnit] = []
  var order: Int = 0
}

func renaultError(_ message: String) -> PortfolioIOError {
  .invalid("Renault Bank direkt: " + message)
}

func renaultAmount(_ raw: String) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func renaultCompact(_ row: String) -> String {
  row.filter { !$0.isWhitespace && $0 != "_" }
}

private struct RenaultShortBalance {
  let index: Int
  let date: String?
  let amount: Decimal
  let currency: String?
}

private func renaultShortDateStatement(
  _ rows: RenaultRows, accountPattern: String, legacy: Bool
) throws -> (currency: String, bookings: [RenaultBooking]) {
  let year = try rows.one(
    #"(?i)\bKontoauszug Nr\. ?[0-9]{1,2}/([0-9]{4})\b"#, label: "Auszugsjahr"
  ).fields[1]
  let opening = try renaultShortBalance(rows, old: true, legacy: legacy)
  let closing = try renaultShortBalance(rows, old: false, legacy: legacy)
  let currency: String
  if legacy {
    guard let printedCurrency = opening.currency, closing.currency == printedCurrency else {
      throw renaultError("Währung der Salden stimmt nicht überein")
    }
    _ = try rows.one(#"^Seite 1$"#, label: "Seitenangabe")
    currency = printedCurrency
  } else {
    try rows.verifyPages(#"\bBlatt ([0-9]+) von ([0-9]+)$"#)
    currency = try rows.one(accountPattern, label: "Kontowährung").fields[1]
  }
  guard opening.index < closing.index, let closingDate = closing.date,
    closingDate.hasPrefix(year + "-"), opening.date.map({ $0 <= closingDate }) ?? true
  else { throw renaultError("Auszugszeitraum lässt sich den Salden nicht zuordnen") }

  let rowIndices = rows.lines.indices.filter {
    regexFirst(rows.lines[$0], #"^\#(renaultShortDay) "#) != nil
  }
  guard !rowIndices.isEmpty, rowIndices.allSatisfy({ opening.index < $0 && $0 < closing.index })
  else { throw renaultError("Buchungen lassen sich den Salden nicht zuordnen") }

  let bookings = try rowIndices.enumerated().map { offset, index in
    let end = offset + 1 < rowIndices.count ? rowIndices[offset + 1] : closing.index
    let booking = try renaultShortBooking(
      rows.lines[index], details: rows.lines[(index + 1)..<end], year: year, legacy: legacy)
    guard booking.date <= closingDate, opening.date.map({ $0 <= booking.date }) ?? true else {
      throw renaultError("Buchungstag liegt außerhalb des Auszugszeitraums")
    }
    return booking
  }
  let movement = bookings.reduce(Decimal.zero) { sum, booking in
    let debit = booking.type == "REMOVAL" || booking.type == "INTEREST_CHARGE"
    return sum + (debit ? -booking.amount : booking.amount)
  }
  guard opening.amount + movement == closing.amount else {
    throw renaultError("Buchungen stimmen nicht mit dem Kontostand überein")
  }
  return (currency, bookings)
}

private func renaultShortBalance(
  _ rows: RenaultRows, old: Bool, legacy: Bool
) throws -> RenaultShortBalance {
  if legacy {
    let prefix = old ? "ALTER" : "NEUER"
    let pattern =
      #"^\#(prefix)KONTOSTANDVOM(\#(renaultDay))IN([A-Z]{3})(\#(renaultNumber))([+-])$"#
    let matches = rows.lines.enumerated().compactMap { index, line in
      regexFirst(renaultCompact(line), pattern).map { (index, $0) }
    }
    guard matches.count == 1, let (index, fields) = matches.first else {
      throw renaultError("Gedruckter Kontostand fehlt oder ist mehrdeutig")
    }
    let amount = try renaultAmount(fields[3])
    return RenaultShortBalance(
      index: index, date: try importDate(fields[1]), amount: fields[4] == "-" ? -amount : amount,
      currency: fields[2])
  }
  let prefix = old ? "alter" : "neuer"
  let (index, fields) = try rows.one(
    #"^\#(prefix) Kontostand(?: vom (\#(renaultDay)))? (\#(renaultNumber)) ([HS])$"#,
    label: prefix + " Kontostand")
  let date = fields[1].isEmpty ? nil : try importDate(fields[1])
  let amount = try renaultAmount(fields[2])
  return RenaultShortBalance(
    index: index, date: date, amount: fields[3] == "S" ? -amount : amount, currency: nil)
}

private func renaultShortBooking(
  _ row: String, details: ArraySlice<String>, year: String, legacy: Bool
) throws -> RenaultBooking {
  let pattern =
    legacy
    ? #"^(\#(renaultShortDay)) (?:Wertstellung: \#(renaultShortDay) )?(.+?) (\#(renaultNumber))([+-])$"#
    : #"^(\#(renaultShortDay)) \#(renaultShortDay) (.+?) (\#(renaultNumber)) ([HS])$"#
  guard let fields = regexFirst(row, pattern) else {
    throw renaultError("Buchungszeile ist nicht eindeutig lesbar")
  }
  let label = fields[2]
  if label.hasPrefix("Storno ") {
    throw renaultError("Storno benötigt die ursprüngliche Buchung")
  }
  if regexFirst(label, #"^(?:Kapitalertrag[s]?steuer|Solid\.-Zuschlag|Kirchensteuer) aus\b"#) != nil
  {
    throw renaultError("Steuer im Abschluss würde im Originalimport doppelt abgezogen")
  }
  // Renault sometimes prints February 30 as the value date. Use the booking date.
  let date = try importDate(fields[1] + year)
  let amount = try renaultAmount(fields[3])
  let debit = fields[4] == "-" || fields[4] == "S"
  let isInterest = legacy ? label == "Zinsen/Kontoführung" : label.hasPrefix("Abschluss")
  if isInterest {
    let periods = details.compactMap {
      regexFirst($0, #"^Abschluss vom (\#(renaultDay) bis \#(renaultDay))(?: .*)?$"#)
    }
    guard periods.count <= 1 else { throw renaultError("Zinszeitraum ist mehrdeutig") }
    return RenaultBooking(
      type: debit ? "INTEREST_CHARGE" : "INTEREST", date: date, amount: amount,
      note: legacy ? label : periods.first?[1], order: 1)
  }
  let transfers =
    legacy
    ? #"(?:Überweisung|Gutschrift)"#
    : #"^(?:Überweisung(?:sgutschr\.?|sauftrag)?|Dauerauftragsgutschr\.?|Umbuchung)$"#
  guard regexFirst(label, transfers) != nil else {
    throw renaultError("Kontoauszug enthält eine nicht unterstützte Buchungsart")
  }
  return RenaultBooking(
    type: debit ? "REMOVAL" : "DEPOSIT", date: date, amount: amount,
    note: legacy ? label : nil)
}
