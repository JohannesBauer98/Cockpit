import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Contract notes based on HargreavesLansdownPlcExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let hargreavesIssuer =
  #"^[\t ]*(?:Hargreaves Lansdown[\t ]+is[\t ]+a[\t ]+trading[\t ]+name[\t ]+of[\t ]+)?Hargreaves Lansdown Asset Management Limited\.?[\t ]*$"#
private let hargreavesLabel = "Hargreaves Lansdown Asset Management Limited"
private let hargreavesNumber = #"(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]+)?"#

func isHargreavesLansdownDocument(_ raw: String) -> Bool {
  regexFirst(raw, hargreavesIssuer, options: .anchorsMatchLines) != nil
}

func parseHargreavesLansdownPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: hargreavesLabel)
  do {
    let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
      .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .joined(separator: "\n")
    _ = try hargreavesField(text, hargreavesIssuer, "Absender")
    _ = try hargreavesField(text, #"^Contract Note(?: |$)"#, "Wertpapierabrechnung")
    _ = try hargreavesField(text, #"^A/C Designation *:"#, "Kontobezeichnung")
    _ = try hargreavesField(text, #"^Quantity Security Price Consideration$"#, "Ausführungstabelle")
    let direction = try hargreavesField(
      text, #"^We have today on your instructions \*\*([A-Z ]+)\*\* the security detailed below\.$"#,
      "Kauf- oder Verkaufsrichtung")[1].replacingOccurrences(of: " ", with: "")
    let type: String
    switch direction {
    case "BOUGHT": type = "BUY"
    case "SOLD": type = "SELL"
    default: throw hargreavesInvalid("Die Kauf- oder Verkaufsrichtung ist nicht eindeutig.")
    }

    let trade = try hargreavesField(
      text, #"^Date ([0-9/ ]+) Time ([0-9]{2}:[0-9]{2})(?: Contract Note No\. ([A-Z0-9-]+))?$"#,
      "Handelsdatum und Ausführungszeit")
    let date = try importDate(hargreavesDay(trade[1]) + " " + trade[2])
    let note = trade[3].isEmpty ? nil : "Ref.: " + trade[3]
    let position = try hargreavesField(
      text, #"^([A-Z]{2}[A-Z0-9]{9}[0-9])(?: STOCK CODE: ([A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?)\.?)?\n([^\n]+)\n"#
        + "(\(hargreavesNumber)) ([^\\n]+) (\(hargreavesNumber)) (\(hargreavesNumber))$",
      "Einzelne Wertpapierposition")
    let settlement = try hargreavesField(
      text, "^.*Settlement Date: ([0-9]{2}/[0-9]{2}/[0-9]{4}) (\(hargreavesNumber))$",
      "Valuta und Nettobetrag")
    guard try importDate(hargreavesDay(settlement[1])) >= String(date.prefix(10)) + "T00:00:00" else {
      throw hargreavesInvalid("Die Valuta liegt vor dem Handelstag.")
    }

    let shares = try hargreavesValue(position[4], precision: 8)
    let quoteInPence = try hargreavesValue(position[6], precision: 8)
    let gross = try hargreavesValue(position[7], precision: 2)
    let amount = try hargreavesValue(settlement[2], precision: 2)
    let fee = try hargreavesCommission(text)
    let expectedNet = type == "BUY" ? gross + fee : gross - fee
    guard shares > 0, quoteInPence > 0, gross > 0, amount > 0,
      rounded(shares * quoteInPence / 100) == gross, expectedNet == amount
    else { throw hargreavesInvalid("Stückzahl, Kurs in Pence, Provision und Abrechnungsbetrag widersprechen sich.") }

    let isin = position[1]
    let security = try importSecurity(
      &result, context, name: position[3] + " " + position[5], isin: isin,
      ticker: position[2], currency: "GBP")
    guard security.currency == "GBP", security.isin == nil || security.isin == isin else {
      throw hargreavesInvalid("Währung oder ISIN des vorhandenen Wertpapiers widerspricht dem Beleg.")
    }
    let units: [TransactionUnit] = fee > 0
      ? [TransactionUnit(type: "FEE", amount: decimalString(fee), currency: "GBP")] : []
    try appendImportTransaction(
      &result, context, type: type, date: date, amount: decimalString(amount), currency: "GBP",
      shares: decimalString(shares), securityID: security.id, units: units, note: note)
  } catch {
    result.securities.removeAll()
    result.transactions.removeAll()
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func hargreavesCommission(_ text: String) throws -> Decimal {
  let candidates = regexMatches(text, #"^Commission(?: |$).*$"#, options: .anchorsMatchLines)
  if candidates.isEmpty { return 0 }
  guard candidates.count == 1,
    let row = regexFirst(candidates[0][0], "^Commission (\(hargreavesNumber))$")
  else { throw hargreavesInvalid("Die Provision ist unvollständig oder mehrfach vorhanden.") }
  return try hargreavesValue(row[1], precision: 2)
}

private func hargreavesDay(_ value: String) -> String {
  value.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "/", with: ".")
}

private func hargreavesField(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let matches = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard matches.count == 1 else { throw hargreavesInvalid("\(label) fehlt oder ist mehrdeutig.") }
  return matches[0]
}

private func hargreavesValue(_ value: String, precision: Int) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "en", precision: precision))
}

private func hargreavesInvalid(_ message: String) -> PortfolioIOError {
  .invalid("Hargreaves Lansdown: " + message)
}
