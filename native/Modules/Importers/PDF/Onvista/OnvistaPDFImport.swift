import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 OnvistaPDFExtractor, native bounded port; no fixture-name/hash dispatch.
import Foundation
import PortfolioCore

func isOnvistaDocument(_ text: String) -> Bool {
  let explicit =
    regexFirst(
      text, "^(?:onvista bank|OnVista Bank|onvist a bank) .*(?:Frankfurt|Frankfur|Wildunger|Solms)",
      options: .anchorsMatchLines) != nil || text.contains("service@onvista-bank.de")
    || text.contains("Kreditinstitut OnVista Bank GmbH")
  let oldForm =
    text.contains("BELEGDRUCK=J") && text.contains("VERSANDARTENSCHLUESSEL=EBOX")
    && text.contains("Gattungsbezeichnung") && text.contains("Frankfurt am Main,")
    && text.contains("DEPOTUNTERBEZEICHNUNG=") && text.contains("SEITENNUMMER=")
  return explicit || oldForm
}
func onvistaMatchingRows(_ text: String, _ pattern: String) -> [[String]] {
  regexMatches(text, pattern, options: .anchorsMatchLines)
}
func onvistaUniqueRow(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  let rows = onvistaMatchingRows(text, pattern)
  guard rows.count == 1 else {
    throw PortfolioIOError.invalid("Onvista: \(label) fehlt oder ist mehrdeutig")
  }
  return rows[0]
}
func onvistaMoney(_ raw: String) throws -> String {
  try importNumber(raw, locale: "de", precision: 2)
}
func onvistaNote(_ text: String) -> String? {
  guard
    let kind = regexFirst(
      text, "(?:^| )((?:Abrechnungs|Ausf.hrungs)-Nr\\.)", options: .anchorsMatchLines)?[1],
    let n = regexFirst(text, "^.* ([0-9]+) / \(pdfDay).*$", options: .anchorsMatchLines)?[1]
  else { return nil }
  return kind + " " + n
}
struct OnvistaPosition {
  var name: String
  let isin: String
  let shares: String
  let currency: String
  let row: String
  init(_ text: String, defaultCurrency: String) throws {
    let lines = text.components(separatedBy: "\n")
    let indices = lines.indices.filter { lines[$0].hasPrefix("Gattungsbezeichnung") }
    guard indices.count == 1, let i = indices.first, i + 2 < lines.count,
      let head = regexFirst(lines[i + 1], "^(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9])$")
    else { throw PortfolioIOError.invalid("Onvista: Wertpapierkopf fehlt/mehrdeutig") }
    isin = head[2]
    name = head[1]
    if lines[i].contains("Fälligkeit") {
      name = name.replacingOccurrences(
        of: "(?: [0-9]{2}\\.[0-9]{2}\\.[0-9]{2,4}){1,2}$", with: "", options: .regularExpression)
    }
    let extra = lines[i + 2].replacingOccurrences(
      of: "^[0-9]{2}\\.[0-9]{2}\\.[0-9]{2,4} ", with: "", options: .regularExpression)
    if !extra.hasPrefix("Nominal") { name += " " + extra }
    let positions = onvistaMatchingRows(text, "^(STK|[A-Z]{3}) ([0-9.,]+)(.*)$").filter {
      $0[1] == "STK" || $0[3].hasSuffix(" %")
    }
    guard positions.count == 1 else {
      throw PortfolioIOError.invalid("Onvista: Stück-/Nominalzeile mehrdeutig")
    }
    let p = positions[0]
    row = p[0]
    shares = decimalString(
      decimalValue(try importNumber(p[2], locale: "de")) / (p[1] == "STK" ? 1 : 100))
    if p[1] != "STK" {
      currency = p[1]
    } else if let code = regexFirst(p[3], "(?:^| )([A-Z]{3}) [0-9.,]+$") {
      currency = code[1]
    } else if let code = regexFirst(
      text, "^(?:Abfindung zu:|Aussch.ttungsbetrag pro St.ck)\\n([A-Z]{3}) [0-9.,]+$",
      options: .anchorsMatchLines)
    {
      currency = code[1]
    } else {
      currency = defaultCurrency
    }
  }
}
struct OnvistaSettlement {
  let date: String
  let amount: String
  let currency: String
  let fx: OnvistaFX?
  init(_ text: String) throws {
    let rows = onvistaMatchingRows(
      text, "^(\(pdfDay)) [0-9]+ (?:(?:([A-Z]{3})/([A-Z]{3}) ([0-9.,]+)) )?([A-Z]{3}) ([0-9.,]+)$")
    guard rows.count == 1 else {
      throw PortfolioIOError.invalid("Onvista: Geldbuchung fehlt oder ist mehrdeutig")
    }
    let r = rows[0]
    date = try importDate(r[1])
    currency = r[5]
    amount = try onvistaMoney(r[6])
    fx = r[2].isEmpty ? nil : try OnvistaFX(base: r[2], foreign: r[3], rate: r[4])
    guard fx == nil || fx?.base == currency else {
      throw PortfolioIOError.invalid("Onvista: Kursrichtung widerspricht Geldbuchung")
    }
  }
}
func parseOnvistaPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  let text = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map {
    $0.trimmingCharacters(in: .whitespaces)
  }.joined(separator: "\n")
  var result = ImportPreview(source: "Onvista Bank")
  do {
    guard
      onvistaMatchingRows(
        text,
        "^(?:Postbank|Trade Republic Bank GmbH|Deutsche Bank Privat- und Gesch.ftskunden AG|ING-DiBa AG)$"
      ).isEmpty
    else { throw PortfolioIOError.invalid("Onvista: mehrere Absender im Dokument") }
    guard isOnvistaDocument(text) else {
      throw PortfolioIOError.invalid("Onvista-Absender/Formularkennung fehlt")
    }
    guard !text.contains("Im Zuge der Geldzahlung erfolgt die Ausbuchung der Rechte.") else {
      throw PortfolioIOError.invalid(
        "Onvista: Original markiert zusätzliche Rechteausbuchung als nicht importierbar")
    }
    guard onvistaMatchingRows(text, "^Storno - Dividendengutschrift$").isEmpty else {
      throw PortfolioIOError.invalid(
        "Onvista: Original markiert Dividendenstorno als nicht importierbar")
    }
    guard
      onvistaMatchingRows(
        text,
        "^(?:Freier Erhalt|Freie Lieferung|Umtausch|Einbuchung von Rechten|Kapitalherabsetzung|Kapitalerh.hung|Fusion|(?:Reverse )?Split)(?: |$).*$"
      ).isEmpty
    else {
      throw PortfolioIOError.invalid(
        "Onvista: Originalgeschützte Kapitalmaßnahme benötigt eigene Zuordnung")
    }
    if regexFirst(text, "^(?:Kontoauszug|KONTOAUSZUG) Nr\\.", options: .anchorsMatchLines) != nil {
      try onvistaStatement(text, context: context, result: &result)
    } else {
      guard onvistaMatchingRows(text, "^Storno(?: |$).*$").isEmpty else {
        throw PortfolioIOError.invalid("Onvista: Storno benötigt manuelle Zuordnung")
      }
      var blocks: [String] = []
      for block in text.components(separatedBy: "BELEGDRUCK=J") where !block.isEmpty {
        if block.contains("Gattungsbezeichnung") {
          blocks.append(block)
        } else if !blocks.isEmpty {
          blocks[blocks.count - 1] += "\n" + block
        }
      }
      if blocks.isEmpty { blocks = [text] }
      var refunds: [Transaction] = []
      for block in blocks {
        if !onvistaMatchingRows(block, "^Reinvestierung .*$").isEmpty {
          try onvistaReinvestment(block, context: context, result: &result)
          continue
        }
        let position = try OnvistaPosition(block, defaultCurrency: context.baseCurrency)
        let dates = regexMatches(position.row, pdfDay).map { $0[0] }
        if !onvistaMatchingRows(block, "^Steuerpflichtige Vorabpauschale .*$").isEmpty {
          let taxes = try onvistaUnits(block, currency: position.currency, fx: nil, fees: false)
          let settlements = onvistaMatchingRows(block, "^\(pdfDay) [0-9]+ [A-Z]{3} [0-9.,]+$")
          guard let day = dates.first else {
            throw PortfolioIOError.invalid("Onvista: Vorabpauschalendatum fehlt")
          }
          if settlements.isEmpty {
            guard taxes.isEmpty,
              let zero = regexFirst(
                block, "^zu versteuern ([A-Z]{3}) ([0-9.,]+)$", options: .anchorsMatchLines),
              try onvistaMoney(zero[2]) == "0", zero[1] == position.currency
            else {
              throw PortfolioIOError.invalid("Onvista: Vorabpauschale ohne belegte Nullsteuer")
            }
            appendOnvistaSkip(
              &result, position: position, date: try importDate(day), amount: "0",
              currency: position.currency,
              reason: "Original-PP überspringt steuerfreie Vorabpauschale; keine Nullbuchung.")
          } else {
            let money = try OnvistaSettlement(block)
            guard money.currency == position.currency,
              decimalValue(money.amount)
                == taxes.reduce(Decimal.zero, { $0 + decimalValue($1.amount) })
            else {
              throw PortfolioIOError.invalid(
                "Onvista: Vorabpauschale und Einzelsteuern widersprechen sich")
            }
            try appendOnvistaTransaction(
              &result, context, position, type: "TAXES", date: try importDate(day),
              amount: money.amount, currency: money.currency, note: onvistaNote(block))
          }
        } else if !onvistaMatchingRows(block, "^Wertlose Ausbuchung .*$").isEmpty {
          guard let day = dates.first else {
            throw PortfolioIOError.invalid("Onvista: Ausbuchungsdatum fehlt")
          }
          try appendOnvistaTransaction(
            &result, context, position, type: "DELIVERY_OUTBOUND", date: try importDate(day),
            amount: "0", currency: position.currency)
        } else if !onvistaMatchingRows(block, "^Registrierung .*$").isEmpty {
          let money = try OnvistaSettlement(block)
          let fees = onvistaMatchingRows(
            block, "^(?:Registrierungsgeb.hr|Dt\\. Umsatzsteuer) ([A-Z]{3}) ([0-9.,]+)-$")
          guard fees.count == 2, fees.allSatisfy({ $0[1] == money.currency }),
            try fees.reduce(Decimal.zero, { $0 + decimalValue(try onvistaMoney($1[2])) })
              == decimalValue(money.amount)
          else {
            throw PortfolioIOError.invalid(
              "Onvista: Registrierungsgebühr/Mehrwertsteuer widersprechen Netto")
          }
          try appendOnvistaTransaction(
            &result, context, position, type: "FEES", date: money.date, amount: money.amount,
            currency: money.currency,
            note: (onvistaNote(block).map { $0 + " | " } ?? "") + "Registrierung der Namens-Aktien")
        } else if !onvistaMatchingRows(
          block, "^(?:Ertr.gnisgutschrift aus Wertpapieren|aus Wertpapieren|Kapitalr.ckzahlung) .*$"
        ).isEmpty {
          try onvistaIncome(block, context: context, position: position, result: &result)
        } else {
          try onvistaTrade(
            block, context: context, position: position, result: &result, refunds: &refunds)
        }
      }
      result.transactions += refunds
    }
    guard !result.transactions.isEmpty || !(result.skippedItems ?? []).isEmpty else {
      throw PortfolioIOError.invalid("Onvista: keine unterstützte Buchung")
    }
    let codes: Set<String> = ["EUR", "USD", "GBP", "DKK", "JPY", "NOK"]
    guard
      result.transactions.allSatisfy({ codes.contains($0.currency) })
        && result.securities.allSatisfy({ codes.contains($0.currency) })
    else { throw PortfolioIOError.invalid("Onvista: Währung außerhalb geprüfter Teilmenge") }
  } catch {
    result.transactions = []
    result.securities = []
    result.skippedItems = nil
    result.errors.append(error.localizedDescription)
  }
  return result
}
func appendOnvistaTransaction(
  _ result: inout ImportPreview, _ context: ImportContext, _ p: OnvistaPosition, type: String,
  date: String, amount: String, currency: String, units: [TransactionUnit] = [],
  note: String? = nil, exDate: String? = nil
) throws {
  let s = try importSecurity(&result, context, name: p.name, isin: p.isin, currency: p.currency)
  guard s.currency == p.currency else {
    throw PortfolioIOError.invalid("Onvista: vorhandene Wertpapierwährung widerspricht Beleg")
  }
  try appendImportTransaction(
    &result, context, type: type, date: date, amount: amount, currency: currency, shares: p.shares,
    securityID: s.id, units: units, note: note)
  if exDate != nil { result.transactions[result.transactions.count - 1].exDate = exDate }
}
func appendOnvistaSkip(
  _ result: inout ImportPreview, position: OnvistaPosition, date: String, amount: String,
  currency: String, reason: String
) {
  result.skippedItems =
    (result.skippedItems ?? []) + [
      ImportSkippedItem(
        reason: reason, date: date, amount: amount, currency: currency, shares: position.shares,
        isin: position.isin)
    ]
  result.warnings.append(reason)
}
