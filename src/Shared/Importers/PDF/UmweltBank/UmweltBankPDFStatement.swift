import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statement based on UmweltbankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

func umweltBankStatement(
  _ rows: UmweltBankRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let account = try rows.one(#"^([A-Z]{3})-Konto Kontonummer [0-9 ]+$"#, "Kontonummer")
  let header = try rows.one(#"^.*\bNr\. [0-9]{1,2}/([0-9]{4})$"#, "Auszugsjahr")
  let pages = try rows.one(
    #"^erstellt am \#(umweltBankDay) [0-9]{2}:[0-9]{2} Blatt ([0-9]+) von ([0-9]+)$"#,
    "Seitenangabe")
  guard pages[1] == "1", pages[2] == "1" else {
    throw umweltBankError("Mehrseitiger oder unvollständiger Kontoauszug")
  }

  let old = try umweltBankBalance(rows, prefix: "alter")
  let new = try umweltBankBalance(rows, prefix: "neuer")
  let rowStart = #"^[0-9]{2}\.[0-9]{2}\. [0-9]{2}\.[0-9]{2}\."#
  let indices = rows.lines.indices.filter { regexFirst(rows.lines[$0], rowStart) != nil }
  guard old.index < new.index, old.date < new.date, !indices.isEmpty,
    indices.allSatisfy({ old.index < $0 && $0 < new.index })
  else { throw umweltBankError("Kontobewegungen lassen sich den Salden nicht zuordnen") }

  let rowPattern =
    #"^([0-9]{2}\.[0-9]{2}\.) ([0-9]{2}\.[0-9]{2}\.) (Dauerauftragsgutschr|Effekten) (\#(umweltBankNumber)) ([HS])$"#
  let currency = account[1]
  var movement = Decimal.zero
  for (offset, index) in indices.enumerated() {
    guard let fields = regexFirst(rows.lines[index], rowPattern) else {
      throw umweltBankError("Kontoauszug enthält eine nicht unterstützte Buchungsart")
    }
    let booked = try importDate(fields[1] + header[1])
    _ = try importDate(fields[2] + header[1])
    let amount = try umweltBankAmount(fields[4])
    let debit = fields[5] == "S"
    guard old.date <= booked, booked <= new.date, amount > 0 else {
      throw umweltBankError("Buchungstag oder Betrag liegt außerhalb des Auszugs")
    }
    movement += debit ? -amount : amount

    if fields[3] == "Dauerauftragsgutschr" {
      try appendImportTransaction(
        &preview, context, type: debit ? "REMOVAL" : "DEPOSIT", date: booked,
        amount: decimalString(amount), currency: currency, note: "Dauerauftragsgutschrift")
    } else {
      guard debit else { throw umweltBankError("Effektengutschrift wird nicht unterstützt") }
      let end = offset + 1 < indices.count ? indices[offset + 1] : new.index
      let details = UmweltBankRows(rows.lines[(index + 1)..<end].joined(separator: "\n"))
      try umweltBankStatementBuy(
        details, booked: booked, amount: amount, currency: currency, context: context,
        preview: &preview)
    }
  }
  guard old.amount + movement == new.amount else {
    throw umweltBankError("Buchungen stimmen nicht mit dem Kontostand überein")
  }
}

private func umweltBankBalance(
  _ rows: UmweltBankRows, prefix: String
) throws -> (index: Int, date: String, amount: Decimal) {
  let fields = try rows.one(
    #"^\#(prefix) Kontostand vom (\#(umweltBankDay)) (\#(umweltBankNumber)) ([HS])$"#,
    prefix + " Kontostand")
  let index = rows.lines.firstIndex(of: fields[0])!
  let amount = try umweltBankAmount(fields[2])
  return (index, try importDate(fields[1]), fields[3] == "S" ? -amount : amount)
}

private func umweltBankStatementBuy(
  _ rows: UmweltBankRows, booked: String, amount: Decimal, currency: String,
  context: ImportContext, preview: inout ImportPreview
) throws {
  let id = try rows.one(
    #"^KAUF WKN (\#(umweltBankWKN)) / (\#(umweltBankISIN))$"#, "ISIN und WKN des Kaufs")
  let name = try rows.one(#"^(.+) DEPOTNR\.: [0-9]+$"#, "Wertpapierbezeichnung")[1]
  let trade = try rows.one(
    #"^HANDELSTAG (\#(umweltBankDay)) MENGE (\#(umweltBankNumber))$"#,
    "Handelstag und Stückzahl")
  let date = try importDate(trade[1])
  let shares = try umweltBankAmount(trade[2], precision: 8)
  guard date <= booked, shares > 0 else {
    throw umweltBankError("Handelstag oder Stückzahl passt nicht zur Buchung")
  }
  let order = try rows.optional(
    #"^KURS \#(umweltBankNumber) AUFTRAGSNR\. (.+)$"#, "Auftragsnummer")?[1]
  try umweltBankBuyPosition(
    name: name, isin: id[2], wkn: id[1], currency: currency, date: date, shares: shares,
    amount: amount, note: order.map { "Auftragsnummer " + $0 }, context: context,
    preview: &preview)
}
