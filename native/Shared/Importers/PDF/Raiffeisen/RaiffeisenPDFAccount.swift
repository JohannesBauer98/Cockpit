import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on RaiffeisenBankgruppePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct RaiffeisenAccountRow {
  let bookingDay: String
  let valueDay: String
  let label: String
  let amount: Decimal
  let credit: Bool
  let details: ArraySlice<String>

  init(_ columns: [String], details: ArraySlice<String>) throws {
    bookingDay = columns[1]
    valueDay = columns[2]
    label = columns[3]
    amount = decimalValue(try raiffeisenAmount(columns[4], forceGerman: true))
    credit = columns[5] == "H"
    self.details = details
  }

  var movement: Decimal { credit ? amount : -amount }
}

func raiffeisenAccountStatement(
  _ rows: RaiffeisenRows, context: ImportContext, result: inout ImportPreview
) throws {
  let accounts = rows.matches(#"^([A-Z]{3})-Konto Kontonummer ([0-9 ]+)$"#)
  let headers = rows.matches(#"^(?:.+ )?Kontoauszug Nr\. ([0-9]+)/(20[0-9]{2})$"#)
  let pages = rows.matches(
    #"^erstellt am \#(raiffeisenDayPattern) [0-9]{2}:[0-9]{2} Blatt ([0-9]+) von ([0-9]+)$"#)
  guard let account = accounts.first, account[1] == "EUR",
    accounts.allSatisfy({ $0[1...] == account[1...] }),
    let header = headers.first, headers.allSatisfy({ $0[1...] == header[1...] }),
    let lastPage = pages.first.flatMap({ Int($0[2]) }), lastPage == pages.count,
    pages.enumerated().allSatisfy({
      Int($0.element[1]) == $0.offset + 1 && Int($0.element[2]) == lastPage
    }),
    accounts.count == pages.count, headers.count == pages.count
  else {
    throw PortfolioIOError.invalid(
      "Raiffeisen: Kontonummer, Auszugsnummer oder Seitenfolge ist nicht eindeutig")
  }

  func balance(_ label: String) throws -> Decimal {
    let fields = try rows.one(
      #"^\#(label) Kontostand(?: vom \#(raiffeisenDayPattern))? (\#(raiffeisenNumber)) ([HS])$"#,
      label + " Kontostand")
    let amount = decimalValue(try raiffeisenAmount(fields[1], forceGerman: true))
    return fields[2] == "H" ? amount : -amount
  }

  let rowPattern =
    #"^([0-9]{2}\.[0-9]{2}\.) ([0-9]{2}\.[0-9]{2}\.) (.+?) (\#(raiffeisenNumber)) ([SH])$"#
  let rowIndices = rows.lines.indices.filter {
    regexFirst(rows.lines[$0], #"^[0-9]{2}\.[0-9]{2}\. [0-9]{2}\.[0-9]{2}\. "#) != nil
  }
  let bookings = try rowIndices.enumerated().map { offset, index in
    guard let columns = regexFirst(rows.lines[index], rowPattern) else {
      throw PortfolioIOError.invalid("Raiffeisen: Kontoauszug enthält eine nicht lesbare Buchung")
    }
    let end = offset + 1 < rowIndices.count ? rowIndices[offset + 1] : rows.lines.count
    return try RaiffeisenAccountRow(columns, details: rows.lines[(index + 1)..<end])
  }
  let start = try balance("alter")
  let end = try balance("neuer")
  guard !bookings.isEmpty, start + bookings.reduce(Decimal.zero, { $0 + $1.movement }) == end
  else {
    throw PortfolioIOError.invalid("Raiffeisen: Buchungen stimmen nicht mit dem Kontostand überein")
  }

  func date(_ row: RaiffeisenAccountRow) throws -> String {
    let month = Int(row.valueDay.dropFirst(3).prefix(2)) ?? 0
    let year = Int(header[2]) ?? 0
    return try importDate(row.valueDay + String(year + (header[1] == "01" && month < 3 ? 1 : 0)))
  }

  func append(
    _ row: RaiffeisenAccountRow, type: String, amount: Decimal? = nil, note: String? = nil,
    units: [TransactionUnit] = []
  ) throws {
    let value = amount ?? row.amount
    guard value > 0 else {
      throw PortfolioIOError.invalid("Raiffeisen: Kontobuchung ohne positiven Betrag")
    }
    try appendImportTransaction(
      &result, context, type: type, date: date(row), amount: decimalString(value),
      currency: account[1], units: units, note: note)
  }

  let taxPatterns = [#"^Kapitalertrags?steuer "#, #"^Solid\.\-Zuschlag "#, #"^Kirchensteuer "#]
  var refunds: [RaiffeisenAccountRow] = []
  var closures: [RaiffeisenAccountRow] = []
  var taxes: [RaiffeisenAccountRow] = []
  for row in bookings {
    if taxPatterns.contains(where: { regexFirst(row.label, $0) != nil }) {
      taxes.append(row)
    } else if row.label.hasPrefix("Abschluss ") {
      closures.append(row)
    } else if row.label.hasPrefix("Steuererstattung "), row.credit {
      refunds.append(row)
    } else if let note = try raiffeisenAccountNote(row) {
      try append(row, type: row.credit ? "DEPOSIT" : "REMOVAL", note: note)
    } else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Kontoauszug enthält eine nicht zugeordnete Buchungsart")
    }
  }
  for row in refunds {
    let note = row.details.first.flatMap {
      $0.hasPrefix("Steuerausgleich ") ? "Steuerausgleich" : nil
    }
    try append(row, type: "TAX_REFUND", note: note)
  }

  for row in closures {
    if row.label.hasPrefix("Abschluss lt. Anlage ") {
      let positions = taxes.indices.filter {
        taxes[$0].bookingDay == row.bookingDay && taxes[$0].valueDay == row.valueDay
      }
      let units = try taxPatterns.compactMap { pattern -> TransactionUnit? in
        let matches = positions.map { taxes[$0] }.filter { regexFirst($0.label, pattern) != nil }
        guard matches.count <= 1, matches.allSatisfy({ !$0.credit && $0.amount > 0 }) else {
          throw PortfolioIOError.invalid("Raiffeisen: Abschlusssteuern sind nicht eindeutig")
        }
        return matches.first.map {
          TransactionUnit(type: "TAX", amount: decimalString($0.amount), currency: account[1])
        }
      }
      let taxAmount = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
      try append(
        row, type: row.credit ? "INTEREST" : "INTEREST_CHARGE",
        amount: row.amount + (row.credit ? -taxAmount : taxAmount), units: units)
      for index in positions.reversed() { taxes.remove(at: index) }
    } else {
      let charges = row.details.compactMap {
        regexFirst(
          $0,
          #"^(?:Buchungen (?:Online|automatisch)|Kontof.hrungsentgelt) .+ (\#(raiffeisenNumber))([HS])$"#
        )
      }
      let total = try charges.reduce(Decimal.zero) {
        let amount = decimalValue(try raiffeisenAmount($1[1], forceGerman: true))
        return $0 + ($1[2] == "H" ? amount : -amount)
      }
      let note = row.details.first {
        regexFirst($0, #"^Abschluss vom \#(raiffeisenDayPattern) bis \#(raiffeisenDayPattern)$"#)
          != nil
      }
      guard total == row.movement, let note,
        !row.details.contains(where: { $0.contains("Kontoüberziehung") })
      else {
        throw PortfolioIOError.invalid(
          "Raiffeisen: Abschlussentgelte sind nicht vollständig zugeordnet")
      }
      try append(row, type: row.credit ? "FEES_REFUND" : "FEES", note: note)
    }
  }
  guard taxes.isEmpty else {
    throw PortfolioIOError.invalid("Raiffeisen: Steuern ohne zugehörigen Zinsabschluss")
  }
}

private func raiffeisenAccountNote(_ row: RaiffeisenAccountRow) throws -> String? {
  if let card = regexFirst(row.label, #"^(.+) PN:4444$"#) {
    guard row.details.count >= 2,
      row.details[row.details.startIndex + 1].hasPrefix("Umsatz vom ")
    else {
      throw PortfolioIOError.invalid("Raiffeisen: Kartenumsatz ohne Umsatzdetails")
    }
    return card[1].contains("Cashback") ? card[1] : row.details[row.details.startIndex + 1]
  }
  let labels =
    #"^(Einnahmen|Basislastschrift|Dauerauftrag|EURO-UEBERWEISUNG|Gutschrift|Kartenzahlung|Auszahlung|Lohn/Gehalt|Überweisung SEPA|Überweisungsgutschr\.|SEPA-Überweisung|UEBERWEISUNG|Retouren|UEBERTRAG)(?: |$)"#
  guard let label = regexFirst(row.label, labels, options: .caseInsensitive),
    !row.details.prefix(2).contains(where: { $0.hasPrefix("Dividende ") })
  else { return nil }
  let names = [
    "BASISLASTSCHRIFT": "Basislastschrift",
    "DAUERAUFTRAG": "Dauerauftrag",
    "EURO-UEBERWEISUNG": "EURO-Überweisung",
    "GUTSCHRIFT": "Gutschrift",
    "LOHN/GEHALT": "Lohn/Gehalt",
    "ÜBERWEISUNGSGUTSCHR.": "Überweisungsgutschrift",
    "UEBERWEISUNG": "Überweisung",
    "RETOUREN": "Retouren",
    "UEBERTRAG": "Übertrag",
  ]
  return names[label[1].uppercased()] ?? label[1]
}
