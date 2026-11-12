import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: VanguardGroupEuropePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let vanguardSource = "Vanguard Group Europe"
private let vanguardIssuer = #"(?m)^\h*Vanguard Group Europe GmbH(?:\h|$)"#
private let vanguardTrade = #"^Wertpapierabrechnung: (Kauf|Verkauf)$"#
private let vanguardDividend = "^Bardividende$"
private let vanguardNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
private let vanguardMoney = "([A-Z]{3}) (\(vanguardNumber))"
private let vanguardDay = #"\d{1,2}\.\d{1,2}\.\d{4}"#
private let vanguardISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#

func isVanguardGroupEuropeDocument(_ raw: String) -> Bool {
  regexFirst(raw, vanguardIssuer) != nil
}

func parseVanguardGroupEuropePDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: vanguardSource)
  do {
    let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").precomposedStringWithCanonicalMapping
      .components(separatedBy: .newlines).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let text = lines.joined(separator: "\n")
    guard regexFirst(text, vanguardIssuer) != nil else { throw vanguardError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw vanguardError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let details = lines.indices.filter { lines[$0].hasPrefix("Steuerliche Informationen ") }
    guard details.count <= 1 else { throw vanguardError("Steuerbeilage ist mehrdeutig.") }
    let end = details.first ?? lines.endIndex
    let main = lines[..<end].joined(separator: "\n")
    let taxDetails = lines[end...].joined(separator: "\n")
    let trade = try vanguardOptional(main, vanguardTrade, "Wertpapierabrechnung")
    let dividend = try vanguardOptional(main, vanguardDividend, "Bardividende")
    switch (trade, dividend) {
    case (let trade?, nil):
      try appendVanguardTrade(main, taxDetails: taxDetails, buy: trade[1] == "Kauf", context: context, preview: &preview)
    case (nil, _?):
      try appendVanguardDividend(main, context: context, preview: &preview)
    default: throw vanguardError("Unbekannte oder mehrdeutige Belegart.")
    }
  } catch {
    preview = ImportPreview(source: vanguardSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

private func appendVanguardTrade(_ text: String, taxDetails: String, buy: Bool, context: ImportContext,
                                 preview: inout ImportPreview) throws {
  let identity = try vanguardIdentity(text, dividend: false)
  let price = try vanguardMatch(text, "^Kurs \\([^\\n]+\\) \(vanguardMoney)$", "Stückpreis")
  let quantity = try vanguardMatch(text, "^Nominal / St.ck (\(vanguardNumber))$", "Stückzahl")
  let execution = try vanguardMatch(text, "^Ausf.hrungstag / -zeit (\(vanguardDay)) um (\\d{2}:\\d{2}:\\d{2}) Uhr$",
                                  "Ausführungszeitpunkt")
  let gross = try vanguardMatch(text, "^Kurswert \(vanguardMoney)$", "Kurswert")
  let settlement = try vanguardMatch(text, "^(?:Abbuchungsbetrag )?\(vanguardMoney)$\\nAbrechnungskonto .+$",
                                    "Abrechnungsbetrag")
  let currency = settlement[1]
  let amount = try vanguardAmount(settlement[2])
  let units = try vanguardTaxes(text, details: taxDetails, currency: currency)
  let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let displayedGross = try vanguardAmount(gross[2])
  let shares = try importNumber(quantity[1], locale: "de")
  let pricePerShare = try vanguardAmount(price[2], precision: 8)
  guard price[1] == currency, gross[1] == currency, amount > 0,
        displayedGross == rounded(decimalValue(shares) * pricePerShare),
        displayedGross == amount + (buy ? -charges : charges) else {
    throw vanguardError("Kurswert, Währungen, Steuern und Abrechnungsbetrag stimmen nicht überein.")
  }
  let order = try vanguardMatch(text, "^Ordernummer (.+)$", "Ordernummer")[1]
  let reference = try vanguardOptional(text, "^Referenznummer (.+)$", "Referenznummer")
  let security = try importSecurity(&preview, context, name: identity.name, isin: identity.isin, currency: price[1])
  try appendImportTransaction(&preview, vanguardTarget(context, currency), type: buy ? "BUY" : "SELL",
    date: vanguardDate(execution[1], time: execution[2]), amount: decimalString(amount), currency: currency,
    shares: shares, securityID: security.id, units: units,
    note: "Ord.-Nr.: " + order + (reference.map { " | Ref.-Nr.: " + $0[1] } ?? ""))
}

private func appendVanguardDividend(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let identity = try vanguardIdentity(text, dividend: true)
  let perShare = try vanguardMatch(text, "^(?:Original-)?Aussch.ttung \(vanguardMoney) pro St.ck$", "Ausschüttung je Stück")
  let quantity = try vanguardMatch(text, "^Nominal/St.ck (\(vanguardNumber)) ST$", "Stückzahl")
  let gross = try vanguardMatch(text, "^Bruttobetrag \(vanguardMoney)$", "Bruttoausschüttung")
  let net = try vanguardMatch(text, "^Ausmachender Betrag \(vanguardMoney)$", "Ausmachender Betrag")
  let netDetail = try vanguardMatch(text, "^Netto-Betrag \(vanguardMoney)$", "Netto-Betrag")
  let date = try vanguardMatch(text, "^Der Abrechnungsbetrag wird mit Valuta (\(vanguardDay)) .+$", "Valuta")
  let exDate = try vanguardOptional(text, "^Ex-Tag (\(vanguardDay))$", "Ex-Tag")
  let note = try vanguardOptional(text, "^Dividendenart (.+)$", "Dividendenart")
  let currency = net[1]
  let amount = try vanguardAmount(net[2])
  let printedGross = try vanguardAmount(gross[2])
  let shares = try importNumber(quantity[1], locale: "de")
  let nominal = try rounded(decimalValue(shares) * vanguardAmount(perShare[2], precision: 9))
  let security = try importSecurity(&preview, context, name: identity.name, isin: identity.isin, currency: perShare[1])
  var units = try vanguardTaxes(text, currency: currency)
  let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  guard currency == netDetail[1], currency == gross[1], amount > 0,
        amount == (try vanguardAmount(netDetail[2])), amount + charges == printedGross else {
    throw vanguardError("Bruttodividende, Steuern und Gutschrift stimmen nicht überein.")
  }
  let fx = try vanguardOptional(text, "^Wechselkurs (\(vanguardNumber))$", "Wechselkurs")
  if let fx {
    let quote = try vanguardAmount(fx[1], precision: 12)
    let foreign = rounded(printedGross * quote)
    guard quote > 0, perShare[1] != currency, abs(nominal - foreign) <= Decimal(string: "0.01")! else {
      throw vanguardError("Wechselkurs und Bruttoausschüttung widersprechen sich.")
    }
    if security.currency != currency {
      guard security.currency == perShare[1] else { throw vanguardError("Wechselkurs passt nicht zur Wertpapierwährung.") }
      let reciprocal = 1 / quote
      let lower = rounded(reciprocal, scale: 10, mode: .down)
      let rate = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
      units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(printedGross), currency: currency,
        forexAmount: decimalString(foreign), forexCurrency: perShare[1], exchangeRate: decimalString(rate)), at: 0)
    }
  } else {
    guard currency == perShare[1], printedGross == nominal else {
      throw vanguardError("Bruttoausschüttung oder Wechselkurs ist nicht eindeutig.")
    }
  }
  try appendImportTransaction(&preview, vanguardTarget(context, currency), type: "DIVIDENDS",
    date: vanguardDate(date[1]), amount: decimalString(amount), currency: currency, shares: shares,
    securityID: security.id, units: units, note: note?[1])
  if let exDate { preview.transactions[preview.transactions.count - 1].exDate = try vanguardDate(exDate[1]) }
}

private func vanguardIdentity(_ text: String, dividend: Bool) throws -> (name: String, isin: String) {
  let base = try vanguardMatch(text, "^Wertpapierbezeichnung (.+)$\\n([^\\n]+)", "Wertpapierbezeichnung")
  let isin = try vanguardMatch(text, "^ISIN \(vanguardISIN)$", "ISIN")[1]
  if dividend {
    let continuation = try vanguardMatch(base[2], "^(.+) \\(\(vanguardISIN)\\)$", "ISIN in der Ausschüttungsposition")
    guard continuation[2] == isin else { throw vanguardError("Widersprüchliche ISIN in der Ausschüttungsposition.") }
    return (base[1] + " " + continuation[1], isin)
  }
  return (base[2].hasPrefix("ISIN ") ? base[1] : base[1] + " " + base[2], isin)
}

private func vanguardTaxes(_ text: String, details: String = "", currency: String) throws -> [TransactionUnit] {
  let labels = ["Kapitalertrags(?:s)?teuer", "Solidarit.tszuschlag", "Kirchensteuer"]
  var units: [TransactionUnit] = []
  for label in labels {
    let pattern = "^\(label) ([A-Z]{3}) -?(\(vanguardNumber))$"
    let primary = try vanguardOptional(text, pattern, "Steuerbetrag")
    let detail = try vanguardOptional(details, pattern, "Steuerbetrag in der Steuerbeilage")
    if let primary, let detail, (try vanguardAmount(primary[2])) != (try vanguardAmount(detail[2])) {
      throw vanguardError("Abrechnung und Steuerbeilage enthalten verschiedene Steuerbeträge.")
    }
    guard let row = primary ?? detail else { continue }
    guard row[1] == currency, (detail?[1] ?? currency) == currency else {
      throw vanguardError("Währung eines Steuerbetrags weicht ab.")
    }
    units.append(TransactionUnit(type: "TAX", amount: decimalString(try vanguardAmount(row[2])), currency: currency))
  }
  return units
}

private func vanguardDate(_ raw: String, time: String = "00:00:00") throws -> String {
  let parts = raw.split(separator: ".").compactMap { Int($0) }
  guard parts.count == 3 else { throw vanguardError("Ungültiges Datum.") }
  return try importDate(String(format: "%04d-%02d-%02dT", parts[2], parts[1], parts[0]) + time)
}

private func vanguardTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw vanguardError("Zielkonto für \(currency) fehlt.")
  }
  var result = context
  result.accountId = account
  result.accountCurrency = currency
  return result
}

private func vanguardError(_ reason: String) -> PortfolioIOError { .invalid("Vanguard Group Europe: \(reason)") }

private func vanguardAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

private func vanguardOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw vanguardError("\(label) ist mehrdeutig.") }
  return rows.first
}

private func vanguardMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try vanguardOptional(text, pattern, label) else { throw vanguardError("\(label) fehlt.") }
  return row
}
