import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on ETradePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let eTradePurchase = "EMPLOYEE STOCK PLAN PURCHASE CONFIRMATION"
private let eTradeRelease = "EMPLOYEE STOCK PLAN RELEASE CONFIRMATION"
private let eTradeSale = "Trade Date Settlement Date Quantity Price Settlement Amount"
private let eTradeMoney = #"(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\.[0-9]{2}"#
private let eTradeNumber = #"[0-9][0-9,.]*"#
private let eTradeTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let eTradeUSD = "USD"

func isETradeDocument(_ raw: String) -> Bool {
    let issuer = raw.contains("E*TRADE Securities LLC") || raw.contains("E*TRADE from Morgan Stanley")
    return issuer && [eTradePurchase, eTradeRelease, eTradeSale].contains { raw.contains($0) }
}

func parseETradePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "E*TRADE Securities LLC")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let kinds = [eTradePurchase, eTradeRelease, eTradeSale].filter { lines.contains($0) }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }),
            kinds.count == 1, let kind = kinds.first, isETradeDocument(raw)
        else { throw eTradeError("Absender oder Belegtyp ist nicht eindeutig.") }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == eTradeUSD,
            context.portfolioId?.isEmpty == false
        else { throw eTradeError("Wähle ein USD-Konto und ein Depot.") }
        if kind == eTradeRelease {
            try appendETradeRelease(lines, context: context, result: &result)
        } else {
            guard lines.filter({ $0 == kind }).count == 1 else {
                throw eTradeError("Mehrere Buchungsbelege wurden zusammengefügt.")
            }
            if kind == eTradePurchase {
                try appendETradePurchase(lines, context: context, result: &result)
            } else {
                try appendETradeSale(lines, context: context, result: &result)
            }
        }
    } catch {
        result.transactions = []
        result.securities = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendETradePurchase(
    _ lines: [String], context: ImportContext, result: inout ImportPreview
) throws {
    guard lines.contains("Purchase Summary") else { throw eTradeError("Kaufübersicht des Mitarbeiterplans fehlt.") }
    let company = try eTradeField(
        lines, #"^Company Name \(Symbol\) (.+), Beginning Balance [0-9.,]+$"#, "Firma")
    guard company.index + 1 < lines.count,
        let position = regexFirst(
            lines[company.index + 1], "^(.+?) *\\((\(eTradeTicker))\\) Shares Purchased (\(eTradeNumber))$")
    else { throw eTradeError("Firmenfortsetzung, Ticker und Stückzahl sind nicht eindeutig.") }
    let shares = try eTradeDecimal(position[3], precision: 8)
    let date = try eTradeDate(eTradeField(lines, #"^Purchase Date ([0-9]{2}-[0-9]{2}-[0-9]{4})$"#, "Kauftag").fields[1])
    let pricePattern = "^Total Price \\(\\$(\(eTradeMoney))\\)(?: .*)?$"
    let prices = try lines.filter { $0.hasPrefix("Total Price ") }.map { line in
        try eTradeDecimal(eTradeField([line], pricePattern, "Kaufbetrag").fields[1])
    }
    guard let price = prices.first, prices.count <= 2, prices.allSatisfy({ $0 == price }) else {
        throw eTradeError("Gedruckte Kaufbeträge stimmen nicht überein.")
    }
    let contribution = try eTradeDecimal(eTradeField(
        lines, "^Total Contributions \\$(\(eTradeMoney))(?: .*)?$", "Einzahlungen").fields[1])
    let refund = try eTradeDecimal(eTradeField(
        lines, "^Amount Refunded \\(\\$(\(eTradeMoney))\\)(?: .*)?$", "Erstattung").fields[1])
    let gains = lines.filter { $0.hasPrefix("Taxable Gain ") }
    guard shares > 0, price > 0, contribution - refund == price, gains.count <= 1,
        lines.contains(where: { regexFirst($0, #"^Grant Date Market Value \$[0-9.,]+$"#) != nil })
    else { throw eTradeError("Stückzahl, Beitrag, Erstattung oder Kaufbetrag ist widersprüchlich.") }
    if let gain = gains.first {
        let taxable = try eTradeDecimal(eTradeField([gain], "^Taxable Gain \\$(\(eTradeMoney))$", "Steuerpflichtiger Gewinn").fields[1])
        let total = try eTradeDecimal(eTradeField(lines, "^Total Value \\$(\(eTradeMoney))(?: .*)?$", "Gesamtwert").fields[1])
        guard total - price == taxable else { throw eTradeError("Gesamtwert und steuerpflichtiger Gewinn stimmen nicht überein.") }
    }
    let security = try eTradeSecurity(&result, context, name: company.fields[1] + " " + position[1], ticker: position[2])
    try appendImportTransaction(
        &result, context, type: "BUY", date: date, amount: decimalString(price),
        currency: eTradeUSD, shares: decimalString(shares), securityID: security.id, note: gains.first)
}

private func appendETradeSale(
    _ lines: [String], context: ImportContext, result: inout ImportPreview
) throws {
    let action = try eTradeField(lines, #"^Transaction Type: (.+)$"#, "Handelsrichtung").fields[1]
    guard action == "Sold" else { throw eTradeError("Diese Handelsbestätigung muss einen Verkauf ausweisen.") }
    let name = try eTradeField(lines, #"^Description: (.+)$"#, "Wertpapiername").fields[1]
    let isin = try eTradeField(lines, #"^Symbol / CUSIP / ISIN: .+ / ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "ISIN").fields[1]
    let tradeDate = #"[0-9]{2}/[0-9]{2}/[0-9]{4}"#
    let pattern = "^(\(tradeDate)) (\(tradeDate)) (\(eTradeNumber)) (\(eTradeNumber)) Principal \\$(\(eTradeMoney))$"
    let row = try eTradeField(lines, pattern, "Verkaufszeile").fields
    let date = try eTradeDate(row[1])
    let settlement = try eTradeDate(row[2])
    let shares = try eTradeDecimal(row[3], precision: 8)
    let price = try eTradeDecimal(row[4], precision: 8)
    let principal = try eTradeDecimal(row[5])
    let net = try eTradeDecimal(eTradeField(lines, "^Net Amount \\$(\(eTradeMoney))$", "Nettoerlös").fields[1])
    guard date <= settlement, shares > 0, price > 0, net > 0, principal >= net,
        abs(rounded(shares * price) - principal) <= Decimal(string: "0.01")!
    else { throw eTradeError("Verkaufsbetrag, Stückzahl, Kurs oder Datum widerspricht dem Beleg.") }
    let units = principal == net ? [] : [
        TransactionUnit(type: "FEE", amount: decimalString(principal - net), currency: eTradeUSD)
    ]
    let security = try eTradeSecurity(&result, context, name: name, isin: isin)
    try appendImportTransaction(
        &result, context, type: "SELL", date: date, amount: decimalString(net),
        currency: eTradeUSD, shares: decimalString(shares), securityID: security.id, units: units)
}

private func appendETradeRelease(
    _ lines: [String], context: ImportContext, result: inout ImportPreview
) throws {
    let starts = lines.indices.filter { lines[$0] == eTradeRelease }
    let due = try eTradeField(lines, "^Total Due Participant \\$(\(eTradeMoney))$", "Barauszahlung")
    guard let first = starts.first, first < due.index, starts.count <= 2 else {
        throw eTradeError("Abrechnung der Mitarbeiteraktien ist mehrdeutig.")
    }
    if starts.count == 2 {
        let localTaxPage = lines[starts[1]...]
        guard starts[1] > due.index, localTaxPage.contains("Tax Details in Local Currency"),
            !localTaxPage.contains(where: { $0.hasPrefix("Award Shares ") || $0.hasPrefix("Shares Traded ") })
        else {
            throw eTradeError("Wiederholte Freigabe ohne getrennte lokale Steuerinformation.")
        }
    }
    let body = Array(lines[first...due.index])
    let company = try eTradeField(
        body, "^Company Name \\(Symbol\\) (.+) Market Value Per Share \\$(\(eTradeNumber))$", "Firma und Marktpreis")
    let ticker = try eTradeField(
        body, "^\\((\(eTradeTicker))\\) Award Price Per Share \\$\(eTradeNumber)$", "Ticker").fields[1]
    let date = try eTradeDate(eTradeField(
        body, #"^Account Number .+ Release Date ([0-9]{2}-[0-9]{2}-[0-9]{4})$"#, "Freigabetag").fields[1])
    let released = try eTradeDecimal(eTradeField(
        body, "^Tax Payment Method Withhold Shares Shares Released (\(eTradeNumber))$", "Freigegebene Stückzahl").fields[1], precision: 8)
    let awarded = try eTradeDecimal(eTradeField(
        body, "^Award Shares (\(eTradeNumber)) Cash Distribution$", "Zugewiesene Stückzahl").fields[1], precision: 8)
    let market = try eTradeDecimal(eTradeField(
        body, "^Market Value \\$(\(eTradeMoney)) Taxable Gain .+$", "Marktwert").fields[1])
    let covering = try eTradeField(
        body, "^Shares Traded \\((\(eTradeNumber))\\) Trade Value \\$(\(eTradeMoney))$", "Verkauf zur Steuerdeckung").fields
    let retained = try eTradeField(
        body, "^Shares Issued (\(eTradeNumber)) Total Tax \\(\\$(\(eTradeMoney))\\)$", "Ausgegebene Aktien und Steuer").fields
    let sold = try eTradeDecimal(covering[1], precision: 8)
    let issued = try eTradeDecimal(retained[1], precision: 8)
    let proceeds = try eTradeDecimal(covering[2])
    let withholding = try eTradeDecimal(retained[2])
    let price = try eTradeDecimal(company.fields[2], precision: 8)
    let totalTax = try eTradeDecimal(eTradeField(
        body, "^Total Gain \\$\(eTradeMoney) Total Tax \\$(\(eTradeMoney))$", "Gesamtsteuer").fields[1])
    guard released > 0, issued >= 0, sold > 0, price > 0, withholding > 0,
        released == awarded, released == issued + sold, rounded(released * price) == market,
        rounded(sold * price) == proceeds, proceeds == withholding, withholding == totalTax,
        try eTradeDecimal(due.fields[1]) == 0
    else { throw eTradeError("Aktienfreigabe, Verkauf, Steuer oder Barauszahlung sind nicht vollständig abgestimmt.") }
    let notes = body.filter { regexFirst($0, #"^Award Number [0-9]+$"#) != nil }
    guard notes.count <= 1 else { throw eTradeError("Zuteilungsnummer ist mehrdeutig.") }
    let security = try eTradeSecurity(&result, context, name: company.fields[1], ticker: ticker)
    try appendImportTransaction(
        &result, context, type: "DELIVERY_INBOUND", date: date, amount: decimalString(market),
        currency: eTradeUSD, shares: decimalString(released), securityID: security.id, note: notes.first)
    try appendImportTransaction(
        &result, context, type: "SELL", date: date, amount: decimalString(proceeds),
        currency: eTradeUSD, shares: decimalString(sold), securityID: security.id, note: notes.first)
    let taxNote = (["Tax withheld to cover"] + notes).joined(separator: " | ")
    try appendImportTransaction(
        &result, context, type: "REMOVAL", date: date, amount: decimalString(withholding),
        currency: eTradeUSD, note: taxNote)
}

private func eTradeSecurity(
    _ preview: inout ImportPreview, _ context: ImportContext,
    name: String, isin: String? = nil, ticker: String? = nil
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, ticker: ticker, currency: eTradeUSD)
    guard security.currency == eTradeUSD, ticker == nil || security.ticker == ticker,
        isin == nil || security.isin == isin
    else { throw eTradeError("Vorhandene Wertpapierkennung oder Währung widerspricht dem Beleg.") }
    return security
}

private func eTradeField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count == 1 else { throw eTradeError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func eTradeDate(_ value: String) throws -> String {
    guard let fields = regexFirst(value, #"^([0-9]{2})[-/]([0-9]{2})[-/]([0-9]{4})$"#) else {
        throw eTradeError("Ungültiges US-Datum.")
    }
    return try importDate(fields[3] + "-" + fields[1] + "-" + fields[2])
}

private func eTradeDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "en", precision: precision))
}

private func eTradeError(_ message: String) -> PortfolioIOError {
    .invalid("E*TRADE: " + message)
}
