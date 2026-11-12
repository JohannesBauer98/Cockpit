import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendDABStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws
{
  guard dabFirst(text, #"^(?:Verm.gensstatus|Verm.gensbericht|Kontoauszug)(?: |$)"#) != nil else {
    throw dabInvalid("Unbekannter Belegtyp.")
  }
  let statement = dabFirst(text, #"^Kontoauszug DAB Verrechnungskonto "#) != nil
  let shortYear = #"[0-9]{2}\.[0-9]{2}\.[0-9]{2}"#
  let shortDay = #"[0-9]{2}\.[0-9]{2}\."#
  let headerCurrencies = Set(
    dabMatches(
      text, #"^Verrechnungskonto .* nach Buchungsdatum ([A-Z]{3})$"#
    ).map { $0[1] })
  guard headerCurrencies.count <= 1 else {
    throw dabInvalid("Auszug enthält verschiedene Währungen. Bitte nach Konto trennen.")
  }
  let statementYear: String?
  let statementCurrency: String?
  if statement {
    let year = try dabOne(text, "^\(shortDay)([0-9]{4})$", "Kontoauszugsjahr")
    let opening = try dabOne(
      text, "^\(shortDay) Alter Kontostand: ([A-Z]{3}) [0-9.,]+[+-]$", "Alter Kontostand")
    statementYear = year[1]
    statementCurrency = opening[1]
  } else {
    statementYear = nil
    statementCurrency = nil
  }

  struct Row {
    let type: String
    let day: String
    let amount: String
    let currency: String
    let note: String?
  }
  var deposits: [Row] = []
  var removals: [Row] = []
  var fees: [Row] = []
  var interest: [Row] = []
  func longDay(_ date: String) -> String {
    let digits = date.suffix(2)
    // The Original short-year format maps the demonstrated bank statements
    // into the 2000s; non-corpus eras cannot be inferred from a two-digit year.
    return String(date.dropLast(2)) + "20" + digits
  }

  if let currency = headerCurrencies.first {
    for row in dabMatches(
      text, "^(SEPA-Gutschrift|SEPA-Lastschrift) (?!.*Lastschrift).* (\(shortYear)) ([0-9.,]+)$")
    {
      deposits.append(
        .init(
          type: "DEPOSIT", day: longDay(row[2]), amount: row[3], currency: currency, note: row[1]))
    }
    for row in dabMatches(
      text, "^(SEPA-.berweisung|SEPA-Dauerauftrag) .* (\(shortYear)) ([0-9.,]+)$")
    {
      removals.append(
        .init(
          type: "REMOVAL", day: longDay(row[2]), amount: row[3], currency: currency, note: row[1]))
    }
    for row in dabMatches(text, "^Belastung (.*) (\(shortYear)) ([0-9.,]+)$") {
      fees.append(
        .init(type: "FEES", day: longDay(row[2]), amount: row[3], currency: currency, note: row[1]))
    }
    for row in dabMatches(
      text, "^SEPA-Lastschrift Lastschrift (Managementgeb.hr) (\(shortYear)) ([0-9.,]+)$")
    {
      fees.append(
        .init(type: "FEES", day: longDay(row[2]), amount: row[3], currency: currency, note: row[1]))
    }
  }
  for row in dabMatches(
    text, "^\(dabDay) (\(dabDay)) (SEPA-.berweisung) .* (-?)([0-9.,]+) ([A-Z]{3})$")
  {
    let item = Row(
      type: row[3].isEmpty ? "DEPOSIT" : "REMOVAL",
      day: row[1], amount: row[4], currency: row[5], note: row[2])
    if row[3].isEmpty { deposits.append(item) } else { removals.append(item) }
  }
  for row in dabMatches(text, "^\(dabDay) (\(dabDay)) (Sollzinsen) -([0-9.,]+) ([A-Z]{3})$") {
    interest.append(
      .init(type: "INTEREST_CHARGE", day: row[1], amount: row[3], currency: row[4], note: row[2]))
  }
  if let year = statementYear, let currency = statementCurrency {
    for row in dabMatches(
      text, "^\(shortDay) (\(shortDay)) (verm.genswirksame Leistung) ([0-9.,]+)\\+$")
    {
      deposits.append(
        .init(type: "DEPOSIT", day: row[1] + year, amount: row[3], currency: currency, note: row[2])
      )
    }
    for row in dabMatches(text, "^\(shortDay) (\(shortDay)) (SEPA-.berweisung) ([0-9.,]+)-$") {
      removals.append(
        .init(type: "REMOVAL", day: row[1] + year, amount: row[3], currency: currency, note: row[2])
      )
    }
    let lines = text.components(separatedBy: "\n")
    for (index, line) in lines.enumerated() {
      if let row = regexFirst(line, "^\(shortDay) (\(shortDay)) Verwalterpreis ([0-9.,]+)-$") {
        let following = lines.dropFirst(index + 1).prefix(8)
        guard let note = following.compactMap({ regexFirst($0, #"^(.*) End to End-"#)?[1] }).first
        else {
          throw dabInvalid("Verwalterpreis ohne eindeutigen Buchungstext.")
        }
        if note.hasPrefix("Ginmon Gebuehrenrechnung") || note.hasPrefix("Ginmon Gebührenrechnung") {
          throw dabInvalid("Verwalterpreis benötigt die separate Ginmon-Gebührenrechnung.")
        }
        fees.append(
          .init(type: "FEES", day: row[1] + year, amount: row[2], currency: currency, note: note))
      }
    }
    if dabFirst(text, "^\(shortDay) \(shortDay) Wertpapier(?:kauf|verkauf) ") != nil {
      throw dabInvalid("Kontoauszugs-Wertpapiergeschäft ohne vollständige Wertpapierabrechnung.")
    }
  }
  let rows = deposits + removals + fees + interest
  if let currency = statementCurrency {
    let opening = try dabOne(
      text, "^\(shortDay) Alter Kontostand: \(currency) ([0-9.,]+)([+-])$", "Alter Kontostand")
    let closing = try dabOne(
      text, "^\(shortDay) Neuer Kontostand: \(currency) ([0-9.,]+)([+-])$", "Neuer Kontostand")
    let initial = try dabAmount(opening[1]) * (opening[2] == "-" ? -1 : 1)
    let final = try dabAmount(closing[1]) * (closing[2] == "-" ? -1 : 1)
    let posted = try rows.reduce(Decimal.zero) { value, row in
      let amount = try dabAmount(row.amount)
      return value + (row.type == "DEPOSIT" ? amount : -amount)
    }
    guard initial + posted == final else {
      throw dabInvalid("Die erfassten Buchungen stimmen nicht mit den Kontoständen überein.")
    }
  }
  guard Set(rows.map(\.currency)).count <= 1 else {
    throw dabInvalid("Auszug enthält verschiedene Buchungswährungen. Bitte nach Konto trennen.")
  }
  for row in rows {
    try Task.checkCancellation()
    try appendImportTransaction(
      &result, context, type: row.type, date: try importDate(row.day),
      amount: decimalString(try dabAmount(row.amount)), currency: row.currency, note: row.note)
  }
  if dabFirst(text, "^\(dabDay) \(dabDay) (?:Ertrag|Wertpapierkauf|Wertpapierverkauf) ") != nil {
    result.warnings.append(
      "DAB: Der Vermögensbericht enthält Wertpapier- oder Ertragszeilen. Dafür werden wie in PP die Einzelbelege benötigt."
    )
  }
}
