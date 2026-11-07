import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on WirBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let wirDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let wirNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let wirSource = "WIR Bank Genossenschaft"
private let wirTradeAction =
  #"(Kauf|Zeichnung|Verkauf|Rücknahme|Buy|Subscription|Sell|Redemption|Achat|Vente)"#
private let wirTradeTitle =
  #"^(?:Börsenabrechnung|Exchange Settlement|Opération de bourse) - \#(wirTradeAction)(?: |$)"#
let wirDepositTitle = #"^(?:Einzahlung|Deposit|Avis de versement) (?:3a|VIAC Invest)$"#
let wirInterestTitle = #"^(?:Zins|Interest|Intérêts)$"#
let wirFeeTitle = #"^(?:Belastung|Commission)$"#
private let wirDividendTitle =
  #"^(?:Dividendenaussch[uü]ttung|Dividend Payment|Cancel(?:l)?ation Dividend Payment|Avis de dividende|Rückerstattung Quellensteuer|Refund withholding tax|Remboursement de l[’']impôt à la source)$"#

func isWirBankDocument(_ raw: String) -> Bool {
  let rows = WirRows(raw)
  return rows.has(#"\b(?:WIR Bank|Banque WIR|VIAC Invest AG)\b"#)
    && [wirTradeTitle, wirDepositTitle, wirInterestTitle, wirFeeTitle, wirDividendTitle].contains(
      where: rows.has)
}

func parseWirBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: wirSource)
  do {
    let rows = WirRows(raw)
    let kinds = [wirTradeTitle, wirDepositTitle, wirInterestTitle, wirFeeTitle, wirDividendTitle]
      .filter(rows.has)
    guard kinds.count == 1, let kind = kinds.first else {
      throw PortfolioIOError.invalid("WIR Bank: Abrechnungstyp fehlt oder ist mehrdeutig")
    }
    guard !rows.has(#"^(?:Storno|Stornierung|Cancel(?:l)?ation|Annulation)(?: |:|$)"#) else {
      throw PortfolioIOError.invalid("WIR Bank: Storno benötigt die ursprüngliche Buchung")
    }
    switch kind {
    case wirTradeTitle: try wirTrade(rows, context: context, preview: &preview)
    case wirDividendTitle: try wirDividend(rows, context: context, preview: &preview)
    default: try wirCash(rows, kind: kind, context: context, preview: &preview)
    }
    return preview
  } catch {
    var failed = ImportPreview(source: wirSource)
    failed.errors = [error.localizedDescription]
    return failed
  }
}

struct WirRows {
  let lines: [String]

  init(_ raw: String) {
    lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .filter { !$0.isEmpty }
  }

  func matches(_ pattern: String) -> [[String]] { lines.compactMap { regexFirst($0, pattern) } }
  func has(_ pattern: String) -> Bool { lines.contains { regexFirst($0, pattern) != nil } }

  func one(_ pattern: String, _ label: String) throws -> [String] {
    guard let item = try optional(pattern, label) else {
      throw PortfolioIOError.invalid("WIR Bank: \(label) fehlt")
    }
    return item
  }

  func optional(_ pattern: String, _ label: String) throws -> [String]? {
    let items = matches(pattern)
    guard items.count <= 1 else {
      throw PortfolioIOError.invalid("WIR Bank: \(label) ist mehrdeutig")
    }
    return items.first
  }

  func following(_ line: String) throws -> String {
    guard let index = lines.firstIndex(of: line), index + 1 < lines.count else {
      throw PortfolioIOError.invalid("WIR Bank: Folgezeile fehlt")
    }
    return lines[index + 1]
  }
}

func wirAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(
    try importNumber(
      raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct WirPosition {
  let name: String
  let isin: String
  let shares: Decimal

  init(_ rows: WirRows, after line: String) throws {
    let detail = try rows.following(line)
    let pattern =
      #"^(\#(wirNumber)) (?:(?:Anteile|Qty|Ant|units|Qté|Quantité|parts|actions) )?(.+)$"#
    guard let position = regexFirst(detail, pattern) else {
      throw PortfolioIOError.invalid("WIR Bank: Wertpapierposition fehlt")
    }
    shares = try wirAmount(position[1], precision: 8)
    name = position[2]
    isin = try rows.one(#"^ISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN")[1]
    guard shares > 0 else {
      throw PortfolioIOError.invalid("WIR Bank: Stückzahl muss positiv sein")
    }
  }

  func register(
    currency: String, accountCurrency: String, context: ImportContext, preview: inout ImportPreview
  ) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard
      security.currency == currency
        || (security.isin == isin && security.currency == accountCurrency),
      security.isin == nil || security.isin == isin
    else {
      throw PortfolioIOError.invalid(
        "WIR Bank: Wertpapierkennung oder Währung widerspricht dem Bestand")
    }
    return security
  }
}

private struct WirSettlement {
  let date: String
  let currency: String
  let amount: Decimal

  init(_ fields: [String]) throws {
    date = try importDate(fields[1])
    currency = fields[2]
    amount = try wirAmount(fields[3])
    guard amount > 0 else {
      throw PortfolioIOError.invalid("WIR Bank: Betrag muss positiv sein")
    }
  }
}

private func wirTrade(
  _ rows: WirRows, context: ImportContext, preview: inout ImportPreview
) throws {
  let trade = try rows.one(wirTradeTitle, "Handelsrichtung")
  let order = try rows.one(#"^(?:Order|Ordre): \#(wirTradeAction)$"#, "Order")
  guard trade[1] == order[1] else {
    throw PortfolioIOError.invalid("WIR Bank: Order und Abrechnung widersprechen sich")
  }
  let position = try WirPosition(rows, after: order[0])
  let bought = ["Kauf", "Zeichnung", "Buy", "Subscription", "Achat"].contains(trade[1])
  let quote = try rows.one(#"^(?:Kurs|Price|Cours): ([A-Z]{3}) (\#(wirNumber))$"#, "Kurs")
  guard try wirAmount(quote[2], precision: 8) > 0 else {
    throw PortfolioIOError.invalid("WIR Bank: Kurs muss positiv sein")
  }
  let cash = try WirSettlement(
    rows.one(
      #"^(?:Verrechneter Betrag: Valuta|Charged amount: Value date|Montant comptabilisé: Valeur) (\#(wirDay)) ([A-Z]{3}) (\#(wirNumber))$"#,
      "Kontobuchung"))
  let security = try position.register(
    currency: quote[1], accountCurrency: cash.currency, context: context, preview: &preview)
  let units = try wirUnits(rows, foreign: quote[1], cash: cash, security: security, buy: bought)
  try appendImportTransaction(
    &preview, context, type: bought ? "BUY" : "SELL", date: cash.date,
    amount: decimalString(cash.amount),
    currency: cash.currency, shares: decimalString(position.shares), securityID: security.id,
    units: units)
}

private func wirDividend(
  _ rows: WirRows, context: ImportContext, preview: inout ImportPreview
) throws {
  _ = try rows.one(wirDividendTitle, "Ausschüttung")
  let category = try rows.one(
    #"^(?:Dividendenart|Ausschüttungsart|Type of (?:dividend|distribution)|Type de dividende): (.+)$"#,
    "Ausschüttungsart")
  let refund =
    regexFirst(
      category[1],
      #"^(?:Rückerstattung (?:Quellensteuer|Verrechnungssteuer)|Refund (?:[A-Za-z]+ )?withholding tax|Remboursement d[’']impôt à la source)$"#
    ) != nil
  let position = try WirPosition(rows, after: category[0])
  let quote = try rows.one(
    #"^(?:Aussch[uü]ttung|Dividend payment|Distribution|Dividende distribué): ([A-Z]{3}) (\#(wirNumber))$"#,
    "Ausschüttung je Anteil")
  guard try wirAmount(quote[2], precision: 8) > 0 else {
    throw PortfolioIOError.invalid("WIR Bank: Ausschüttung je Anteil muss positiv sein")
  }
  let cash = try WirSettlement(
    rows.one(
      #"^(?:Gutgeschriebener Betrag: Valuta|Amount credited: Value date|Montant crédité: Valeur) (\#(wirDay)) ([A-Z]{3}) (\#(wirNumber))$"#,
      "Gutschrift"))
  let security = try position.register(
    currency: quote[1], accountCurrency: cash.currency, context: context, preview: &preview)
  let units = try wirUnits(rows, foreign: quote[1], cash: cash, security: security, buy: nil)
  try appendImportTransaction(
    &preview, context, type: refund ? "TAX_REFUND" : "DIVIDENDS", date: cash.date,
    amount: decimalString(cash.amount), currency: cash.currency,
    shares: decimalString(position.shares),
    securityID: security.id, units: units, note: category[1])
}

private func wirUnits(
  _ rows: WirRows, foreign: String, cash: WirSettlement, security: Security, buy: Bool?
) throws -> [TransactionUnit] {
  let quoted = try rows.one(
    #"^(?:Betrag|Amount|Montant) ([A-Z]{3}) (\#(wirNumber))$"#, "Bruttobetrag")
  let gross = try wirAmount(quoted[2])
  guard quoted[1] == foreign, gross > 0 else {
    throw PortfolioIOError.invalid("WIR Bank: Bruttobetrag passt nicht zur Wertpapierwährung")
  }
  let tax = try rows.optional(
    #"^(?:Stempelsteuer|Stamp duty|Droit de timbre) ([A-Z]{3}) (\#(wirNumber))$"#, "Stempelsteuer")
  let taxAmount = try tax.map { try wirAmount($0[2]) } ?? .zero
  guard tax == nil || (tax?[1] == cash.currency && buy != nil) else {
    throw PortfolioIOError.invalid("WIR Bank: Stempelsteuer ist nicht eindeutig zugeordnet")
  }
  let units =
    tax == nil
    ? []
    : [
      TransactionUnit(type: "TAX", amount: decimalString(taxAmount), currency: cash.currency)
    ]
  let heading =
    #"^(?:Umrechnungskurs|Exchange rate|Taux de conversion) ([A-Z]{3})/([A-Z]{3})(?: (.+))?$"#
  let rate = try rows.optional(heading, "Wechselkurs")
  let expected = cash.amount + (buy == true ? -taxAmount : taxAmount)
  if cash.currency == foreign {
    guard rate == nil, gross == expected else {
      throw PortfolioIOError.invalid("WIR Bank: Brutto und Kontobuchung widersprechen sich")
    }
    return units
  }
  guard let rate, rate[1] == cash.currency, rate[2] == foreign else {
    throw PortfolioIOError.invalid(
      "WIR Bank: Währungspaar der Umrechnung fehlt oder widerspricht der Abrechnung")
  }
  let text = rate[3].isEmpty ? try rows.following(rate[0]) : rate[3]
  guard let amounts = regexFirst(text, #"^(\#(wirNumber)) ([A-Z]{3}) (\#(wirNumber))$"#),
    amounts[2] == cash.currency
  else { throw PortfolioIOError.invalid("WIR Bank: Umgerechneter Betrag fehlt") }
  let multiplier = try wirAmount(amounts[1], precision: 12)
  let printed = try wirAmount(amounts[3])
  let cent = Decimal(string: "0.01")!
  guard multiplier > 0, printed > 0, expected > 0,
    abs(gross * multiplier - printed) <= cent, abs(printed - expected) <= cent,
    buy != nil || printed == expected
  else {
    throw PortfolioIOError.invalid("WIR Bank: Wechselkurs, Brutto und Netto widersprechen sich")
  }
  guard security.currency != cash.currency else { return units }
  let corrected = printed != expected
  let unit = TransactionUnit(
    type: "GROSS_VALUE", amount: decimalString(expected), currency: cash.currency,
    forexAmount: decimalString(corrected ? rounded(expected / multiplier) : gross),
    forexCurrency: foreign, exchangeRate: decimalString(multiplier))
  return corrected ? units + [unit] : [unit] + units
}
