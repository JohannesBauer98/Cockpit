import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func unicreditUnits(_ text: String, currency: String) throws -> [TransactionUnit] {
  let charges = [
    #"Brokerkommission\*"#, #"Transaktionsentgelt\*"#, "Provision", #"Wertpapierprovision\*"#,
  ]
  var fees: [[String]] = []
  for label in charges {
    if let fee = try unicreditOptional(text, "^\(label) \(unicreditMoney)-?(?: .*)?$", "Provision oder Entgelt") {
      fees.append(fee)
    }
  }
  fees += regexMatches(text, "^(?:USt aus Spesen \(unicreditNumber) %|Eigene Spesen) \(unicreditMoney)-?$",
                       options: .anchorsMatchLines)
  let taxes = regexMatches(text, "^(?:Auslandskest|US-Tax) \(unicreditNumber) % \(unicreditMoney)-$",
                           options: .anchorsMatchLines)
  var units: [TransactionUnit] = []
  for (rows, type) in [(fees, "FEE"), (taxes, "TAX")] {
    for row in rows {
      guard row[1] == currency else { throw unicreditError("Gebühren- oder Steuerwährung weicht vom Zahlbetrag ab.") }
      units.append(TransactionUnit(type: type, amount: decimalString(try unicreditAmount(row[2])), currency: currency))
    }
  }
  return units
}

func unicreditCharges(_ units: [TransactionUnit]) -> Decimal {
  units.reduce(.zero) { $0 + decimalValue($1.amount) }
}

func appendUnicreditIncome(_ text: String, austrian: Bool, context: ImportContext,
                           preview: inout ImportPreview) throws {
  let net = try unicreditMatch(text,
    "(?i)^(?:Valuta|Wert) (\(unicreditDay)) Gutschrift \(unicreditMoney)$", "Dividendengutschrift")
  let amount = try unicreditAmount(net[3])
  let currency = net[2]
  let security: Security, shares: String, note: String?, gross: [String]
  if austrian {
    let position = try unicreditMatch(text,
      "^ISIN: \(unicreditISIN) Stk\\. (\(unicreditNumber)) (.+)$\\n[WI]KN: \(unicreditWKN) (.+)$", "Kupon-Wertpapier")
    gross = try unicreditMatch(text,
      "(?i)^zahlbar mit \(unicreditNumber) /Stk\\. \(unicreditMoney)$", "Bruttokupon")
    let references = Set(regexMatches(text, #"^Bel\.Nr\.: (.+)$"#, options: .anchorsMatchLines).map { $0[1] })
    guard references.count == 1, let reference = references.first else { throw unicreditError("Kuponbelegnummer ist nicht eindeutig.") }
    let booking = try unicreditMatch(text, "^Amount (\(unicreditNumber)) ([A-Z]{3})$", "Elektronischer Buchungsbetrag")
    let valueDate = try unicreditMatch(text, "^Value Date (\(unicreditDay))$", "Elektronische Wertstellung")
    guard booking[2] == currency, valueDate[1] == net[1], try unicreditAmount(booking[1]) == amount else {
      throw unicreditError("Elektronischer Umsatz und Kuponabrechnung widersprechen sich.")
    }
    security = try importSecurity(&preview, context, name: position[3] + " " + position[5],
                                  isin: position[1], wkn: position[4], currency: gross[1])
    shares = try importNumber(position[2], locale: "de")
    note = "Bel.-Nr.: " + reference
  } else {
    let position = try unicreditMatch(text,
      "^(.+) Wertpapierkennnummer \(unicreditWKN) / \(unicreditISIN)$\\n([^\\n]+)", "Wertpapier der Ausschüttung")
    gross = try unicreditMatch(text, "^zahlbar mit [A-Z]{3} \(unicreditNumber) Bruttobetrag \(unicreditMoney)$",
                                "Bruttoausschüttung")
    let quantity = try unicreditMatch(text, "^St.ck (\(unicreditNumber))$", "Stückzahl")
    security = try importSecurity(&preview, context, name: position[1] + " " + position[4],
                                  isin: position[3], wkn: position[2], currency: gross[1])
    shares = try importNumber(quantity[1], locale: "de")
    let reference = try unicreditOptional(text, "^Referenz (.+)$", "Referenz")
    note = reference.map { "Ref.-Nr.: " + $0[1] }
  }
  let units = try unicreditUnits(text, currency: currency)
  guard gross[1] == currency, amount > 0, try amount + unicreditCharges(units) == unicreditAmount(gross[2]) else {
    throw unicreditError("Bruttoertrag, Abzüge und Gutschrift stimmen nicht überein.")
  }
  try appendImportTransaction(&preview, unicreditTarget(context, currency), type: "DIVIDENDS",
    date: importDate(net[1]), amount: decimalString(amount), currency: currency, shares: shares,
    securityID: security.id, units: units, note: note)
}

func appendUnicreditAdvanceTax(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let id = try unicreditMatch(text,
    "^St\\. (\(unicreditNumber)) (.+) \(unicreditWKN)$\\n([^\\n]+) \(unicreditISIN)$", "Wertpapier der Vorabpauschale")
  let date = try unicreditMatch(text, "^Valuta (\(unicreditDay))(?: .*)?$", "Valuta")[1]
  let net = try unicreditMatch(text, "^Belastung/Gutschrift \(unicreditMoney)([+-]?)$", "Betrag der Vorabpauschale")
  let reference = try unicreditOptional(text,
    #"^Buchungs-Kontonummer Steuer-Informationsbeleg-Nr\..*$\n.* (\d+/\d+/\d+)$"#, "Steuerbelegnummer")
  let code = net[1]
  let amount = try unicreditAmount(net[2])
  let type = net[3] == "-" || amount == 0 ? "TAXES" : "TAX_REFUND"
  let components = regexMatches(text,
    "^(?:Kapitalertragsteuer \\(KESt\\)|Solidarit.tszuschlag \\(SolZ\\)|Kirchensteuer \\(KiSt\\)) \(unicreditNumber)% \(unicreditMoney)([+-]?)$",
    options: .anchorsMatchLines)
  let total = try components.reduce(Decimal.zero) { value, row in
    let component = try unicreditAmount(row[2])
    guard row[1] == code, component == 0 || (row[3] == "-") == (net[3] == "-") else {
      throw unicreditError("Steuerbestandteile weisen eine abweichende Währung oder Richtung auf.")
    }
    return value + component
  }
  guard !components.isEmpty, total == amount else { throw unicreditError("Steuerbestandteile und Zahlbetrag stimmen nicht überein.") }
  let timestamp = try importDate(date)
  let shares = try importNumber(id[1], locale: "de")
  if amount == 0 {
    preview.skippedItems = [ImportSkippedItem(reason: "Vorabpauschale ohne Zahlbetrag", date: timestamp,
      amount: "0", currency: code, shares: shares, isin: id[5])]
    preview.warnings.append("Die Vorabpauschale enthält keinen Zahlbetrag.")
    return
  }
  let security = try importSecurity(&preview, context, name: id[2] + " " + id[4],
                                    isin: id[5], wkn: id[3], currency: code)
  try appendImportTransaction(&preview, unicreditTarget(context, code), type: type, date: timestamp,
    amount: decimalString(amount), currency: code, shares: shares, securityID: security.id,
    note: reference.map { "Beleg-Nr.: " + $0[1] })
}
