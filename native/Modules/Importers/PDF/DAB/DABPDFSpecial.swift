import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendDABDelivery(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
  if dabFirst(text, #"^Split(?: |$)"#) != nil {
    throw dabInvalid("Aktiensplit bitte separat mit dem Split-Assistenten erfassen.")
  }
  if dabFirst(text, #"^Freie Lieferung(?: |$)"#) != nil {
    throw dabInvalid("Freie Lieferung wird mit diesem Beleg nicht verarbeitet.")
  }
  let outbound = dabFirst(text, #"^Wir lieferten zu Lasten Ihres Depots"#) != nil
  let type = outbound ? "DELIVERY_OUTBOUND" : "DELIVERY_INBOUND"
  let position = try dabTradePosition(text)
  let net = try dabOne(
    text, "^(\(dabDay)) +[0-9]+ +([A-Z]{3}) +([0-9.,]+)$", "Ein-/Ausbuchungsbetrag")
  guard net[2] == position.currency else {
    throw dabInvalid("Lieferwährung widerspricht der Position.")
  }
  let currency = net[2]
  let amount = try dabAmount(net[3])
  let day = net[1]
  let shares = position.shares
  let name = position.name
  let isin = position.isin
  let security = try dabSecurity(&result, context, name: name, isin: isin, currency: currency)
  let units = try dabCostUnits(text, currency: currency, securityCurrency: currency, fx: nil)
  try appendImportTransaction(
    &result, context, type: type, date: try importDate(day), amount: decimalString(amount),
    currency: currency, shares: decimalString(shares), securityID: security.id,
    units: units, note: dabNote(text))
}

private func dabTaxNote(_ text: String) -> String? {
  guard let header = dabFirst(text, #"^(?:Kunden|Depot)-Nr\. (Abrechnungs-Nr\.) .*$"#),
    let range = text.range(of: header[0]),
    let ref = dabFirst(String(text[range.upperBound...]), #"^[0-9]+ (.*) /.*$"#)
  else { return nil }
  return header[1] + " " + ref[1].trimmingCharacters(in: .whitespaces)
}

func appendDABTaxDocument(_ text: String, context: ImportContext, result: inout ImportPreview)
  throws
{
  var security: Security?
  var shares = Decimal.zero
  var note = dabTaxNote(text)
  let type: String
  let date: String
  let currency: String
  let amount: Decimal
  if dabFirst(text, #"^Steuerbelastung "#) != nil {
    guard dabFirst(text, #"^Steuerpflichtige Vorabpauschale "#) != nil else {
      throw dabInvalid("Unbekannter Steuerbelastungsbeleg.")
    }
    let position = try dabOne(
      text,
      "^Gattungsbezeichnung ISIN\\n(.*) (\(dabID))\\nNominal .*\\nSTK ([0-9.,]+) \(dabDay) \(dabDay) ([A-Z]{3}) [0-9.,]+$",
      "Vorabpauschalenposition")
    shares = try dabNumber(position[3])
    let net = try dabOne(text, "^(\(dabDay)) +[0-9]+ +([A-Z]{3}) +([0-9.,]+)$", "Steuerbelastung")
    date = try importDate(net[1])
    currency = net[2]
    amount = try dabAmount(net[3])
    type = "TAXES"
    try dabCheckTaxAmount(text, amount: amount, currency: currency)
    if amount == 0 {
      let reason = "Vorabpauschale ohne Steuerbelastung."
      result.skippedItems = [
        ImportSkippedItem(
          reason: reason, date: date, amount: "0", currency: currency,
          shares: decimalString(shares), isin: position[2])
      ]
      result.warnings.append("DAB: \(reason) Keine Buchung und keine Wertpapieranlage.")
      return
    }
    security = try dabSecurity(
      &result, context, name: position[1], isin: position[2], currency: position[4])
  } else {
    let correction = dabFirst(
      text, "^(Steuerliche Korrektur) zu Ihrer (Abrechnung Nr\\..* vom \(dabDay)).*$")
    if let correction {
      let position = try dabTradePosition(text)
      shares = position.shares
      security = try dabSecurity(
        &result, context, name: position.name, isin: position.isin, currency: position.currency)
      let suffix = correction[1] + " " + correction[2]
      note = note.map { $0 + " | " + suffix } ?? suffix
    } else if let year = dabFirst(text, #"^Steuerausgleich f.r das Jahr ([0-9]{4})$"#) {
      let suffix = "Steuerausgleich " + year[1]
      note = note.map { $0 + " | " + suffix } ?? suffix
    } else {
      throw dabInvalid("Unbekannter Steuerausgleich.")
    }
    let net = try dabOne(
      text,
      "^Wert (?:Konto-Nr\\. )?Betrag zu Ihren Gunsten\\n(\(dabDay)) +(?:[0-9]+ +)?([A-Z]{3}) +([0-9.,]+)$",
      "Steuergutschrift")
    date = try importDate(net[1])
    currency = net[2]
    amount = try dabAmount(net[3])
    type = "TAX_REFUND"
    try dabCheckTaxAmount(text, amount: amount, currency: currency)
  }
  try appendImportTransaction(
    &result, context, type: type, date: date, amount: decimalString(amount), currency: currency,
    shares: decimalString(shares), securityID: security?.id, note: note)
}
