import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on UmweltbankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let umweltBankSource = "UmweltBank AG"
private let umweltBankBuyTitle = #"^Wertpapier Abrechnung Kauf(?:$|[- ].*)"#
private let umweltBankAccountTitle = #"^[A-Z]{3}-Konto Kontonummer\b"#
let umweltBankDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let umweltBankNumber = #"[0-9][0-9.,]*"#
let umweltBankISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let umweltBankWKN = #"[A-Z0-9]{6}"#

func isUmweltBankDocument(_ raw: String) -> Bool {
  let rows = UmweltBankRows(raw)
  return rows.has(#"^UmweltBank AG(?:$| · )"#)
    && (rows.has(umweltBankBuyTitle) || rows.has(umweltBankAccountTitle))
}

func parseUmweltBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: umweltBankSource)
  do {
    let rows = UmweltBankRows(raw)
    let buy = rows.has(umweltBankBuyTitle)
    let account = rows.has(umweltBankAccountTitle)
    guard buy != account, !rows.has(#"^(?:Storno|Stornierung|Annullierung)(?: |:|$)"#) else {
      throw umweltBankError("Belegtyp ist mehrdeutig oder nicht unterstützt")
    }
    if buy {
      try umweltBankBuy(rows, context: context, preview: &preview)
    } else {
      try umweltBankStatement(rows, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: umweltBankSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct UmweltBankRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    guard let item = try optional(pattern, label) else {
      throw umweltBankError("\(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let matches = lines.compactMap { regexFirst($0, pattern) }
    guard matches.count <= 1 else { throw umweltBankError("\(label) ist mehrdeutig") }
    return matches.first
  }
}

func umweltBankError(_ message: String) -> PortfolioIOError {
  .invalid("UmweltBank: " + message)
}

func umweltBankAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

func umweltBankBuyPosition(
  name: String, isin: String, wkn: String, currency: String, date: String, shares: Decimal,
  amount: Decimal, units: [TransactionUnit] = [], note: String?, context: ImportContext,
  preview: inout ImportPreview
) throws {
  let security = try importSecurity(
    &preview, context, name: name, isin: isin, wkn: wkn, currency: currency)
  guard security.currency == currency, security.isin == nil || security.isin == isin,
    security.wkn == nil || security.wkn == wkn
  else { throw umweltBankError("ISIN, WKN oder Währung widerspricht dem Bestand") }
  try appendImportTransaction(
    &preview, context, type: "BUY", date: date, amount: decimalString(amount),
    currency: currency, shares: decimalString(shares), securityID: security.id, units: units,
    note: note)
}

private func umweltBankBuy(
  _ rows: UmweltBankRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(umweltBankBuyTitle, "Kaufabrechnung")
  _ = try rows.one(#"\bKundennummer\b"#, "Kundennummer")
  let position = try rows.one(
    #"^Stück (\#(umweltBankNumber)) (.+) (\#(umweltBankISIN)) \((\#(umweltBankWKN))\)$"#,
    "Wertpapierposition")
  let price = try rows.one(
    #"^Ausführungskurs (\#(umweltBankNumber)) ([A-Z]{3})(?: .*)?$"#, "Ausführungskurs")
  guard let index = rows.lines.firstIndex(of: position[0]), index + 1 < rows.lines.count,
    let priceIndex = rows.lines.firstIndex(of: price[0]), index + 1 < priceIndex
  else { throw umweltBankError("Ausführungskurs und Wertpapier sind nicht eindeutig zugeordnet") }
  let continuation = rows.lines[index + 1]
  let name =
    continuation.hasPrefix("Handels-/Ausführungsplatz")
    ? position[2] : position[2] + " " + continuation
  let execution = try rows.one(
    #"^Schlusstag(?:/-Zeit)? (\#(umweltBankDay))(?: ([0-9]{2}:[0-9]{2}:[0-9]{2}))?(?: .*)?$"#,
    "Schlusstag")
  guard execution[0].hasPrefix("Schlusstag/-Zeit ") == !execution[2].isEmpty else {
    throw umweltBankError("Schlusstag und Handelszeit widersprechen sich")
  }
  let date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
  let shares = try umweltBankAmount(position[1], precision: 8)
  guard shares > 0, try umweltBankAmount(price[1], precision: 8) > 0 else {
    throw umweltBankError("Kurs und Stückzahl müssen positiv sein")
  }

  let financials = try umweltBankFinancials(rows, currency: price[2])
  let note = try rows.optional(#"\b(Auftragsnummer .+)$"#, "Auftragsnummer")?[1]
  try umweltBankBuyPosition(
    name: name, isin: position[3], wkn: position[4], currency: price[2], date: date,
    shares: shares, amount: financials.amount, units: financials.units, note: note,
    context: context, preview: &preview)
}

private func umweltBankFinancials(
  _ rows: UmweltBankRows, currency: String
) throws -> (amount: Decimal, units: [TransactionUnit]) {
  let printed = try rows.one(
    #"^Ausmachender Betrag (\#(umweltBankNumber))- ([A-Z]{3})$"#, "ausmachender Betrag")
  let gross = try rows.one(
    #"^Kurswert (\#(umweltBankNumber))- ([A-Z]{3})$"#, "Kurswert")
  let provision = try rows.optional(
    #"^Provision \#(umweltBankNumber) % vom Kurswert (\#(umweltBankNumber))- ([A-Z]{3})$"#,
    "Provision")
  let fixedFee = try rows.optional(
    #"^Entgelt (\#(umweltBankNumber))- ([A-Z]{3})$"#, "Entgelt")
  let rebate = try rows.optional(
    #"^Kundenbonifikation (\#(umweltBankNumber)) % vom Ausgabeaufschlag (\#(umweltBankNumber)) ([A-Z]{3})$"#,
    "Kundenbonifikation")
  guard
    [printed[2], gross[2], provision?[2], fixedFee?[2], rebate?[3]].compactMap({ $0 })
      .allSatisfy({ $0 == currency }),
    !rows.has(#"^(?:Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer|Fremdspesen)\b"#),
    rows.has(#"^Provision\b"#) == (provision != nil),
    rows.has(#"^Entgelt\b"#) == (fixedFee != nil),
    rows.has(#"^Kundenbonifikation\b"#) == (rebate != nil),
    fixedFee == nil || rebate != nil
  else { throw umweltBankError("Währung, Entgelt oder Bonifikation ist nicht eindeutig belegt") }

  let amount = try umweltBankAmount(printed[1])
  let grossAmount = try umweltBankAmount(gross[1])
  let discount = try rebate.map { try umweltBankAmount($0[2]) } ?? 0
  let fees = try [provision, fixedFee].compactMap { $0 }.map { try umweltBankAmount($0[1]) }
  guard amount > 0, grossAmount > 0, discount <= grossAmount,
    amount == grossAmount + fees.reduce(Decimal.zero, +) - discount
  else { throw umweltBankError("Kurswert, Gebühren und Bonifikation ergeben nicht den Zahlbetrag") }
  // At a 100% bonus, PP substitutes market value less the bonus for the payment amount.
  if rebate?[1] == "100", amount != grossAmount - discount {
    throw umweltBankError(
      "Der gedruckte Zahlbetrag weicht bei 100 % Bonifikation vom Originalimport ab")
  }
  return (
    amount,
    fees.filter { $0 > 0 }.map {
      TransactionUnit(type: "FEE", amount: decimalString($0), currency: currency)
    }
  )
}
