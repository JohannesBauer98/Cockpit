import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func raiffeisenDepotFee(_ rows: RaiffeisenRows, context: ImportContext, result: inout ImportPreview)
  throws
{
  let cash = try raiffeisenCash(rows)
  let period = try rows.one(
    #"^Für den Zeitraum vom (\#(raiffeisenDayPattern) bis \#(raiffeisenDayPattern)) haben wir Ihnen folgende Gebühr belastet:$"#,
    "Gebührenzeitraum")[1]
  let base = try rows.one(#"^Depotgebühr CHF (\#(raiffeisenNumber))$"#, "Depotgebühr")[1]
  let tax = try rows.one(
    #"^MWST \#(raiffeisenNumber)% CHF (\#(raiffeisenNumber))$"#, "Mehrwertsteuer")[1]
  let reference = try rows.one(#"^Unsere Referenz: ([0-9]+) "#, "Referenz")[1]
  guard cash.debit, cash.currency == "CHF", let date = cash.date,
    try decimalValue(raiffeisenAmount(base)) + decimalValue(raiffeisenAmount(tax))
      == decimalValue(cash.amount)
  else {
    throw PortfolioIOError.invalid("Raiffeisen: Depotgebühr stimmt nicht mit der Belastung überein")
  }
  try appendImportTransaction(
    &result, context, type: "FEES", date: importDate(date), amount: cash.amount, currency: "CHF",
    note: "Ref.-Nr.: " + reference + " | " + period)
}

func raiffeisenDepotStatement(
  _ rows: RaiffeisenRows, context: ImportContext, result: inout ImportPreview
) throws {
  let headers = rows.matches(#"^Auszug [0-9]+/[0-9]+ vom [0-9]{2}\.[0-9]{2}\.([0-9]{4})$"#)
  guard let year = headers.first?[1], headers.allSatisfy({ $0[1] == year }) else {
    throw PortfolioIOError.invalid("Raiffeisen: Auszugsjahr ist nicht eindeutig")
  }
  var interests: [String] = []
  var skipped = false
  for line in rows.lines where regexFirst(line, #"^[0-9]{2}\.[0-9]{2} "#) != nil {
    if let row = regexFirst(
      line, #"^([0-9]{2}\.[0-9]{2}) Gutschrift [0-9]{4} (\#(raiffeisenNumber))$"#)
    {
      try appendImportTransaction(
        &result, context, type: "DEPOSIT", date: importDate(row[1] + "." + year),
        amount: raiffeisenAmount(row[2]), currency: "EUR", note: "Gutschrift")
    } else if let row = regexFirst(
      line, #"^[0-9]{2}\.[0-9]{2} Abschluss per (\#(raiffeisenDayPattern))$"#)
    {
      interests.append(row[1])
    } else if regexFirst(line, #"^[0-9]{2}\.[0-9]{2} (?:Wertpapier-Abrechnung|Abrechnung Steuer) "#)
      != nil
    {
      skipped = true
    } else {
      throw PortfolioIOError.invalid(
        "Raiffeisen: Auszug enthält eine nicht zugeordnete Geldbewegung")
    }
  }
  let amounts = rows.matches(
    #"^\#(raiffeisenNumber) % p\.a\. Habenzinsen .+ (\#(raiffeisenNumber))$"#)
  guard interests.count == amounts.count, interests.count <= 1 else {
    throw PortfolioIOError.invalid("Raiffeisen: Habenzinsen sind nicht eindeutig zugeordnet")
  }
  if let date = interests.first, let amount = amounts.first {
    try appendImportTransaction(
      &result, context, type: "INTEREST", date: importDate(date),
      amount: raiffeisenAmount(amount[1]), currency: "EUR")
  }
  guard !result.transactions.isEmpty else {
    throw PortfolioIOError.invalid("Raiffeisen: Auszug enthält keine unterstützten Buchungen")
  }
  if skipped {
    result.warnings.append(
      "Wertpapier- und Steuerabrechnungen aus dem Depotauszug werden wie in PP anhand ihrer Einzelbelege übernommen."
    )
  }
}
