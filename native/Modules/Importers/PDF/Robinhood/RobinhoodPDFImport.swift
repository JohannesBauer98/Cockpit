import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement layout, transaction order, and withholding tax based on RobinhoodPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let rhNumber = #"[0-9][0-9.,]*"#
private let rhDate = #"([0-9]{2})/([0-9]{2})/([0-9]{4})"#
private let rhISODate = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#
private let rhTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let rhUSDate = #"[0-9]{2}/[0-9]{2}/[0-9]{4}"#
private let rhHeader = "Description Symbol Acct Type Transaction Date Qty Price Debit Credit"
private let rhTrade = "^(?:(.+?) )?(" + rhTicker + ") Cash (Buy|Sell) (" + rhUSDate +
    ") (" + rhNumber + ") \\$(" + rhNumber + ") \\$(" + rhNumber + ")$"

private struct RobinhoodRow {
    let type: String
    let date: String
    let amount: String
    var shares = "0"
    var ticker: String?
    var cusip: String?
    var name: String?
    var note: String?

    var debit: Bool { ["BUY", "REMOVAL", "TAXES"].contains(type) }
}

private struct RobinhoodResolvedRow {
    let row: RobinhoodRow
    let securityID: String?
}

private struct RobinhoodTaxKey: Hashable {
    let date: String
    let securityID: String
}

func isRobinhoodDocument(_ raw: String) -> Bool {
    raw.contains("Account Activity") &&
        regexFirst(raw, #"(?im)^\h*help@robinhood\.com(?:\h|$)"#) != nil
}

func parseRobinhoodPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let source = "Robinhood Financial LLC"
    do {
        let text = raw.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
            .filter { !$0.isEmpty }
        guard isRobinhoodDocument(raw), lines.contains(where: {
            regexFirst($0, #"^Individual Account #: ?[A-Z0-9*-]+$"#) != nil
        }) else { throw rhError("Das Layout eines privaten Brokerage-Kontos wurde nicht erkannt.") }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "USD" else {
            throw rhError("Wähle ein Verrechnungskonto in USD.")
        }
        let rows = try robinhoodActivity(lines)
        var preview = ImportPreview(source: source)
        try robinhoodAppend(rows, context: context, preview: &preview)
        return preview
    } catch {
        var preview = ImportPreview(source: source)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func rhError(_ message: String) -> PortfolioIOError {
    .invalid("Robinhood: " + message)
}

private func rhMoney(_ raw: String) throws -> String {
    let amount = try importNumber(raw, locale: "en", precision: 2)
    guard decimalValue(amount) > 0 else { throw rhError("Der Buchungsbetrag muss positiv sein.") }
    return amount
}

private func rhDateValue(_ raw: String) throws -> String {
    guard let match = regexFirst(raw, "^" + rhDate + "$") else {
        throw rhError("Ungültiges Buchungsdatum.")
    }
    return try importDate(match[3] + "-" + match[1] + "-" + match[2])
}

private func robinhoodActivity(_ lines: [String]) throws -> [RobinhoodRow] {
    var rows: [RobinhoodRow] = []
    var totals: (debit: Decimal, credit: Decimal)?
    var inActivity = false
    var awaitingHeader = false
    var index = 0
    while index < lines.count {
        try Task.checkCancellation()
        let line = lines[index]
        index += 1
        if line == "Account Activity" {
            guard totals == nil, !inActivity, !awaitingHeader else {
                throw rhError("Der Kontoauszug enthält mehrere oder überlappende Aktivitätstabellen.")
            }
            inActivity = true
            awaitingHeader = true
            continue
        }
        guard inActivity else { continue }
        if awaitingHeader {
            guard line == rhHeader else { throw rhError("Die Aktivitätstabelle hat unbekannte Spalten.") }
            awaitingHeader = false
            continue
        }
        if regexFirst(line, #"^Page [0-9]+ of [0-9]+$"#) != nil {
            inActivity = false
            continue
        }
        if let total = regexFirst(line, "^Total Funds Paid and Received \\$(" + rhNumber +
            ") \\$(" + rhNumber + ")$") {
            totals = (decimalValue(try importNumber(total[1], locale: "en", precision: 2)),
                decimalValue(try importNumber(total[2], locale: "en", precision: 2)))
            inActivity = false
            continue
        }
        var trade = regexFirst(line, rhTrade)
        var precedingName: String?
        if trade == nil, index < lines.count, let next = regexFirst(lines[index], rhTrade), next[1].isEmpty,
           !line.contains(" Cash "), regexFirst(line, #"\$|^CUSIP:|[0-9]{2}/[0-9]{2}/[0-9]{4}"#) == nil {
            trade = next
            precedingName = line
            index += 1
        }
        if let trade {
            guard let name = precedingName ?? (trade[1].isEmpty ? nil : trade[1]),
                  index < lines.count, let cusip = regexFirst(lines[index], #"^CUSIP: ([A-Z0-9]{9})$"#)
            else { throw rhError("Name oder CUSIP eines Wertpapierhandels fehlt.") }
            index += 1
            let amount = try rhMoney(trade[7])
            let shares = try importNumber(trade[5], locale: "en")
            let price = decimalValue(try importNumber(trade[6], locale: "en"))
            guard decimalValue(shares) > 0, price > 0, rounded(decimalValue(shares) * price) == decimalValue(amount)
            else { throw rhError("Kurs, Stückzahl und Handelsbetrag stimmen nicht überein.") }
            rows.append(RobinhoodRow(type: trade[3] == "Buy" ? "BUY" : "SELL", date: try rhDateValue(trade[4]),
                amount: amount, shares: shares, ticker: trade[2], cusip: cusip[1], name: name))
        } else {
            rows.append(try robinhoodCashRow(line))
        }
    }
    guard !rows.isEmpty, !inActivity, !awaitingHeader, let totals else {
        throw rhError("Die Aktivitätstabelle ist leer oder ihre Summenzeile fehlt.")
    }
    let debit = rows.filter(\.debit).reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let credit = rows.filter { !$0.debit }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard debit == totals.debit, credit == totals.credit else {
        throw rhError("Die Buchungen stimmen nicht mit den Summen der Aktivitätstabelle überein.")
    }
    return rows
}

private func robinhoodCashRow(_ line: String) throws -> RobinhoodRow {
    if let row = regexFirst(line, "^Cash Div: R/D (" + rhISODate + ") P/D (" + rhISODate + ") - (" +
        rhNumber + ") shares at (" + rhNumber + ") (" + rhTicker + ") Cash CDIV (" + rhUSDate +
        ") \\$(" + rhNumber + ")$") {
        let date = try importDate(row[2])
        let recordDate = try importDate(row[1])
        let shares = try importNumber(row[3], locale: "en")
        let price = decimalValue(try importNumber(row[4], locale: "en"))
        let amount = try rhMoney(row[7])
        guard recordDate <= date, try rhDateValue(row[6]) == date, decimalValue(shares) > 0,
              price > 0, rounded(decimalValue(shares) * price) == decimalValue(amount)
        else { throw rhError("Datum, Stückzahl oder Betrag der Dividende ist widersprüchlich.") }
        return RobinhoodRow(type: "DIVIDENDS", date: date, amount: amount, shares: shares, ticker: row[5])
    }
    if let row = regexFirst(line, "^Foreign Tax Withh?olding at \\$(" + rhNumber + ") (" + rhTicker +
        ") Cash DTAX (" + rhUSDate + ") \\$(" + rhNumber + ")$") {
        let amount = try rhMoney(row[4])
        guard try rhMoney(row[1]) == amount else { throw rhError("Die ausgewiesene Quellensteuer ist widersprüchlich.") }
        return RobinhoodRow(type: "TAXES", date: try rhDateValue(row[3]), amount: amount, ticker: row[2])
    }
    if let row = regexFirst(line, "^Interest Payment Sweep INT (" + rhUSDate + ") \\$(" + rhNumber + ")$") {
        return RobinhoodRow(type: "INTEREST", date: try rhDateValue(row[1]), amount: try rhMoney(row[2]))
    }
    if let row = regexFirst(line, "^(ACH Deposit|ACH Withdrawal|Transfer from .+|Cash back from .+) Cash (ACH|ITRF|XENT_CC) (" +
        rhUSDate + ") \\$(" + rhNumber + ")$") {
        let note = row[1]
        let type: String
        switch row[2] {
        case "ACH" where note == "ACH Deposit": type = "DEPOSIT"
        case "ACH" where note == "ACH Withdrawal": type = "REMOVAL"
        case "XENT_CC" where note.hasPrefix("Cash back from "): type = "DEPOSIT"
        case "ITRF" where note.hasPrefix("Transfer from Brokerage to "): type = "REMOVAL"
        case "ITRF" where note.hasPrefix("Transfer from ") && note.hasSuffix(" to Brokerage"): type = "DEPOSIT"
        default: throw rhError("Art oder Richtung der Kontobewegung ist nicht eindeutig.")
        }
        return RobinhoodRow(type: type, date: try rhDateValue(row[3]), amount: try rhMoney(row[4]), note: note)
    }
    throw rhError("Die Aktivitätstabelle enthält eine unbekannte oder unvollständige Buchungszeile.")
}

private func robinhoodAppend(_ rows: [RobinhoodRow], context: ImportContext, preview: inout ImportPreview) throws {
    // The original parser first populates its security cache from the trade blocks.
    let groups = [
        rows.filter { $0.type == "BUY" || $0.type == "SELL" },
        rows.filter { $0.type == "DIVIDENDS" },
        rows.filter { $0.type == "TAXES" },
        rows.filter { $0.type == "DEPOSIT" || $0.type == "REMOVAL" },
        rows.filter { $0.type == "INTEREST" },
    ]
    var resolved: [RobinhoodResolvedRow] = []
    for row in groups.joined() {
        let securityID = try robinhoodSecurity(row, context: context, preview: &preview)?.id
        resolved.append(RobinhoodResolvedRow(row: row, securityID: securityID))
    }

    let dividends = robinhoodTaxGroups(resolved, type: "DIVIDENDS")
    let taxes = robinhoodTaxGroups(resolved, type: "TAXES")
    var usedTaxIndices: Set<Int> = []
    var replacement: [Int: (net: String, unit: TransactionUnit)] = [:]
    for (key, taxIndices) in taxes {
        guard let dividendIndices = dividends[key], dividendIndices.count == 1, taxIndices.count == 1 else {
            continue
        }
        let dividend = dividendIndices[0]
        let tax = taxIndices[0]
        let amount = resolved[tax].row.amount
        let net = decimalValue(resolved[dividend].row.amount) - decimalValue(amount)
        guard net >= 0 else { throw rhError("Die Quellensteuer übersteigt die Bruttodividende.") }
        replacement[dividend] = (decimalString(net), TransactionUnit(type: "TAX", amount: amount, currency: "USD"))
        usedTaxIndices.insert(tax)
    }

    for (index, value) in resolved.enumerated() where !usedTaxIndices.contains(index) {
        let row = value.row
        let merge = replacement[index]
        try appendImportTransaction(&preview, context, type: row.type, date: row.date,
            amount: merge?.net ?? row.amount, currency: "USD", shares: row.shares,
            securityID: value.securityID, units: merge.map { [$0.unit] } ?? [], note: row.note)
    }
}

private func robinhoodTaxGroups(_ rows: [RobinhoodResolvedRow], type: String) -> [RobinhoodTaxKey: [Int]] {
    var groups: [RobinhoodTaxKey: [Int]] = [:]
    for (index, value) in rows.enumerated() where value.row.type == type {
        if let id = value.securityID {
            let key = RobinhoodTaxKey(date: value.row.date, securityID: id)
            groups[key, default: []].append(index)
        }
    }
    return groups
}

private func robinhoodSecurity(
    _ row: RobinhoodRow, context: ImportContext, preview: inout ImportPreview
) throws -> Security? {
    guard let ticker = row.ticker else { return nil }
    // PP stores the nine-character US identifier in the WKN field. The general importer
    // intentionally accepts only six-character German WKN identifiers in that field.
    let matches = (context.existingSecurities + preview.securities).filter {
        $0.ticker?.uppercased() == ticker || (row.cusip != nil && $0.wkn?.uppercased() == row.cusip)
    }
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    if let existing = candidates.first {
        guard candidates.count == 1, existing.currency == "USD",
              existing.ticker.map({ $0.uppercased() == ticker }) ?? true,
              row.cusip.map({ cusip in existing.wkn.map { $0.uppercased() == cusip } ?? true }) ?? true
        else { throw rhError("Ticker und CUSIP gehören nicht eindeutig zu einem USD-Wertpapier.") }
        return existing
    }
    let security = Security(id: UUID().uuidString.lowercased(), name: row.name ?? ticker,
        currency: "USD", wkn: row.cusip, ticker: ticker, feed: "MANUAL")
    preview.securities.append(security)
    return security
}
