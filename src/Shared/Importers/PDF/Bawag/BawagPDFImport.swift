import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Credit card transactions based on BawagAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let bawagIssuer = #"^[\t ]*BAWAG AG Niederlassung Deutschland(?:[\t ]*\||[\t ]*$)"#
private let bawagTitle = #"^Kontoauszug(?:[\t ]|$)"#
private let bawagDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let bawagMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]{2})?"#

func isBawagDocument(_ raw: String) -> Bool {
  regexFirst(raw, bawagIssuer, options: .anchorsMatchLines) != nil
}

func parseBawagPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: "BAWAG AG")
  do {
    let lines = raw.replacingOccurrences(of: "\u{00a0}", with: " ")
      .replacingOccurrences(of: "\u{202f}", with: " ")
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    guard isBawagDocument(raw), lines.filter({ regexFirst($0, bawagTitle) != nil }).count == 1 else {
      throw bawagInvalid("Genau ein Kreditkartenkontoauszug mit BAWAG-Absender erforderlich.")
    }
    let headerPattern = #"^(?:Beleg-[\t ]+Buchungs-/[\t ]+Beschreibung[\t ]+Karte|Gebucht am[\t ]+Wertstellung am[\t ]+Verwendungszweck)[\t ]+Betrag[\t ]+\(([A-Z]{3})\)$"#
    let currencies = Set(lines.compactMap { regexFirst($0, headerPattern)?[1] })
    guard currencies.count == 1, let currency = currencies.first, csvFXCurrencies.contains(currency) else {
      throw bawagInvalid("Eindeutige Kontowährung im Umsatz-Tabellenkopf erforderlich.")
    }
    let datedRow = #"^[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}[\t ]+[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}(?:[\t ]|$)"#
    let rowPattern =
      "^(\(bawagDay))[\\t ]+(\(bawagDay))[\\t ]+(.+)[\\t ]+(\(bawagMoney))[\\t ]*([+-])$"
    var cashChange = Decimal.zero
    for line in lines where regexFirst(line, datedRow) != nil {
      try Task.checkCancellation()
      guard let row = regexFirst(line, rowPattern) else {
        throw bawagInvalid("Eine Umsatzzeile hat keinen eindeutigen Betrag mit Vorzeichen.")
      }
      if regexFirst(row[3], #"^(?:Abgeltungsteuer|Solidarit.tszuschlag)"#) != nil {
        throw bawagInvalid("Steuerabzüge können nicht aus diesem Kontoauszug übernommen werden.")
      }
      _ = try importDate(row[1])
      let date = try importDate(row[2])
      let amount = try importNumber(row[4], locale: "de", precision: 2)
      let type = row[5] == "+" ? "DEPOSIT" : "REMOVAL"
      cashChange += decimalValue(amount) * (type == "DEPOSIT" ? 1 : -1)
      let note = String(row[3].unicodeScalars.prefix(36))
        .replacingOccurrences(of: #"[\t ]+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
      try appendImportTransaction(
        &result, context, type: type, date: date, amount: amount, currency: currency,
        note: note.isEmpty ? nil : note)
    }
    guard !result.transactions.isEmpty else { throw bawagInvalid("Keine Umsatzzeile erkannt.") }
    try validateBawagBalances(lines, cashChange: cashChange)
  } catch {
    result.transactions = []
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func validateBawagBalances(_ lines: [String], cashChange: Decimal) throws {
  let opening = lines.filter { $0.hasPrefix("Alter Saldo vom ") }
  let closing = lines.filter { $0.hasPrefix("Neuer Saldo am ") }
  if opening.isEmpty, closing.isEmpty { return }
  let pattern = "[\\t ]+(\(bawagMoney))[\\t ]*([+-])$"
  guard opening.count == 1, closing.count == 1,
    let start = regexFirst(opening[0], pattern), let end = regexFirst(closing[0], pattern)
  else {
    throw bawagInvalid("Anfangs- oder Endsaldo fehlt oder ist mehrdeutig.")
  }
  let initial = decimalValue(try importNumber(start[1], locale: "de", precision: 2))
    * (start[2] == "+" ? 1 : -1)
  let final = decimalValue(try importNumber(end[1], locale: "de", precision: 2))
    * (end[2] == "+" ? 1 : -1)
  guard initial + cashChange == final else {
    throw bawagInvalid("Umsätze stimmen nicht mit dem ausgewiesenen Anfangs- und Endsaldo überein.")
  }
}

private func bawagInvalid(_ message: String) -> PortfolioIOError {
  .invalid("BAWAG AG: " + message)
}
