// SPDX-License-Identifier: EPL-1.0
// Umsatzregeln nach AudiBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let audiBankIssuer = #"^[\t ]*Audi Bank[\t ]*·[\t ]*38093[\t ]+Braunschweig[\t ]*$"#
private let audiBankHeading = #"^Kontoauszug / Saldenmitteilung(?:[\t ]|$)"#
private let audiBankDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let audiBankNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]{2})?"#

private enum AudiBankInterestTax: String, CaseIterable {
  case income = "Abgeltungsteuer"
  case solidarity = "Solidaritätszuschlag"
  case church = "Kirchensteuer"
}

private struct AudiBankPosting {
  let bookedOn: String
  let valueDate: String
  let amount: Decimal
  var taxes: [AudiBankInterestTax: Decimal] = [:]
}

func isAudiBankDocument(_ raw: String) -> Bool {
  regexFirst(raw, audiBankIssuer, options: .anchorsMatchLines) != nil
}

func parseAudiBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: "Audi Bank")
  do {
    let lines = raw.replacingOccurrences(of: "\u{00a0}", with: " ")
      .replacingOccurrences(of: "\u{202f}", with: " ")
      .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    let headings = lines.indices.filter { regexFirst(lines[$0], audiBankHeading) != nil }
    let openings = lines.indices.filter { lines[$0].hasPrefix("Alter Kontostand in ") }
    let closings = lines.indices.filter { lines[$0].hasPrefix("Neuer Kontostand in ") }
    guard lines.contains(where: { regexFirst($0, audiBankIssuer) != nil }),
      headings.count == 1, openings.count == 1, closings.count == 1,
      headings[0] < openings[0], openings[0] < closings[0]
    else { throw audiBankInvalid("Kontoauszug, Anfangs- und Endsaldo müssen eindeutig sein.") }

    let opening = openings[0], closing = closings[0]
    let balancePattern = "Kontostand in EUR:[\\t ]*(-?\(audiBankNumber))$"
    guard let start = regexFirst(lines[opening], balancePattern),
      let end = regexFirst(lines[closing], balancePattern)
    else { throw audiBankInvalid("Der Kontoauszug muss in EUR ausgestellt sein.") }

    let rowPattern =
      "^([0-9]+)[\\t ]+(\(audiBankDay))[\\t ]+(.+?)[\\t ]+(\(audiBankDay))[\\t ]+(-?\(audiBankNumber))$"
    var balance = try audiBankMoney(start[1])
    var deposits: [AudiBankPosting] = []
    var removals: [AudiBankPosting] = []
    var interest: [AudiBankPosting] = []
    var pendingInterest: Int?
    var nextNumber = 1
    for line in lines[(opening + 1)..<closing] where regexFirst(line, #"^[0-9]+[\t ]+[0-9]"#) != nil {
      try Task.checkCancellation()
      guard let row = regexFirst(line, rowPattern), Int(row[1]) == nextNumber else {
        throw audiBankInvalid("Eine Buchungszeile ist unvollständig oder ihre laufende Nummer fehlt.")
      }
      nextNumber += 1
      let bookedOn = try importDate(row[2])
      let valueDate = try importDate(row[4])
      let amount = try audiBankMoney(row[5])
      let posting = AudiBankPosting(bookedOn: bookedOn, valueDate: valueDate, amount: amount)
      balance += amount
      switch row[3] {
      case "Gutschrift", "Gutschrift Echtzeit":
        guard amount > 0 else { throw audiBankInvalid("Gutschrift ohne positiven Betrag.") }
        deposits.append(posting)
        pendingInterest = nil
      case "Belastung", "Telebanking Belastung":
        guard amount < 0 else { throw audiBankInvalid("Belastung ohne negatives Vorzeichen.") }
        removals.append(posting)
        pendingInterest = nil
      case "Habenzinsen":
        guard amount > 0 else { throw audiBankInvalid("Habenzinsen ohne positiven Betrag.") }
        pendingInterest = interest.count
        interest.append(posting)
      default:
        guard let tax = AudiBankInterestTax(rawValue: row[3]), let index = pendingInterest,
          interest[index].bookedOn == bookedOn, interest[index].valueDate == valueDate,
          interest[index].taxes[tax] == nil, row[5].hasPrefix("-")
        else { throw audiBankInvalid("Buchungsart oder Zinssteuer ist nicht eindeutig zugeordnet.") }
        // Ein ausdrücklich ausgewiesener Steuerabzug von -0,00 bleibt wie in PP als Einheit erhalten.
        interest[index].taxes[tax] = abs(amount)
      }
    }
    guard nextNumber > 1, try balance == audiBankMoney(end[1]) else {
      throw audiBankInvalid("Buchungsbeträge stimmen nicht mit dem ausgewiesenen Endsaldo überein.")
    }

    // Der Originalparser liefert die Buchungsarten und Steuerpositionen in dieser Reihenfolge.
    for (type, postings) in [("DEPOSIT", deposits), ("REMOVAL", removals)] {
      for posting in postings {
        try appendImportTransaction(
          &result, context, type: type, date: posting.valueDate,
          amount: decimalString(abs(posting.amount)), currency: "EUR")
      }
    }
    for posting in interest {
      let taxes = AudiBankInterestTax.allCases.compactMap { posting.taxes[$0] }
      let net = posting.amount - taxes.reduce(Decimal.zero, +)
      guard net >= 0 else { throw audiBankInvalid("Steuerabzüge übersteigen die Habenzinsen.") }
      let units = taxes.map {
        TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR")
      }
      try appendImportTransaction(
        &result, context, type: "INTEREST", date: posting.valueDate, amount: decimalString(net),
        currency: "EUR", units: units)
    }
  } catch {
    result.transactions.removeAll()
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func audiBankMoney(_ raw: String) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func audiBankInvalid(_ message: String) -> PortfolioIOError {
  .invalid("Audi Bank: " + message)
}
