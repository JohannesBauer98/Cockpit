import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private let targoMonths = [
  "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
  "September", "Oktober", "November", "Dezember",
]

func appendTargobankTax(_ text: String, preceding: String, trade: Bool, legacy: Bool,
                        context: ImportContext, result: inout ImportPreview) throws -> TargobankTaxAttachment {
  let position = try TargoPosition(text, legacy: legacy)
  let direction: String, date: String
  if legacy {
    direction = "DIVIDENDS"
    let dates = regexMatches(preceding, "^.+, [^\\n]* (\(targoDay))$", options: .anchorsMatchLines)
    guard let documentDate = dates.last else { throw targoError("Datierung der älteren Steuerbeilage fehlt.") }
    date = try importDate(documentDate[1])
  } else if trade {
    let type = try targoMatch(text, "^Transaktionstyp (Kauf|Verkauf)$", "Transaktionstyp")[1]
    direction = type == "Kauf" ? "BUY" : "SELL"
    date = try targoTradeDate(text)
  } else {
    direction = "DIVIDENDS"
    if let cashDate = try targoOptional(text,
        "^Belastung Ihres Kontos .+ mit Wertstellung zum (\\d{1,2})\\. ([^ ]+) (\\d{4})\\.$",
        "Steuerwertstellung") {
      guard let month = targoMonths.firstIndex(of: cashDate[2]), let day = Int(cashDate[1]),
            let year = Int(cashDate[3]) else { throw targoError("Ungültige Steuerwertstellung.") }
      date = try importDate(String(format: "%04d-%02d-%02d", year, month + 1, day))
    } else {
      guard regexFirst(text, #"(?m)^Belastung Ihres Kontos"#) == nil else {
        throw targoError("Steuerwertstellung hat ein unbekanntes Format.")
      }
      date = try importDate(targoMatch(text, "^Ex-Tag (\(targoDay))$", "Ex-Tag der Steuerbeilage")[1])
    }
  }

  let amount: Decimal, gross: Decimal, currency: String
  if let tax = try targoOptional(text, "^Gesamtsumme Steuern \(targoMoney)$", "Gesamtsumme Steuern") {
    let income = try targoMatch(text, "^Ertr.ge(?:/Verluste| / Verluste nach .20 EStG) \(targoMoney)$", "Erträge/Verluste")
    let assessment = try targoMatch(text, "^Bemessungsgrundlage \(targoMoney)$", "Bemessungsgrundlage")
    let exemption = try targoOptional(text, "^Teilfreistellung \\(§ 20 InvStG\\) \(targoNumber) % - \(targoMoney)$",
                                      "Teilfreistellung")
    currency = tax[2]
    guard income[2] == currency, assessment[2] == currency, (exemption?.last ?? currency) == currency else {
      throw targoError("Steuerbeilage enthält widersprüchliche Währungen.")
    }
    let taxable = try targoValue(income[1]) + (exemption.map { try targoValue($0[1]) } ?? .zero)
    let basis = try targoValue(assessment[1])
    gross = taxable > 0 ? max(taxable, basis) : taxable
    let displayedTax = try targoValue(tax[1])
    let components = try [
      #"Kapitalertragsteuer \(KESt\):"#, "Solidaritätszuschlag auf KESt:", "Kirchensteuer auf KESt:",
    ].reduce(Decimal.zero) { sum, label in
      let row = try targoMatch(text, "^\(label) \(targoMoney)$", "Steuerbestandteil")
      guard row[2] == currency else { throw targoError("Steuerbestandteile haben verschiedene Währungen.") }
      return try sum + targoValue(row[1])
    }
    guard components == displayedTax else { throw targoError("Steuerbestandteile stimmen nicht mit der Gesamtsumme überein.") }
    amount = displayedTax + gross - taxable
  } else {
    guard direction == "SELL" else { throw targoError("Gesamtsumme Steuern fehlt.") }
    let loss = try targoMatch(text, "^Ver.u.erungsverlust - \(targoMoney)$", "Veräußerungsverlust")
    let income = try targoMatch(text, "^Ertr.ge/Verluste - \(targoMoney)$", "Erträge/Verluste")
    guard loss[1] == income[1], loss[2] == income[2] else {
      throw targoError("Ausgewiesene Verkaufsverluste widersprechen sich.")
    }
    currency = income[2]
    amount = .zero
    gross = .zero
  }

  let price = try targoOptional(text, "^(?:Kurs|Preis vom) .+ ([A-Z]{3})$", "Kurswährung")
  let note = try targoMatch(text, "^Transaktionsreferenz(?: TR)? (.+)$", "Transaktionsreferenz")[1]
  let target = try targoTarget(context, currency: currency)
  guard !target.accountId.isEmpty else { throw targoError("Zielkonto für die Steuerbeilage fehlt.") }
  var transactionID: String?
  if amount > 0 {
    let security = try position.security(context, currency: price?[1] ?? currency, in: &result)
    try appendImportTransaction(&result, target, type: "TAXES", date: date, amount: decimalString(amount),
      currency: currency, shares: position.shares, securityID: security.id, note: "Tr.-Nr.: " + note)
    transactionID = result.transactions.last?.id
  } else {
    let skipped = ImportSkippedItem(reason: "Steuerbeilage ohne Zahlbetrag", date: date, amount: "0",
      currency: currency, shares: position.shares, isin: position.isin)
    result.skippedItems = (result.skippedItems ?? []) + [skipped]
  }
  return TargobankTaxAttachment(id: UUID().uuidString, transactionID: transactionID,
    primaryType: direction, isin: position.isin, wkn: position.wkn, date: date, shares: position.shares,
    currency: currency, accountID: target.accountId, amount: decimalString(amount),
    gross: decimalString(gross), note: "Tr.-Nr.: " + note)
}
