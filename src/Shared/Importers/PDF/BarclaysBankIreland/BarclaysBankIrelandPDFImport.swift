import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on BarclaysBankIrelandPLCPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let barclaysIssuer =
  #"^[\t ]*Barclays Bank(?: Ireland)? PLC(?:[\t ]+Hamburg Branch(?:[\t ,|].*)?)?[\t ]*$"#
private let barclaysLabel = "Barclays Bank Ireland PLC"
private let barclaysDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let barclaysMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]{2})?"#

private enum BarclaysInterestTax: String, CaseIterable {
  case income = "Abgeltungsteuer"
  case solidarity = "Solidaritätszuschlag"
}

private struct BarclaysInterest {
  let index: Int
  let bookedOn: String
  let valueDate: String
  let note: String
  let gross: Decimal
  let charged: Bool
  var taxes: [BarclaysInterestTax: Decimal] = [:]
}

func isBarclaysBankIrelandDocument(_ raw: String) -> Bool {
  regexFirst(raw, barclaysIssuer, options: .anchorsMatchLines) != nil
}

func parseBarclaysBankIrelandPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: barclaysLabel)
  do {
    let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\u{00a0}", with: " ")
      .replacingOccurrences(of: "\u{202f}", with: " ")
      .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    let heading = #"^(?:Ihre[\t ]+)?(?:Kontoauszug|Kontoübersicht)(?:[\t ]|$)"#
    guard lines.contains(where: { regexFirst($0, barclaysIssuer) != nil }),
      lines.contains(where: { regexFirst($0, heading) != nil })
    else { throw barclaysInvalid("Kontoauszug mit Barclays-Absender erforderlich.") }
    try validateBarclaysCurrency(lines)

    let openings = lines.indices.filter { lines[$0].hasPrefix("Alter Saldo ") }
    let closings = lines.indices.filter { lines[$0].hasPrefix("Neuer Saldo ") }
    let balance = "[\\t ]+(\(barclaysMoney))[\\t ]*([+-]?)$"
    guard openings.count == 1, closings.count == 1, openings[0] < closings[0],
      let start = regexFirst(lines[openings[0]], balance),
      let end = regexFirst(lines[closings[0]], balance)
    else { throw barclaysInvalid("Anfangs- und Endsaldo müssen eindeutig sein.") }
    let initial = try barclaysSignedBalance(start)
    let final = try barclaysSignedBalance(end)

    let dated = #"^[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}[\t ]+[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}(?:[\t ]|$)"#
    let fields = "^(\(barclaysDay))[\\t ]+(\(barclaysDay))[\\t ]+(.+)[\\t ]+"
      + "([+-]?)(\(barclaysMoney))([+-]?)$"
    var interest: [BarclaysInterest] = []
    var pendingInterest: Int?
    var cashChange = Decimal.zero
    for index in (openings[0] + 1)..<closings[0] where regexFirst(lines[index], dated) != nil {
      try Task.checkCancellation()
      guard let row = regexFirst(lines[index], fields), row[4].isEmpty || row[6].isEmpty else {
        throw barclaysInvalid("Eine Umsatzzeile enthält keinen eindeutigen Betrag.")
      }
      let bookedOn = try importDate(row[1])
      let valueDate = try importDate(row[2])
      let description = row[3].trimmingCharacters(in: .whitespaces)
      let amount = try barclaysValue(row[5])
      if let tax = BarclaysInterestTax(rawValue: description) {
        guard row[4] == "-", let pending = pendingInterest, !interest[pending].charged,
          index - interest[pending].index <= 3, bookedOn == interest[pending].bookedOn,
          valueDate == interest[pending].valueDate, interest[pending].taxes[tax] == nil
        else { throw barclaysInvalid("Ein Steuerabzug ist keiner eindeutigen Zinsbuchung zugeordnet.") }
        interest[pending].taxes[tax] = amount
        cashChange -= amount
      } else if description == "Habenzinsen" || description.hasPrefix("Monatl. Zinsen") {
        guard row[4].isEmpty, row[6] != "+" else {
          throw barclaysInvalid("Das Vorzeichen der Zinsbuchung ist unklar.")
        }
        let charged = row[6] == "-"
        pendingInterest = interest.count
        interest.append(BarclaysInterest(
          index: index, bookedOn: bookedOn, valueDate: valueDate, note: description,
          gross: amount, charged: charged))
        cashChange += charged ? -amount : amount
      } else {
        guard row[4].isEmpty, !row[6].isEmpty else {
          throw barclaysInvalid("Eine Umsatzzeile hat kein unterstütztes Vorzeichen.")
        }
        pendingInterest = nil
        let positive = row[6] == "+"
        cashChange += positive ? amount : -amount
        // The original parser uses either all text before the separator or 36 characters.
        let label = description.hasSuffix(" /")
          ? String(description.dropLast(2)) : String(row[3].unicodeScalars.prefix(36))
        let note = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        try appendImportTransaction(
          &result, context, type: positive ? "DEPOSIT" : "REMOVAL", date: valueDate,
          amount: decimalString(amount), currency: "EUR", note: note)
      }
    }
    for posting in interest {
      let taxes = BarclaysInterestTax.allCases.compactMap { posting.taxes[$0] }
      let amount = posting.gross - taxes.reduce(Decimal.zero, +)
      guard amount >= 0 else { throw barclaysInvalid("Steuerabzüge übersteigen die Habenzinsen.") }
      try appendImportTransaction(
        &result, context, type: posting.charged ? "INTEREST_CHARGE" : "INTEREST",
        date: posting.valueDate, amount: decimalString(amount), currency: "EUR",
        units: taxes.map { TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR") },
        note: posting.note)
    }
    guard !result.transactions.isEmpty else { throw barclaysInvalid("Keine Umsatzzeile erkannt.") }
    if initial + cashChange != final {
      result.warnings.append(
        "Die erkannten Umsätze erklären den Endsaldo nicht vollständig. "
          + "Prüfe den Beleg vor der Übernahme auf fehlende Buchungen.")
    }
  } catch {
    result.transactions.removeAll()
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func validateBarclaysCurrency(_ lines: [String]) throws {
  let header = #"^(?:Beleg- Buchungs-/ Beschreibung Karte|Gebucht am Wertstellung am Verwendungszweck) Betrag \(([A-Z]{3})\)$"#
  let creditLimit = #"(?:^| )Kreditrahmen: +([A-Z]{3})(?: |$)"#
  let currencies = Set(lines.flatMap { line -> [String] in
    let normalized = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return [regexFirst(normalized, header)?[1], regexFirst(normalized, creditLimit)?[1]].compactMap { $0 }
  })
  guard currencies == ["EUR"] else { throw barclaysInvalid("Nur einheitliche EUR-Auszüge sind belegt.") }
}

private func barclaysValue(_ text: String) throws -> Decimal {
  decimalValue(try importNumber(text, locale: "de", precision: 2))
}

private func barclaysSignedBalance(_ row: [String]) throws -> Decimal {
  try barclaysValue(row[1]) * (row[2] == "-" ? -1 : 1)
}

private func barclaysInvalid(_ message: String) -> PortfolioIOError {
  .invalid("Barclays: " + message)
}
