import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let llbShortDay = #"[0-9]{2}\.[0-9]{2}\."#

private struct LLBStatementItem {
  let group: Int
  let type: String
  let date: String
  let amount: Decimal
  let note: String
}

func llbStatement(
  _ rows: LLBRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let headers = rows.matches(#"^Kontoauszug in ([A-Z]{3}) (\#(llbDay)) - (\#(llbDay))$"#)
  let accounts = Set(rows.matches(#"^Kontonummer (.+)$"#).map { $0[1] })
  let pages = rows.matches(#"(?:^| )Seite ([0-9]+)/([0-9]+)$"#)
  guard let header = headers.first, headers.allSatisfy({ $0[1...] == header[1...] }),
    accounts.count == 1,
    (pages.isEmpty && headers.count == 1)
      || (pages.count == headers.count
        && pages.enumerated().allSatisfy {
          Int($0.element[1]) == $0.offset + 1 && Int($0.element[2]) == pages.count
        }),
    header[2].suffix(4) == header[3].suffix(4)
  else { throw PortfolioIOError.invalid("LLB: Konto, Auszugszeitraum oder Seitenfolge ist unklar") }
  let currency = header[1]
  let year = String(header[2].suffix(4))
  let from = try importDate(header[2])
  let to = try importDate(header[3])
  let opening = try rows.one(#"^\#(llbShortDay) Saldovortrag (\#(llbSigned))$"#, "Saldovortrag")
  let closing = try rows.one(#"^Saldo per (\#(llbDay)) (\#(llbSigned))$"#, "Endsaldo")
  let turnover = try rows.one(#"^Umsatz (\#(llbNumber)) (\#(llbNumber))$"#, "Auszugsumsatz")
  let pattern = #"^(\#(llbShortDay)) (.+?) (\#(llbShortDay)) (\#(llbNumber)) (\#(llbSigned))$"#
  let bookingIndices = rows.lines.indices.filter {
    regexFirst(rows.lines[$0], #"^\#(llbShortDay) [^0-9]"#) != nil
      && !rows.lines[$0].contains("Saldovortrag")
  }
  guard !bookingIndices.isEmpty, closing[1] == header[3], from <= to else {
    throw PortfolioIOError.invalid("LLB: Buchungen oder Saldozeitraum fehlen")
  }

  var balance = try llbValue(opening[1])
  var debits = Decimal.zero
  var credits = Decimal.zero
  var items: [LLBStatementItem] = []
  for (offset, index) in bookingIndices.enumerated() {
    let stop = offset + 1 < bookingIndices.count ? bookingIndices[offset + 1] : rows.lines.count
    let suffix = rows.lines[(index + 1)..<stop].prefix {
      !$0.hasPrefix("Saldo per ") && !$0.hasPrefix("Kontoauszug in ")
    }
    guard let row = regexFirst(rows.lines[index], pattern) else {
      throw PortfolioIOError.invalid("LLB: Auszug enthält eine unlesbare Buchungszeile")
    }
    let date = try importDate(row[3] + year)
    let bookingDate = try importDate(row[1] + year)
    let amount = try llbValue(row[4])
    guard from <= bookingDate, bookingDate <= to, amount > 0 else {
      throw PortfolioIOError.invalid(
        "LLB: Auszug enthält ein unplausibles Datum oder einen leeren Betrag")
    }
    let item = try llbStatementItem(row[2], date: date, amount: amount, suffix: LLBRows(suffix))
    let debit = item.type == "FEES"
    balance += debit ? -amount : amount
    if debit { debits += amount } else { credits += amount }
    guard try balance == llbValue(row[5]) else {
      throw PortfolioIOError.invalid(
        "LLB: Auszug stimmt nicht mit dem gedruckten Zwischensaldo überein")
    }
    items.append(item)
  }
  guard try balance == llbValue(closing[2]), try debits == llbValue(turnover[1]),
    try credits == llbValue(turnover[2])
  else {
    throw PortfolioIOError.invalid(
      "LLB: Saldo oder Umsatz stimmt nicht mit der Auszugssumme überein")
  }

  // The original parser outputs transaction groups in parser block order.
  for group in 0...4 {
    for item in items where item.group == group {
      try appendImportTransaction(
        &preview, context, type: item.type, date: item.date, amount: decimalString(item.amount),
        currency: currency, note: item.note)
    }
  }
}

private func llbStatementItem(
  _ label: String, date: String, amount: Decimal, suffix: LLBRows
) throws -> LLBStatementItem {
  let reference = try suffix.one(#"^(Auftragsnummer: .+)$"#, "Auszugsreferenz")[1]
  let group: Int
  let type: String
  let note: String
  if label == "Gutschrift" {
    group = 0
    type = "DEPOSIT"
    note = reference
  } else if label.hasPrefix("E-Banking Kontoübertrag") {
    group = 1
    type = "DEPOSIT"
    note = reference + " | E-Banking Kontoübertrag"
  } else if label == "Gebühren" {
    group = 2
    type = "FEES"
    let detail = try suffix.one(#"^(.+[Gg]ebühr)$"#, "Gebührenbezeichnung")[1]
    note = reference + " | " + detail
  } else if label.hasPrefix("Zinszahlung ") {
    group = 3
    type = "INTEREST"
    note = reference + " | " + label
  } else if label == "Abschluss" {
    let day = try suffix.one(#"^Per (\#(llbMonthDay))$"#, "Abschlussdatum")[1]
    let period = try suffix.one(
      #"^Abrechnungsperiode (\#(llbDay))-(\#(llbDay))$"#, "Abrechnungsperiode")
    let interest = try suffix.one(#"^Habenzins (\#(llbNumber))$"#, "Habenzins")[1]
    guard try llbDate(day) == date, try importDate(period[2]) == date,
      try importDate(period[1]) <= date, try llbValue(interest) == amount
    else { throw PortfolioIOError.invalid("LLB: Zinsabschluss widerspricht der Kontobuchung") }
    group = 4
    type = "INTEREST"
    note = period[1] + " - " + period[2]
  } else {
    throw PortfolioIOError.invalid(
      "LLB: Auszug enthält eine nicht zugeordnete Wertpapier- oder Geldbewegung")
  }
  return LLBStatementItem(group: group, type: type, date: date, amount: amount, note: note)
}
