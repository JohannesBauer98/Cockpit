import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement formats based on EbasePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let ebaseIssuer = #"(?im)^.*(?:European Bank for Financial Services (?:GmbH|AG)|FNZ Bank (?:AG|SE)).*$"#
private let ebaseHeader = #"(?m)^(?:(?:Umsatzabrechnung|Depotauszug|Kontoauszug)-Nr\.|Dividendengutschrift$)"#
let ebaseSource = "ebase / FNZ Bank"
let ebaseISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let ebaseNumber = #"[\d.]+(?:,\d+)?"#
let ebaseDate = #"\d{2}\.\d{2}\.\d{4}"#
let ebaseMoney = "(\(ebaseNumber)) ([A-Z]{3})"

func isEbaseDocument(_ raw: String) -> Bool {
  let normalized = ebaseText(raw)
  return regexFirst(normalized, ebaseHeader) != nil && regexFirst(normalized, ebaseIssuer) != nil
}

func parseEbasePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: ebaseSource)
  do {
    let text = ebaseText(raw)
    if regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) != nil {
      throw ebaseInvalid("Korrektur benötigt die ursprüngliche Buchung.")
    }
    if regexFirst(text, #"(?m)^Kontoauszug-Nr\."#) != nil {
      guard regexFirst(text, #"(?m)^(?:Umsatzabrechnung|Depotauszug)-Nr\.|^Dividendengutschrift$"#) == nil else {
        throw ebaseInvalid("Unterschiedliche Auszugsarten in einem Beleg.")
      }
      try appendEbaseCashStatement(text, context: context, preview: &preview)
    } else if regexFirst(text, #"(?m)^Dividendengutschrift$"#) != nil {
      try appendEbaseStandaloneDividend(text, context: context, preview: &preview)
    } else {
      try appendEbaseSecuritiesStatement(text, context: context, preview: &preview)
    }
    guard !preview.transactions.isEmpty else { throw ebaseInvalid("Keine Buchung erkannt.") }
    if let skipped = preview.skippedItems, !skipped.isEmpty {
      preview.warnings.append("Bereits als Dividende erfasste Fondserträge wurden nicht erneut gebucht.")
    }
  } catch {
    preview = ImportPreview(source: ebaseSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

private func ebaseText(_ raw: String) -> String {
  raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { line in
    line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }.joined(separator: "\n")
}

func ebaseInvalid(_ reason: String) -> PortfolioIOError { .invalid("ebase / FNZ Bank: \(reason)") }

func ebaseMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count == 1 else { throw ebaseInvalid("\(label) muss eindeutig vorhanden sein.") }
  return rows[0]
}

func ebaseDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func ebaseContext(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selectedCurrency = context.accountCurrency, selectedCurrency != currency else { return context }
  guard let accountId = context.currencyAccountIds[currency], !accountId.isEmpty else {
    throw ebaseInvalid("Zielkonto für \(currency) fehlt.")
  }
  var resolved = context
  resolved.accountId = accountId
  resolved.accountCurrency = currency
  return resolved
}

func ebaseSettlement(_ text: String, allowConversion: Bool = false) throws -> [String] {
  let direct = regexMatches(text, "^Abwicklung über IBAN Institut Zahlungsbetrag\\n[^\\n]+ \(ebaseMoney)$",
                            options: .anchorsMatchLines)
  let transfers = regexMatches(text, "^Zahlungsbetrag(?: aus Überweisung)? \(ebaseMoney)$",
                               options: .anchorsMatchLines)
  let converted = allowConversion
    ? regexMatches(text, "^Zahlungsbetrag nach Währungskonvertierung [^\\n]+ \(ebaseMoney)$",
                   options: .anchorsMatchLines) : []
  let candidates = direct + transfers + converted
  guard candidates.count == 1 else { throw ebaseInvalid("Zahlungsbetrag muss eindeutig vorhanden sein.") }
  return candidates[0]
}

private func appendEbaseCashStatement(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let start = try ebaseMatch(text, "^Kontostand alt: \(ebaseDate) (-?\(ebaseNumber)) ([A-Z]{3})$", "Anfangssaldo")
  let end = try ebaseMatch(text, "^Kontostand neu: \(ebaseDate) (-?\(ebaseNumber)) ([A-Z]{3})$", "Endsaldo")
  guard start[2] == end[2] else { throw ebaseInvalid("Unterschiedliche Saldowährungen.") }
  let target = try ebaseContext(context, start[2])
  let rows = text.components(separatedBy: "\n").filter { regexFirst($0, "^\(ebaseDate) ") != nil }
  var postings: [(type: String, amount: Decimal, date: String, note: String)] = []
  var separateSecurities = 0
  for line in rows {
    let row = try ebaseMatch(line, "^(\(ebaseDate)) (\\d+) (\(ebaseDate)) (.+) (-?\(ebaseNumber)) ([A-Z]{3})$",
                             "Kontoumsatz")
    let date = try importDate(row[1])
    _ = try importDate(row[3])
    guard row[6] == start[2] else { throw ebaseInvalid("Abweichende Währung eines Kontoumsatzes.") }
    let signed = try ebaseDecimal(row[5])
    let type: String
    switch row[4] {
    case "SEPA Überweisung Gutschrift" where signed > 0:
      type = "DEPOSIT"
    case "SEPA Lastschrift Einzug", "SEPA Lastschrift":
      type = "REMOVAL"
    case "SEPA Überweisung" where signed < 0:
      type = "REMOVAL"
    case "Entgeltbuchung" where signed < 0:
      type = "FEES"
    case "Wertpapiergutschrift" where signed > 0, "Wertpapierbelastung" where signed < 0:
      separateSecurities += 1
      continue
    default:
      throw ebaseInvalid("Unbekannter Kontoumsatz oder unerwartetes Vorzeichen.")
    }
    guard signed != 0 else { throw ebaseInvalid("Kontoumsatz ohne Betrag.") }
    postings.append((type, abs(signed), date, "\(row[4]) | Ref.-Nr.: \(row[2])"))
  }
  for type in ["DEPOSIT", "REMOVAL", "FEES"] {
    for posting in postings where posting.type == type {
      try appendImportTransaction(&preview, target, type: type, date: posting.date,
                                  amount: decimalString(posting.amount), currency: start[2], note: posting.note)
    }
  }
  if separateSecurities > 0 {
    preview.warnings.append("\(separateSecurities) Wertpapierumsätze benötigen die jeweilige Wertpapierabrechnung.")
  }
  let balance = try ebaseDecimal(start[1]) + postings.reduce(Decimal.zero) {
    $0 + ($1.type == "DEPOSIT" ? $1.amount : -$1.amount)
  }
  if balance != (try ebaseDecimal(end[1])) {
    preview.warnings.append("Die importierten Kontoumsätze erklären den Endsaldo nicht vollständig.")
  }
}

private func appendEbaseStandaloneDividend(_ text: String, context: ImportContext,
                                          preview: inout ImportPreview) throws {
  let position = try ebaseMatch(text, "^St.ck (\(ebaseNumber)) (.+) (\(ebaseISIN)) \\(([A-Z0-9]{6})\\)$\\n([^\\n]+)\\nZahlbarkeitstag \(ebaseDate) Dividende pro St.ck \(ebaseNumber) ([A-Z]{3})$",
                                 "Dividendenposition")
  let net = try ebaseMatch(text, "^Ausmachender Betrag (\(ebaseNumber))\\+ ([A-Z]{3})$", "Nettodividende")
  let gross = try ebaseMatch(text, "^Dividendengutschrift \(ebaseMoney) (\(ebaseNumber))\\+ ([A-Z]{3})$",
                             "Bruttodividende")
  let date = try ebaseMatch(text, "^Den Betrag buchen wir mit Wertstellung (\(ebaseDate)).*$", "Wertstellung")
  let note = try ebaseMatch(text, "^.*(Abrechnungsnr\\. [^\\n]+)$", "Abrechnungsnummer")
  let rate = try ebaseMatch(text, "^Devisenkurs ([A-Z]{3}) / ([A-Z]{3}) (\(ebaseNumber))$", "Devisenkurs")
  let security = try importSecurity(&preview, context, name: position[2] + " " + position[5],
                                    isin: position[3], wkn: position[4], currency: position[6])
  guard rate[1] == net[2], rate[2] == gross[2], net[2] == gross[4], position[6] == gross[2] else {
    throw ebaseInvalid("Widersprüchliche Dividendenwährungen.")
  }
  let fx = try EbaseFX(base: rate[1], term: rate[2], quote: rate[3])
  let printedGross = try ebaseDecimal(gross[3])
  let foreignGross = try ebaseDecimal(gross[1])
  guard abs(fx.convert(foreignGross, from: fx.term) - printedGross) <= Decimal(string: "0.01")! else {
    throw ebaseInvalid("Devisenkurs und Bruttodividende widersprechen sich.")
  }
  var units = try ebaseUnits(text, currency: net[2], fx: fx)
  let netAmount = try ebaseDecimal(net[1])
  guard printedGross - ebaseCosts(units) == netAmount else {
    throw ebaseInvalid("Die Dividende lässt sich nicht mit den ausgewiesenen Abzügen abstimmen.")
  }
  if let grossUnit = try fx.gross(printedGross, foreign: foreignGross, security: security, account: net[2]) {
    units.insert(grossUnit, at: 0)
  }
  try appendImportTransaction(&preview, ebaseContext(context, net[2]), type: "DIVIDENDS",
    date: importDate(date[1]), amount: decimalString(netAmount), currency: net[2],
    shares: importNumber(position[1], locale: "de"), securityID: security.id, units: units, note: note[1])
}
