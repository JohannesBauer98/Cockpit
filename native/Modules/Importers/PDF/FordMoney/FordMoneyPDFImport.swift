import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Savings account statement based on FordMoneyPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let fordStatementHeading = #"^Tagesgeld Kontoauszug ([0-9]{2}) / ([0-9]{4})$"#
private let fordDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let fordAmount = #"[0-9.,]+"#
private let fordTax = #"Kapitalertrags?steuer|Solidaritätszuschlag|Kirchensteuer"#

func isFordMoneyDocument(_ text: String) -> Bool {
  regexFirst(text, #"^[ \t]*Ford Bank GmbH[ \t]*$"#, options: .anchorsMatchLines) != nil
    && regexFirst(text, #"^[ \t]*Tagesgeld Kontoauszug(?:[ \t]|$)"#, options: .anchorsMatchLines)
      != nil
}

func parseFordMoneyPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let source = "Ford Bank GmbH / Ford Money"
  var result = ImportPreview(source: source)
  do {
    let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let text = lines.joined(separator: "\n")
    let headings = lines.compactMap { regexFirst($0, fordStatementHeading) }
    let currencies = lines.compactMap { regexFirst($0, #"^datum datum in ([A-Z]{3})$"#) }
    guard isFordMoneyDocument(text), headings.count == 1, currencies.map({ $0[1] }) == ["EUR"],
      let month = Int(headings[0][1]), (1...12).contains(month)
    else {
      throw PortfolioIOError.invalid("Ford Money: eindeutiger EUR-Tagesgeldkontoauszug fehlt")
    }

    let rowStart = #"^[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{2,4}(?: |$)"#
    let rowPattern =
      #"^(\#(fordDay)) (\#(fordDay)) (Gutschrift|Überweisung|Abschluss|\#(fordTax)) (-?\#(fordAmount))$"#
    let periodMonth = headings[0][1] + "." + headings[0][2]
    var interestRows: [FordStatementRow] = []
    var taxRows: [FordStatementRow] = []
    for line in lines where regexFirst(line, rowStart) != nil {
      try Task.checkCancellation()
      guard let fields = regexFirst(line, rowPattern), fields[1].hasSuffix(periodMonth) else {
        throw PortfolioIOError.invalid("Ford Money: unbekannte oder periodenfremde Buchungszeile")
      }
      _ = try importDate(fields[2])
      let row = try FordStatementRow(day: fields[1], label: fields[3], amount: fields[4])
      switch row.label {
      case "Gutschrift", "Überweisung":
        try appendImportTransaction(
          &result, context, type: row.amount < 0 ? "REMOVAL" : "DEPOSIT",
          date: row.date, amount: decimalString(abs(row.amount)), currency: "EUR", note: row.label)
      case "Abschluss":
        interestRows.append(row)
      default:
        taxRows.append(row)
      }
    }

    let summaries = lines.indices.filter { lines[$0].hasPrefix("Abschluss für Konto") }
    if !interestRows.isEmpty || !taxRows.isEmpty || !summaries.isEmpty {
      guard summaries.count == 1 else {
        throw PortfolioIOError.invalid("Ford Money: Zinsabschluss fehlt oder ist mehrdeutig")
      }
      let summary = Array(lines[(summaries[0] + 1)...])
      try appendFordInterest(
        summary, interestRows: interestRows, taxRows: taxRows, context: context, result: &result)
    }
    guard !result.transactions.isEmpty else {
      throw PortfolioIOError.invalid("Ford Money: keine unterstützte Buchung gefunden")
    }
    return result
  } catch {
    var failed = ImportPreview(source: source)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

private struct FordStatementRow {
  let date: String
  let label: String
  let amount: Decimal

  init(day: String, label: String, amount: String) throws {
    date = try importDate(day)
    self.label = label
    self.amount = try fordDecimal(amount)
    guard self.amount != 0 else {
      throw PortfolioIOError.invalid("Ford Money: Nullbetrag in der Buchungstabelle")
    }
  }
}

private enum FordTax: CaseIterable {
  case capital, solidarity, church

  init(label: String) {
    switch label {
    case "Solidaritätszuschlag": self = .solidarity
    case "Kirchensteuer": self = .church
    default: self = .capital
    }
  }
}

private func fordDecimal(_ value: String) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func appendFordInterest(
  _ summary: [String], interestRows: [FordStatementRow], taxRows: [FordStatementRow],
  context: ImportContext, result: inout ImportPreview
) throws {
  let periodPattern =
    #"^Zinsen vom (\#(fordDay)) bis (\#(fordDay)) Steuern vom (\#(fordDay)) bis (\#(fordDay))$"#
  let periods = summary.compactMap { regexFirst($0, periodPattern) }
  let interestTotals = summary.compactMap {
    regexFirst($0, #"^Summe (\#(fordAmount)) Kirchensteuer -?\#(fordAmount)$"#)
  }
  let taxTotals = summary.compactMap { regexFirst($0, #"^Summe (-?\#(fordAmount))$"#) }
  guard periods.count == 1, interestTotals.count == 1, taxTotals.count == 1,
    periods[0][1] == periods[0][3], periods[0][2] == periods[0][4]
  else {
    throw PortfolioIOError.invalid("Ford Money: Summen oder Zeitraum des Zinsabschlusses fehlen")
  }

  let start = try importDate(periods[0][1])
  let end = try importDate(periods[0][2])
  let gross = try fordDecimal(interestTotals[0][1])
  let totalTax = try fordDecimal(taxTotals[0][1])
  let ratePattern =
    #"^\#(fordAmount) % p\.a\. (\#(fordAmount))(?: (?:\#(fordTax)) -?\#(fordAmount))?$"#
  let rateAmounts = try summary.compactMap {
    try regexFirst($0, ratePattern).map { try fordDecimal($0[1]) }
  }
  guard start < end, gross > 0, totalTax <= 0, gross + totalTax > 0,
    !interestRows.isEmpty, interestRows.allSatisfy({ $0.date == end && $0.amount > 0 }),
    interestRows.map(\.amount).sorted() == rateAmounts.sorted(),
    rateAmounts.reduce(Decimal.zero, +) == gross
  else {
    throw PortfolioIOError.invalid(
      "Ford Money: Zinsen stimmen nicht mit den Abschlussbuchungen überein")
  }

  let taxPattern = #"^.+ (\#(fordTax)) (-?\#(fordAmount))$"#
  var printedTaxes: [FordTax: Decimal] = [:]
  for line in summary {
    guard let fields = regexFirst(line, taxPattern) else { continue }
    let kind = FordTax(label: fields[1])
    let amount = try fordDecimal(fields[2])
    guard printedTaxes[kind] == nil, amount <= 0 else {
      throw PortfolioIOError.invalid(
        "Ford Money: mehrdeutige Steuer oder Steuererstattung im Abschluss")
    }
    printedTaxes[kind] = amount
  }
  var bookedTaxes: [FordTax: Decimal] = [:]
  for row in taxRows {
    let kind = FordTax(label: row.label)
    guard bookedTaxes[kind] == nil, row.date == end, row.amount < 0 else {
      throw PortfolioIOError.invalid(
        "Ford Money: Steuerbuchung ist nicht eindeutig dem Abschluss zugeordnet")
    }
    bookedTaxes[kind] = row.amount
  }
  let nonZeroTaxes = printedTaxes.filter { $0.value != 0 }
  guard nonZeroTaxes == bookedTaxes, nonZeroTaxes.values.reduce(Decimal.zero, +) == totalTax else {
    throw PortfolioIOError.invalid(
      "Ford Money: Steuersumme stimmt nicht mit den Steuerbuchungen überein")
  }

  let units = FordTax.allCases.compactMap { kind in
    nonZeroTaxes[kind].map {
      TransactionUnit(type: "TAX", amount: decimalString(-$0), currency: "EUR")
    }
  }
  try appendImportTransaction(
    &result, context, type: "INTEREST", date: end, amount: decimalString(gross + totalTax),
    currency: "EUR", units: units, note: periods[0][1] + " bis " + periods[0][2])
}
