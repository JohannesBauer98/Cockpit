import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Issue statement based on FreiburgerKantonalbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let freiburgerIssuer = #"^[\t ]*Freiburger Kantonalbank[\t ]*$"#
private let freiburgerNumber = #"(?:[0-9]+|[0-9]{1,3}(?:'[0-9]{3})+)(?:\.[0-9]+)?"#

func isFreiburgerKantonalbankDocument(_ raw: String) -> Bool {
  regexFirst(raw, freiburgerIssuer, options: .anchorsMatchLines) != nil
}

func parseFreiburgerKantonalbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var result = ImportPreview(source: "Freiburger Kantonalbank")
  do {
    let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
      .precomposedStringWithCanonicalMapping
      .replacingOccurrences(of: "\u{00a0}", with: " ")
      .replacingOccurrences(of: "’", with: "'")
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    _ = try freiburgerField(text, freiburgerIssuer, "Absender")
    _ = try freiburgerField(text, #"^Börsenabrechnung [-–] Emission$"#, "Emissionsabrechnung")
    let note = try freiburgerField(text, #"^Auftragsnummer[\t ]+[A-Z0-9-]+$"#, "Auftragsnummer")[0]
    let date = try freiburgerField(
      text, #"^Wir haben für Sie am ([0-9]{2}\.[0-9]{2}\.[0-9]{4}) gezeichnet\.$"#,
      "Zeichnungsdatum")[1]
    let position = try freiburgerField(
      text, "^(\(freiburgerNumber))[\\t ]+Anteile[\\t ]+([^\\n]+)\\n([^\\n]+)\\n"
        + #"Valor:[\t ]+([A-Z0-9]{5,9})\nISIN:[\t ]+([A-Z]{2}[A-Z0-9]{9}[0-9])$"#,
      "Fondsposition mit Valor und ISIN")
    _ = try freiburgerField(text, #"^Menge Ausführung Preis Wrg Betrag$"#, "Ausführungstabelle")
    let execution = try freiburgerField(
      text, "^(\(freiburgerNumber))[\\t ]+([0-9]{2}:[0-9]{2}:[0-9]{2})[\\t ]+"
        + "(\(freiburgerNumber))[\\t ]+([A-Z]{3})[\\t ]+-(\(freiburgerNumber))$",
      "Ausführungsmenge, Kurs und Belastungsbetrag")
    let net = try freiburgerField(text, "^Netto[\\t ]+([A-Z]{3})[\\t ]+-(\(freiburgerNumber))$", "Nettobetrag")
    guard net[1] == "CHF", execution[4] == net[1] else {
      throw freiburgerInvalid("Ausführungs- und Belastungswährung müssen CHF sein.")
    }
    let shares = try freiburgerValue(execution[1], precision: 8)
    let nominalShares = try freiburgerValue(position[1], precision: 8)
    let price = try freiburgerValue(execution[3], precision: 8)
    let gross = try freiburgerValue(execution[5], precision: 2)
    let amount = try freiburgerValue(net[2], precision: 2)
    guard shares > 0, price > 0, amount > 0, shares == nominalShares,
      rounded(shares * price) == gross, gross == amount
    else { throw freiburgerInvalid("Stückzahl, Kurs und Belastungsbetrag widersprechen sich.") }

    let tradeDate = try importDate(date + " " + execution[2])
    let security = try freiburgerSecurity(
      position[2] + " " + position[3], isin: position[5], valor: position[4],
      context: context, result: &result)
    try appendImportTransaction(
      &result, context, type: "BUY", date: tradeDate, amount: decimalString(amount),
      currency: "CHF", shares: decimalString(shares), securityID: security.id, note: note)
  } catch {
    result.transactions.removeAll()
    result.securities.removeAll()
    result.errors.append(error.localizedDescription)
  }
  return result
}

private func freiburgerSecurity(
  _ name: String, isin: String, valor: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
  let matches = context.existingSecurities.filter { $0.isin == isin || $0.wkn == valor }
  let active = matches.filter { $0.retired != true }
  let candidates = active.isEmpty ? matches : active
  if let existing = candidates.first {
    guard candidates.count == 1, existing.currency == "CHF", existing.isin == nil || existing.isin == isin else {
      throw freiburgerInvalid("ISIN, Valor oder Währung der vorhandenen Wertpapiere widersprechen dem Beleg.")
    }
    return existing
  }

  // PP stores the Swiss Valor number in the WKN field. Standard WKN entry keeps its existing behavior.
  var newSecurityContext = context
  newSecurityContext.existingSecurities = []
  var security = try importSecurity(
    &result, newSecurityContext, name: name, isin: isin, currency: "CHF")
  security.wkn = valor
  result.securities[result.securities.index(before: result.securities.endIndex)] = security
  return security
}

private func freiburgerField(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let matches = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard matches.count == 1 else { throw freiburgerInvalid("\(label) fehlt oder ist mehrdeutig.") }
  return matches[0]
}

private func freiburgerValue(_ text: String, precision: Int) throws -> Decimal {
  decimalValue(try importNumber(text, locale: "en", precision: precision))
}

private func freiburgerInvalid(_ message: String) -> PortfolioIOError {
  .invalid("Freiburger Kantonalbank: " + message)
}
