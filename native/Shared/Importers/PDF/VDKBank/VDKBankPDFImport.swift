import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: VDKBankNVPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let vdkSource = "VDK Bank"
private let vdkIssuer = #"(?mi)^\h*vdk bank nv\h*$"#
private let vdkNumber = #"(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d+)?"#
private let vdkDay = #"\d{1,2}/\d{1,2}/\d{4}"#
private let vdkMoney = "(\(vdkNumber)) ([A-Z]{3})"
private let vdkISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#

func isVDKBankDocument(_ raw: String) -> Bool {
  regexFirst(raw, vdkIssuer) != nil
}

func parseVDKBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
  var preview = ImportPreview(source: vdkSource)
  do {
    let text = raw.replacingOccurrences(of: "\r\n", with: "\n").precomposedStringWithCanonicalMapping
      .components(separatedBy: .newlines).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
      .joined(separator: "\n")
    guard regexFirst(text, vdkIssuer) != nil else { throw vdkError("Bankabsender fehlt.") }
    _ = try vdkMatch(text, "^Overzicht transactie voor rekening .+ op \(vdkDay)$", "Transaktionsübersicht")
    guard regexFirst(text, #"(?mi)^(?:Correctie|Annulering|Storno)(?: |$)"#) == nil else {
      throw vdkError("Korrektur benötigt die ursprüngliche Buchung.")
    }
    let trade = try vdkOptional(text, "^Je (verkoop|aankoop) van: (.+)$", "Handelsart")
    let income = try vdkOptional(text, "^Uitbetaling dividend in contanten van \(vdkISIN)$", "Ausschüttung")
    let position: VDKPosition
    switch (trade, income) {
    case (let trade?, nil): position = try VDKPosition(trade: trade, text: text)
    case (nil, let income?): position = try VDKPosition(income: income, text: text)
    default: throw vdkError("Unbekannte oder mehrdeutige Belegart.")
    }
    let totals = try VDKTotals(text, position: position)
    let security = try importSecurity(&preview, context, name: position.name, isin: position.isin,
                                      currency: position.currency)
    let units = try totals.units(security: security)
    var target = context
    if let selected = context.accountCurrency, selected != totals.currency {
      guard let account = context.currencyAccountIds[totals.currency], !account.isEmpty else {
        throw vdkError("Zielkonto für \(totals.currency) fehlt.")
      }
      target.accountId = account
      target.accountCurrency = totals.currency
    }
    let refs = try vdkOptional(text, "^Borderelreferentie: (.+) (?:Orderreferentie|Referentie): (.+)$", "Referenzen")
    let note = refs.map { "Borderel-Ref.: " + $0[1] + " | Ord.-Ref.: " + $0[2] }
    try appendImportTransaction(&preview, target, type: position.type, date: position.date,
      amount: decimalString(totals.amount), currency: totals.currency, shares: decimalString(position.shares),
      securityID: security.id, units: units, note: note)
    preview.transactions[preview.transactions.count - 1].exDate = position.exDate
  } catch {
    preview = ImportPreview(source: vdkSource)
    preview.errors.append(error.localizedDescription)
  }
  return preview
}

private struct VDKPosition {
  let type: String
  let name: String
  let isin: String
  let currency: String
  let shares: Decimal
  let date: String
  let exDate: String?
  let nominalGross: Decimal
  let accruedInterest: Decimal

  init(trade: [String], text: String) throws {
    type = trade[1] == "aankoop" ? "BUY" : "SELL"
    name = trade[2]
    isin = try vdkMatch(text, "^ISIN: \(vdkISIN)$", "ISIN")[1]
    let execution = try vdkMatch(text, "^Uitvoering op: (\(vdkDay)) om (\\d{2}:\\d{2}:\\d{2})$", "Ausführungszeit")
    date = try vdkDate(execution[1], time: execution[2])
    exDate = nil
    let price = try vdkOptional(text, "^Koers: \(vdkMoney)$", "Ausführungskurs")
    let nominal = try vdkOptional(text, "^Nominaal bedrag: \(vdkMoney)$", "Nominalbetrag")
    let accrual = try vdkOptional(text, "^Verlopen interest: \(vdkMoney)$", "Stückzinsen")
    if let price, nominal == nil, accrual == nil {
      let quantity = try vdkMatch(text, "^Aantal delen: (\(vdkNumber))$", "Stückzahl")
      shares = try vdkAmount(quantity[1], precision: 8)
      currency = price[2]
      nominalGross = try rounded(shares * vdkAmount(price[1], precision: 8))
      accruedInterest = .zero
    } else if let nominal, price == nil {
      let percentage = try vdkMatch(text, "^Koers: (\(vdkNumber)) %$", "Prozentkurs")
      let principal = try vdkAmount(nominal[1])
      currency = nominal[2]
      guard (accrual?.last ?? currency) == currency else { throw vdkError("Währung der Stückzinsen ist unklar.") }
      shares = principal / 100
      nominalGross = try rounded(shares * vdkAmount(percentage[1], precision: 8))
      accruedInterest = try accrual.map { try vdkAmount($0[1]) } ?? .zero
    } else {
      throw vdkError("Ausführungskurs und Nominalbetrag sind nicht eindeutig.")
    }
    guard shares > 0, nominalGross > 0 else { throw vdkError("Stückzahl und Kurswert müssen positiv sein.") }
  }

  init(income: [String], text: String) throws {
    type = "DIVIDENDS"
    isin = income[1]
    name = try vdkMatch(text, "^Naam: (.+)$", "Wertpapiername")[1]
    let payout = try vdkMatch(text, "^Betaaldatum: (\(vdkDay))$", "Zahltag")
    date = try vdkDate(payout[1])
    let ex = try vdkOptional(text, "^Ex-datum: (\(vdkDay))$", "Ex-Tag")
    exDate = try ex.map { try vdkDate($0[1]) }
    let price = try vdkMatch(text, "^Aan: \(vdkMoney)$", "Dividende je Stück")
    let quantity = try vdkMatch(text, "^Positie op ex-datum: (\(vdkNumber))$", "Stückzahl")
    currency = price[2]
    shares = try vdkAmount(quantity[1], precision: 8)
    nominalGross = try rounded(shares * vdkAmount(price[1], precision: 8))
    accruedInterest = .zero
    guard shares > 0, nominalGross > 0 else { throw vdkError("Stückzahl und Bruttodividende müssen positiv sein.") }
  }
}

private struct VDKTotals {
  let currency: String
  let amount: Decimal
  let printedGross: Decimal
  let instrumentCurrency: String
  let convertedGross: Decimal
  let fxQuote: Decimal?
  let fxRate: Decimal?
  let buy: Bool
  let charges: [(type: String, amount: Decimal)]

  init(_ text: String, position: VDKPosition) throws {
    buy = position.type == "BUY"
    let gross = try vdkMatch(text, "^Totaal bedrag: \(vdkMoney)$", "Bruttobetrag")
    let net = try vdkMatch(text, "^Netto bedrag: \(vdkMoney)$", "Netto in Wertpapierwährung")
    let settlement = try vdkMatch(text,
      "^Netto afrekening op .+ door (afhaling|storting) van: (-?)\(vdkMoney)$", "Verrechnung")
    printedGross = try vdkAmount(gross[1])
    currency = settlement[4]
    amount = try vdkAmount(settlement[3])
    instrumentCurrency = position.currency
    guard position.nominalGross == printedGross, gross[2] == instrumentCurrency, net[2] == instrumentCurrency,
          settlement[1] == (buy ? "afhaling" : "storting"), settlement[2] == (buy ? "-" : "") else {
      throw vdkError("Währung, Buchungsrichtung oder ausgewiesener Bruttobetrag widersprechen der Position.")
    }
    let labels = [
      ("TAX", "Beurstaks .+"), ("TAX", "Belgische roerende voorheffing .+"),
      ("FEE", "Makelaarsloon"), ("FEE", "Vaste kosten"),
    ]
    var charges: [(String, Decimal)] = []
    for (type, label) in labels {
      if let row = try vdkOptional(text, "^\(label): \(vdkMoney)$", "Steuer oder Gebühr") {
        guard row[2] == instrumentCurrency else { throw vdkError("Währung eines Abzugs ist unklar.") }
        charges.append((type, try vdkAmount(row[1])))
      }
    }
    self.charges = charges
    let sum = charges.reduce(Decimal.zero) { $0 + $1.1 }
    let netAmount = try vdkAmount(net[1])
    guard amount > 0, printedGross + position.accruedInterest + (buy ? sum : -sum) == netAmount else {
      throw vdkError("Brutto, Stückzinsen, Abzüge und Netto stimmen nicht überein.")
    }
    if instrumentCurrency == currency {
      guard amount == netAmount, regexFirst(text, #"(?m)^Wisselkoers "#) == nil else {
        throw vdkError("Verrechnung und Netto widersprechen sich.")
      }
      fxQuote = nil
      fxRate = nil
      convertedGross = printedGross
    } else {
      let quote = try vdkMatch(text, "^Wisselkoers ([A-Z]{3})/([A-Z]{3}) (\(vdkNumber))$", "Devisenkurs")
      let rate = try vdkAmount(quote[3], precision: 12)
      guard quote[1] == instrumentCurrency, quote[2] == currency, rate > 0,
            rounded(netAmount / rate) == amount else { throw vdkError("Devisenkurs und Verrechnung widersprechen sich.") }
      fxQuote = rate
      let reciprocal = 1 / rate
      let lower = rounded(reciprocal, scale: 10, mode: .down)
      fxRate = reciprocal - lower == Decimal(string: "0.00000000005")! ? lower : rounded(reciprocal, scale: 10)
      convertedGross = rounded(printedGross / rate)
    }
  }

  func units(security: Security) throws -> [TransactionUnit] {
    guard security.currency == currency || security.currency == instrumentCurrency else {
      throw vdkError("Verrechnung passt nicht zur hinterlegten Wertpapierwährung.")
    }
    let showForex = security.currency != currency
    let units = charges.map { charge in
      let local = fxQuote.map { rounded(charge.amount / $0) } ?? charge.amount
      return TransactionUnit(type: charge.type, amount: decimalString(local), currency: currency,
        forexAmount: showForex ? decimalString(charge.amount) : nil,
        forexCurrency: showForex ? instrumentCurrency : nil, exchangeRate: showForex ? fxRate.map(decimalString) : nil)
    }
    guard showForex, let rate = fxRate else { return units }
    let sum = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let actualGross = amount + (buy ? -sum : sum)
    var forex = printedGross
    let tolerance = Decimal(string: "0.003")!
    if actualGross < rounded((rate - tolerance) * forex) || actualGross > rounded((rate + tolerance) * forex) {
      let cent = Decimal(string: "0.01")!
      let lower = rounded((actualGross - cent) / rate, mode: .bankers)
      let upper = rounded((actualGross + cent) / rate, mode: .bankers)
      if forex < lower || forex > upper { forex = rounded(actualGross / rate, mode: .bankers) }
    }
    let gross = TransactionUnit(type: "GROSS_VALUE", amount: decimalString(actualGross), currency: currency,
      forexAmount: decimalString(forex), forexCurrency: instrumentCurrency, exchangeRate: decimalString(rate))
    return actualGross == convertedGross ? [gross] + units : units + [gross]
  }
}

private func vdkDate(_ raw: String, time: String = "00:00:00") throws -> String {
  let parts = raw.split(separator: "/").compactMap { Int($0) }
  guard parts.count == 3 else { throw vdkError("Ungültiges Datum.") }
  return try importDate(String(format: "%04d-%02d-%02dT", parts[2], parts[1], parts[0]) + time)
}

private func vdkError(_ reason: String) -> PortfolioIOError { .invalid("VDK Bank: \(reason)") }

private func vdkAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
  decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

private func vdkMatch(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
  guard let row = try vdkOptional(text, pattern, label) else { throw vdkError("\(label) fehlt.") }
  return row
}

private func vdkOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
  let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
  guard rows.count <= 1 else { throw vdkError("\(label) ist mehrdeutig.") }
  return rows.first
}
