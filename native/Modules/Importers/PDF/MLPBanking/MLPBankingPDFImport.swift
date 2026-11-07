import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: MLPBankingAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let mlpSource = "MLP Banking"
private let mlpIssuer = #"(?m)^\h*MLP (?:Banking|FDL|Finanzdienstleistungen) AG(?:\h|,|$)"#
private let mlpTradeHead = #"^Wertpapier Abrechnung (Kauf|Verkauf)$"#
private let mlpIncomeHead = #"^(Gutschrift von .+|Ausschüttung Investmentfonds|Dividendengutschrift|Thesaurierung von Investmenterträgen)$"#
private let mlpTaxHead = "Steuerliche Ausgleichrechnung"
let mlpDay = #"\d{2}\.\d{2}\.\d{4}"#
let mlpNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
private let mlpNet = "^Ausmachender Betrag (\(mlpNumber))([+-]?) ([A-Z]{3})$"

func isMLPBankingDocument(_ raw: String) -> Bool {
  regexFirst(raw, mlpIssuer) != nil && regexFirst(raw,
    #"(?m)^\h*(?:Vermögensdepot Konto|Wertpapier Abrechnung (?:Kauf|Verkauf)|Gutschrift von .+|Ausschüttung Investmentfonds|Dividendengutschrift|Thesaurierung von Investmenterträgen)(?:\h|$)"#) != nil
}

func parseMLPBankingPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: mlpSource)
  do {
    let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").precomposedStringWithCanonicalMapping
      .components(separatedBy: .newlines).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let text = lines.joined(separator: "\n")
    guard regexFirst(text, mlpIssuer) != nil else { throw mlpError("Bankabsender fehlt.") }
    guard regexFirst(text, #"(?mi)^(?:Storno|Stornierung|Korrekturabrechnung)(?: |$)"#) == nil else {
      throw mlpError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let trade = regexMatches(text, mlpTradeHead, options: .anchorsMatchLines)
    let income = regexMatches(text, mlpIncomeHead, options: .anchorsMatchLines)
    let cash = lines.contains("Vermögensdepot Konto")
    if cash {
      guard trade.isEmpty, income.isEmpty else { throw mlpError("Unterschiedliche Belegarten in einem Dokument.") }
      try appendMLPBankingCash(lines, context: context, preview: &preview)
    } else if trade.count == 1, income.isEmpty {
      let refund = lines.indices.filter { lines[$0] == mlpTaxHead }
      guard refund.count <= 1 else { throw mlpError("Steuerliche Ausgleichrechnung ist mehrdeutig.") }
      let end = refund.first ?? lines.endIndex
      try appendMLPBankingTrade(lines[..<end].joined(separator: "\n"), buy: trade[0][1] == "Kauf",
                               refund: refund.first.map { lines[$0...].joined(separator: "\n") },
                               context: context, preview: &preview)
    } else if income.count == 1, trade.isEmpty {
      try appendMLPBankingIncome(text, context: context, preview: &preview)
    } else {
      throw mlpError("Unbekannte oder mehrdeutige Belegart.")
    }
    guard !preview.transactions.isEmpty else { throw mlpError("Keine Buchung erkannt.") }
  } catch {
    preview = ImportPreview(source: mlpSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

func mlpError(_ reason: String) -> PortfolioIOError { .invalid("MLP Banking: \(reason)") }

func mlpOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw mlpError("\(label) ist mehrdeutig.") }
  return rows.first
}

func mlpMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try mlpOptional(text, pattern, label) else { throw mlpError("\(label) fehlt.") }
  return row
}

func mlpAmount(_ value: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func mlpTarget(_ context: ImportContext, _ currency: String) throws -> ImportContext {
  guard let selected = context.accountCurrency, selected != currency else { return context }
  guard let account = context.currencyAccountIds[currency], !account.isEmpty else {
    throw mlpError("Zielkonto für \(currency) fehlt.")
  }
  var target = context
  target.accountId = account
  target.accountCurrency = currency
  return target
}

private func mlpPosition(_ text: String, currency: String, context: ImportContext,
                         preview: inout ImportPreview) throws -> (security: Security, shares: String, displayedShares: String) {
  let position = try mlpMatch(text,
    "^St.ck (\(mlpNumber)) (.+) ([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$\\n([^\\n]*)", "Wertpapierposition")
  let continuation = position[5]
  let name = continuation.isEmpty || continuation.hasPrefix("Handels-/Ausführungsplatz")
    || continuation.hasPrefix("Zahlbarkeitstag") || continuation.hasPrefix("Tag des Zuflusses")
    ? position[2] : position[2] + " " + continuation
  let security = try importSecurity(&preview, context, name: name, isin: position[3], wkn: position[4], currency: currency)
  let shares = try importNumber(position[1], locale: "de")
  guard decimalValue(shares) > 0 else { throw mlpError("Stückzahl muss positiv sein.") }
  return (security, shares, position[1])
}

private func mlpUnits(_ text: String, currency: String) throws -> [TransactionUnit] {
  let taxLabels = ["Kapitalertrags(?:s)?teuer", "Solidarit.tszuschlag", "Kirchensteuer"]
  let taxSuffix = "\(mlpNumber)% .+ (\(mlpNumber))- ([A-Z]{3})"
  let fees = "^\(mlpNumber) [A-Z]{3} \\(\(mlpNumber) Prozent\\)$"
  var result: [TransactionUnit] = []
  for label in taxLabels {
    if let row = try mlpOptional(text, "^\(label) \(taxSuffix)$", "Steuerzeile") {
      guard row[2] == currency else { throw mlpError("Steuerwährung weicht vom Verrechnungskonto ab.") }
      result.append(TransactionUnit(type: "TAX", amount: decimalString(try mlpAmount(row[1])), currency: currency))
    }
  }
  if let line = try mlpOptional(text, fees, "Ausgabeaufschlag") {
    let row = try mlpMatch(line[0], "^(\(mlpNumber)) ([A-Z]{3}) .+$", "Ausgabeaufschlag")
    guard row[2] == currency else { throw mlpError("Gebührenwährung weicht vom Verrechnungskonto ab.") }
    result.append(TransactionUnit(type: "FEE", amount: decimalString(try mlpAmount(row[1])), currency: currency))
  }
  return result
}

private func mlpGross(_ gross: Decimal, foreignAmount: Decimal, quote: Decimal,
                      currency: String, foreign: String, security: Security) throws -> TransactionUnit? {
  guard security.currency != currency else { return nil }
  guard security.currency == foreign, quote > 0, gross > 0, foreignAmount > 0 else {
    throw mlpError("Devisenkurs passt nicht zu Wertpapier und Verrechnungskonto.")
  }
  let reciprocal = 1 / quote
  let floor = rounded(reciprocal, scale: 10, mode: .down)
  let rate = reciprocal - floor == Decimal(string: "0.00000000005")! ? floor : rounded(reciprocal, scale: 10)
  return TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: currency,
    forexAmount: decimalString(foreignAmount), forexCurrency: foreign, exchangeRate: decimalString(rate))
}

private func appendMLPBankingTrade(_ text: String, buy: Bool, refund: String?, context: ImportContext,
                                  preview: inout ImportPreview) throws {
  let execution = try mlpMatch(text, "^Ausf.hrungskurs (\(mlpNumber)) ([A-Z]{3})(?: .*)?$", "Ausführungskurs")
  let code = execution[2]
  let (security, shares, displayedShares) = try mlpPosition(text, currency: code, context: context, preview: &preview)
  let net = try mlpMatch(text, mlpNet, "Ausmachender Betrag")
  let gross = try mlpMatch(text, "^Kurswert (\(mlpNumber))(-?) ([A-Z]{3})$", "Kurswert")
  let date = try mlpMatch(text, "^Schlusstag (\(mlpDay))(?: .*)?$", "Schlusstag")
  let currency = net[3]
  guard gross[3] == currency, net[2] == (buy ? "-" : ""), gross[2] == net[2] else {
    throw mlpError("Vorzeichen oder Währung der Abrechnung widersprechen der Buchungsart.")
  }
  let amount = try mlpAmount(net[1])
  let printedGross = try mlpAmount(gross[1])
  var units = try mlpUnits(text, currency: currency)
  let taxes = units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  let fees = units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
  // Buy statements list the sales charge separately below the settlement and include it in market value.
  guard amount > 0, printedGross == (buy ? amount - taxes : amount + taxes + fees),
        !buy || amount >= taxes + fees else {
    throw mlpError("Kurswert, Abzüge und Zahlbetrag stimmen nicht überein.")
  }
  if let rate = try mlpOptional(text, "^Devisenkurs \\(([A-Z]{3})/([A-Z]{3})\\) (\(mlpNumber)) .+$", "Devisenkurs") {
    guard rate[1] == currency, rate[2] == code, code != currency else {
      throw mlpError("Abrechnungswährungen passen nicht zum Devisenkurs.")
    }
    let quote = try mlpAmount(rate[3], precision: 12)
    let foreign = rounded(printedGross * quote)
    let quantity = decimalValue(shares)
    let price = try mlpAmount(execution[1], precision: 8)
    let margin = price * mlpPrintedHalfStep(displayedShares) + quantity * mlpPrintedHalfStep(execution[1])
    guard quote > 0, abs(foreign - quantity * price) <= margin + Decimal(string: "0.01")! else {
      throw mlpError("Devisenkurs passt nicht zu Stückzahl, Ausführungskurs und Kurswert.")
    }
    if let grossUnit = try mlpGross(printedGross, foreignAmount: foreign, quote: quote,
                                    currency: currency, foreign: code, security: security) {
      units.insert(grossUnit, at: 0)
    }
  } else if code != currency {
    throw mlpError("Devisenkurs der Abrechnung fehlt.")
  }
  try appendMLPTradeRow(buy, date: date[1], amount: amount, currency: currency, shares: shares,
                        security: security, units: units, text: text, context: context, preview: &preview)
  if let refund { try appendMLPTradeRefund(refund, buy: buy, currency: currency, security: security,
                                           shares: shares, context: context, preview: &preview) }
}

private func mlpPrintedHalfStep(_ value: String) -> Decimal {
  let parts = value.split(separator: ",")
  let places = parts.count == 2 ? parts[1].count : 0
  return Decimal(sign: .plus, exponent: -(places + 1), significand: 5)
}

private func appendMLPTradeRow(_ buy: Bool, date: String, amount: Decimal, currency: String, shares: String,
                               security: Security, units: [TransactionUnit], text: String, context: ImportContext,
                               preview: inout ImportPreview) throws {
  let loss = try mlpOptional(text, "^Ver.ußerungsverlust \(mlpNumber)- [A-Z]{3}$", "Veräußerungsverlust")
  try appendImportTransaction(&preview, mlpTarget(context, currency), type: buy ? "BUY" : "SELL",
    date: importDate(date), amount: decimalString(amount), currency: currency, shares: shares,
    securityID: security.id, units: units, note: loss?[0])
}

private func appendMLPTradeRefund(_ text: String, buy: Bool, currency: String, security: Security, shares: String,
                                  context: ImportContext, preview: inout ImportPreview) throws {
  let net = try mlpMatch(text, mlpNet, "Betrag der Ausgleichrechnung")
  let date = try mlpMatch(text, "^Den Gegenwert buchen wir mit Valuta (\(mlpDay)) zu Gunsten .+$", "Valuta der Steuererstattung")
  let amount = try mlpAmount(net[1])
  guard !buy, net[2].isEmpty, net[3] == currency else {
    throw mlpError("Steuerliche Ausgleichrechnung passt nicht zum Verkauf.")
  }
  if amount == 0 { return }
  let components = regexMatches(text,
    "^(?:Kapitalertrags(?:s)?teuer|Solidarit.tszuschlag|Kirchensteuer) \(mlpNumber)% .+ (\(mlpNumber)) ([A-Z]{3})$",
    options: .anchorsMatchLines)
  let sum = try components.reduce(Decimal.zero) { partial, row in
    guard row[2] == currency else { throw mlpError("Steuererstattung enthält eine abweichende Währung.") }
    return try partial + mlpAmount(row[1])
  }
  guard sum == amount else { throw mlpError("Steuerbestandteile und Erstattungsbetrag stimmen nicht überein.") }
  try appendImportTransaction(&preview, mlpTarget(context, currency), type: "TAX_REFUND", date: importDate(date[1]),
    amount: decimalString(amount), currency: currency, shares: shares, securityID: security.id)
}

private func appendMLPBankingIncome(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
  let perShare = try mlpMatch(text,
    "^(?:Zahlbarkeitstag|Tag des Zuflusses) \(mlpDay) (Aussch.ttung|Dividende|Ertrag|Thesaurierung brutto) pro (?:St\\.|St.ck) \(mlpNumber) ([A-Z]{3})$",
    "Ertrag je Anteil")
  let net = try mlpMatch(text, mlpNet, "Ausmachender Betrag")
  let date = try mlpMatch(text, "^Den Betrag buchen wir mit Wertstellung (\(mlpDay)) .+$", "Wertstellung")
  let exDate = try mlpOptional(text, "^Ex-Tag (\(mlpDay))(?: .*)?$", "Ex-Tag")
  let (security, shares, _) = try mlpPosition(text, currency: perShare[2], context: context, preview: &preview)
  let currency = net[3]
  let amount = try mlpAmount(net[1])
  let type: String
  if perShare[1] == "Thesaurierung brutto" {
    guard net[2] == "+" || net[2] == "-", perShare[2] == currency else {
      throw mlpError("Thesaurierung benötigt eindeutigen Steuerbetrag und eindeutiges Vorzeichen.")
    }
    type = net[2] == "+" ? "TAX_REFUND" : "TAXES"
  } else {
    guard net[2] != "-" else { throw mlpError("Negativer Ertrag hat keine belegte Buchungsart.") }
    type = "DIVIDENDS"
  }
  var units = try mlpUnits(text, currency: currency)
  if let rate = try mlpOptional(text, "^Devisenkurs ([A-Z]{3}) / ([A-Z]{3}) (\(mlpNumber))$", "Devisenkurs") {
    let row = try mlpMatch(text,
      "^(?:Aussch.ttung|Dividendengutschrift) (\(mlpNumber)) ([A-Z]{3}) (\(mlpNumber))\\+ ([A-Z]{3})$",
      "Bruttoertrag in beiden Währungen")
    guard type == "DIVIDENDS", row[2] == perShare[2], row[2] == rate[2],
          row[4] == currency, row[4] == rate[1] else { throw mlpError("Ertragswährungen widersprechen dem Devisenkurs.") }
    let gross = try mlpAmount(row[3])
    let forex = try mlpAmount(row[1])
    let quote = try mlpAmount(rate[3], precision: 12)
    guard quote > 0, abs(rounded(forex / quote) - gross) <= Decimal(string: "0.01")!,
          gross == amount + units.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) else {
      throw mlpError("Ertrag, Devisenkurs, Abzüge und Gutschrift stimmen nicht überein.")
    }
    if let unit = try mlpGross(gross, foreignAmount: forex, quote: quote, currency: currency, foreign: row[2], security: security) {
      units.insert(unit, at: 0)
    }
  } else if type == "DIVIDENDS", perShare[2] != currency {
    throw mlpError("Devisenkurs der Ausschüttung fehlt.")
  }
  try appendImportTransaction(&preview, mlpTarget(context, currency), type: type, date: importDate(date[1]),
    amount: decimalString(amount), currency: currency, shares: shares, securityID: security.id, units: units)
  if let exDate { preview.transactions[preview.transactions.count - 1].exDate = try importDate(exDate[1]) }
}
