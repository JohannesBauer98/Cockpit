import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func wirCash(
  _ rows: WirRows, kind: String, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(kind, "Kontobeleg")
  let type: String
  let date: String
  let currency: String
  let amount: Decimal
  let note: String?
  switch kind {
  case wirDepositTitle:
    let row = try rows.one(
      #"^(?:Gutschrift: Valuta|Credit: Value date|Montant crédité: Valeur) (\#(wirDay)) ([A-Z]{3}) (\#(wirNumber))$"#,
      "Einzahlung")
    let total = try rows.optional(
      #"^(?:Zahlungseingang: Betrag|Incoming payment: Amount|Versement: Montant) ([A-Z]{3}) (\#(wirNumber))$"#,
      "Zahlungseingang")
    date = try importDate(row[1])
    currency = row[2]
    amount = try wirAmount(row[3])
    if let total {
      guard total[1] == currency, try wirAmount(total[2]) == amount else {
        throw PortfolioIOError.invalid("WIR Bank: Einzahlung und Gutschrift widersprechen sich")
      }
    }
    type = "DEPOSIT"
    note = try rows.optional(
      #"^(?:Zahlungseingang von|Incoming payment from|Mode de versement|Deposit by): (.+)$"#,
      "Zahlungsreferenz")?[1]
  case wirInterestTitle:
    let day = try rows.one(
      #"^(?:Am |On |Nous avons crédité le ?)(\#(wirDay)) (?:haben wir (?:Ihrem Konto|Ihnen) gutgeschrieben|we have credited (?:you|your account)|les intérêts suivants):$"#,
      "Zinsdatum")
    let row = try rows.one(
      #"^(?:Zinsgutschrift|Interest credit|Interest amount|Intérêts créditeurs): ([A-Z]{3}) (\#(wirNumber))$"#,
      "Zinsgutschrift")
    let total = try rows.optional(
      #"^(?:Verrechneter Betrag|Charged amount|Amount credited|Montant crédité): ([A-Z]{3}) (\#(wirNumber))$"#,
      "Gebuchter Zins")
    date = try importDate(day[1])
    currency = row[1]
    amount = try wirAmount(row[2])
    if let total {
      guard total[1] == currency, try wirAmount(total[2]) == amount else {
        throw PortfolioIOError.invalid("WIR Bank: Zinsertrag und Gutschrift widersprechen sich")
      }
    }
    let rate = try rows.optional(
      #"^((?:Zinssatz|Interest rate|Taux d[’']intérêt): \#(wirNumber)%)$"#, "Zinssatz")?[1]
    let period = try rows.optional(
      #"^((?:Zinsperiode|Interest period|Période d[’']intérêt): .+)$"#, "Zinsperiode")?[1]
    type = "INTEREST"
    if let rate, let period {
      note = rate + " | " + period
    } else {
      note = nil
    }
  default:
    let row = try rows.one(
      #"^(?:Verrechneter Betrag|Charged amount|Montant débité): (?:Valuta|Value date|Valeur) (\#(wirDay)) ([A-Z]{3}) (-?\#(wirNumber))$"#,
      "Gebührenbelastung")
    date = try importDate(row[1])
    currency = row[2]
    let signed = try wirAmount(row[3])
    guard signed <= 0 else {
      throw PortfolioIOError.invalid("WIR Bank: Gebührenbelastung hat ein unplausibles Vorzeichen")
    }
    amount = abs(signed)
    if amount == 0 {
      preview.warnings.append("Die ausgewiesene Nullgebühr erzeugt keine Buchung.")
      preview.skippedItems = [
        ImportSkippedItem(
          reason: "Buchung wird nicht unterstützt bzw. benötigt.", date: date, amount: "0",
          currency: currency, shares: "0")
      ]
      return
    }
    type = "FEES"
    if let local = try rows.optional(
      #"^(?:Effektive|Effective) (VIAC Verwaltungsgebühr|VIAC administration fee|VIAC p\.a\.).*: (\#(wirNumber)%)(?: .*)?$"#,
      "Verwaltungsgebühr")
    {
      note = local[1] + ": " + local[2]
    } else {
      note = try rows.optional(
        #"^(Commission de gestion effective VIAC.*: \#(wirNumber)%)(?: .*)?$"#,
        "Verwaltungsgebühr")?[1]
    }
  }
  guard amount > 0 else { throw PortfolioIOError.invalid("WIR Bank: Betrag muss positiv sein") }
  try appendImportTransaction(
    &preview, context, type: type, date: date, amount: decimalString(amount), currency: currency,
    note: note)
}
