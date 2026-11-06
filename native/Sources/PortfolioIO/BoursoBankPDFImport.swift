// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: BoursoBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let boursoSource = "BoursoBank"
private let boursoIssuer = #"(?mi)^Boursorama S\.A\.(?: |$)|\b(?:www\.)?boursobank\.com\b"#
private let boursoTradeTitle = #"(?m)^OPERATION (?:DE BOURSE|SUR OPC)$"#
private let boursoCouponsTitle = #"(?m)^COUPONS REMBOURSEMENTS : .+$"#
let boursoDay = #"\d{2}/\d{2}/\d{4}"#
let boursoNumber = #"(?:\d{1,3}(?: \d{3})+|\d+)(?:,\d+)?"#
let boursoMoney = #"(?:\d{1,3}(?: \d{3})+|\d+),\d{2}"#
let boursoISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#

func isBoursoBankDocument(_ raw: String) -> Bool {
  let text = boursoText(raw)
  let trades = regexFirst(text, boursoTradeTitle) != nil
  let coupons = regexFirst(text, boursoCouponsTitle) != nil
  guard trades || coupons else { return false }
  if regexFirst(text, boursoIssuer) != nil { return true }
  // Zwei öffentliche Altbelege haben keinen juristischen Absender im extrahierten Text.
  // Die Kombination aus Tabellenkopf, Steuerwohnsitz und Belegtyp identifiziert deren Layout.
  return trades && regexFirst(text, #"(?m)^.*Résident Français$"#) != nil
    && regexFirst(text, #"(?m)^(?:locale d'exécution|Date) Quantité Informations sur la valeur Informations sur l'exécution$"#) != nil
    && regexFirst(text, #"(?m)^(?:Compte PEA|.*de votre compte titres)$"#) != nil
}

func parseBoursoBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: boursoSource)
  do {
    let text = boursoText(raw)
    guard isBoursoBankDocument(raw) else { throw boursoError("Absender oder Beleglayout fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Annulation|Rectification|Storno)(?: |$)"#) == nil else {
      throw boursoError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let trades = regexMatches(text, boursoTradeTitle)
    let coupons = regexMatches(text, boursoCouponsTitle)
    if trades.count == 1, coupons.isEmpty {
      try appendBoursoTrade(text, context: context, preview: &preview)
    } else if trades.isEmpty, !coupons.isEmpty {
      try appendBoursoCoupons(text, context: context, preview: &preview)
    } else {
      throw boursoError("Unbekannte oder mehrdeutige Belegart.")
    }
  } catch {
    preview = ImportPreview(source: boursoSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

private func boursoText(_ raw: String) -> String {
  raw.replacingOccurrences(of: "\r\n", with: "\n").precomposedStringWithCanonicalMapping
    .components(separatedBy: .newlines).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    .joined(separator: "\n")
}

private func appendBoursoTrade(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let heading = try boursoMatch(text, "^(ACHAT COMPTANT|VENTE COMPTANT|SOUSCRIPTION|REPRISE)(?: .*)?$", "Buchungsart")
  let buy = heading[1] == "ACHAT COMPTANT" || heading[1] == "SOUSCRIPTION"
  let fund = heading[1] == "SOUSCRIPTION" || heading[1] == "REPRISE"
  let position = try boursoMatch(text, "^(\(boursoDay)) (\(boursoNumber)) (.+)$", "Wertpapierposition")
  let shares = try importNumber(position[2], locale: "de")
  let name = position[3].components(separatedBy: " Référence : ").first ?? position[3]
  let price = try boursoMatch(text,
    "^Code ISIN : \(boursoISIN) (?:Valeur liquidative|Cours ex.cu..) : (\(boursoNumber)) ([A-Z]{3})$", "ISIN und Ausführungskurs")
  let clock = try boursoOptional(text, "^(\\d{2}:\\d{2}:\\d{2})(?: .*)?$", "Ausführungszeit")
  let date = try boursoDate(position[1], time: clock?[1] ?? "00:00:00")
  let order = try boursoOptional(text, "^(?:\\d{2}:\\d{2}:\\d{2} )?Type d.ordre : (.+)$", "Auftragsart")
  let reference = try boursoOptional(text, "^(?:.* )?(Référence : .+)$", "Referenz")
  let note = [order?[1], reference?[1]].compactMap { $0 }.joined(separator: " | ")
  let cash = try boursoTradeAmounts(text, buy: buy, fund: fund, instrumentCurrency: price[3])
  let expectedGross = try rounded(decimalValue(shares) * boursoAmount(price[2], precision: 9))
  guard expectedGross == cash.nominalGross else {
    throw boursoError("Stückzahl, Ausführungskurs und Bruttobetrag widersprechen sich.")
  }
  let security = try importSecurity(&preview, context, name: name, isin: price[1], currency: price[3])
  var units = cash.units
  if let fx = cash.fx, security.currency != cash.currency {
    guard security.currency == price[3] else { throw boursoError("Devisenkurs passt nicht zur Wertpapierwährung.") }
    let reciprocal = 1 / fx.quote
    let lower = rounded(reciprocal, scale: 10, mode: .down)
    let rate = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
    units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(fx.converted),
      currency: cash.currency, forexAmount: decimalString(cash.nominalGross), forexCurrency: price[3],
      exchangeRate: decimalString(rate)), at: 0)
  }
  try appendImportTransaction(&preview, boursoTarget(context, cash.currency), type: buy ? "BUY" : "SELL",
    date: date, amount: decimalString(cash.amount), currency: cash.currency, shares: shares,
    securityID: security.id, units: units, note: note.isEmpty ? nil : note)
}

private func appendBoursoCoupons(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let headings = Set(regexMatches(text, #"(?m)^COUPONS REMBOURSEMENTS : .+$"#).map { $0[0] })
  let headers = Set(regexMatches(text,
    #"(?m)^coupon Quantit. Nom de la valeur \(code\) ((?:[A-Z]{3} ){5}[A-Z]{3})$"#).map { $0[1] })
  guard headings.count == 1, headers.count == 1, let fields = headers.first else {
    throw boursoError("Abrechnungsperiode oder Währung der Couponübersicht ist nicht eindeutig.")
  }
  let currencies = Set(fields.split(separator: " ").map(String.init))
  guard currencies.count == 1, let currency = currencies.first else {
    throw boursoError("Couponspalten weisen verschiedene Währungen auf.")
  }
  let summary = try boursoMatch(text, "^COUPONS : NETS FISCAUX (\(boursoMoney)) ([A-Z]{3})$", "Summe der Coupons")
  let redemptions = try boursoMatch(text, "^REMBOURSEMENTS : BRUTS GLOBAUX (\(boursoMoney)) ([A-Z]{3})$", "Summe der Rückzahlungen")
  guard summary[2] == currency, redemptions[2] == currency, try boursoAmount(redemptions[1]) == 0 else {
    throw boursoError("Nicht zugeordnete Rückzahlungen oder Währungen in der Couponübersicht.")
  }
  let rows = regexMatches(text, "^(\(boursoDay)) (\(boursoNumber)) (.+) \\(\(boursoISIN)\\) (.+)$",
                           options: .anchorsMatchLines)
  let dated = regexMatches(text, "^\(boursoDay) \(boursoNumber) ", options: .anchorsMatchLines)
  guard !rows.isEmpty, rows.count == dated.count else { throw boursoError("Mindestens eine Couponzeile ist unvollständig.") }
  let target = try boursoTarget(context, currency)
  var total = Decimal.zero
  for row in rows {
    try Task.checkCancellation()
    let columns = regexMatches(row[5], "(?:^| )(\(boursoMoney))(?= |$)")
    guard (3...4).contains(columns.count), columns.map({ $0[1] }).joined(separator: " ") == row[5] else {
      throw boursoError("Unbekannte Spaltenbelegung der Couponzeile.")
    }
    let amounts = try columns.map { try boursoAmount($0[1]) }
    let net = amounts[amounts.count - 1]
    let gross = amounts[0]
    guard net > 0, gross >= net, amounts[amounts.count - 2] == net,
          amounts.count == 4 || gross == net else {
      throw boursoError("Brutto, Steuergutschrift und Auszahlung einer Couponzeile widersprechen sich.")
    }
    let units = amounts.count == 4
      ? [TransactionUnit(type: "TAX", amount: decimalString(gross - net), currency: currency)] : []
    let security = try importSecurity(&preview, context, name: row[3], isin: row[4], currency: currency)
    try appendImportTransaction(&preview, target, type: "DIVIDENDS", date: boursoDate(row[1]),
      amount: decimalString(net), currency: currency, shares: importNumber(row[2], locale: "de"),
      securityID: security.id, units: units)
    total += net
  }
  guard total == (try boursoAmount(summary[1])) else {
    throw boursoError("Couponzeilen ergeben nicht die ausgewiesene Summe.")
  }
}

func boursoDate(_ raw: String, time: String = "00:00:00") throws -> String {
  let parts = raw.split(separator: "/")
  guard parts.count == 3 else { throw boursoError("Ungültiges Datum.") }
  return try importDate("\(parts[2])-\(parts[1])-\(parts[0])T\(time)")
}

func boursoAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

func boursoTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw boursoError("Zielkonto für \(currency) fehlt.")
  }
  var result = context
  result.accountId = account
  result.accountCurrency = currency
  return result
}

func boursoError(_ reason: String) -> PortfolioIOError { .invalid("BoursoBank: \(reason)") }

func boursoOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw boursoError("\(label) ist mehrdeutig.") }
  return rows.first
}

func boursoMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try boursoOptional(text, pattern, label) else { throw boursoError("\(label) fehlt.") }
  return row
}
