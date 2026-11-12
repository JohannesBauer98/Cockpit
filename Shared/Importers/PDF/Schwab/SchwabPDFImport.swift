import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement, date, and ADR fee rules based on SchwabPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let schwabIssuer = "Charles Schwab & Co., Inc."
private let schwabPeriodHeader = "Account Number Statement Period"
private let schwabDetails = "Transaction Details"
private let schwabColumns = [
    "Symbol/ Price/Rate Charges/ Realized",
    "Date Category Action CUSIP Description Quantity per Share($) Interest($) Amount($) Gain/(Loss)($)",
]
private let schwabNumber = #"[0-9][0-9.,]*"#
private let schwabTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let schwabMonths = [
    "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December",
]

private struct SchwabBooking {
    let type: String
    let date: String
    let ticker: String
    let name: String
    let shares: String
    var amount: Decimal
    var units: [TransactionUnit] = []
}

func isSchwabDocument(_ raw: String) -> Bool {
    raw.contains(schwabIssuer) && raw.contains("Schwab One") && raw.contains(schwabPeriodHeader)
}

func parseSchwabPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isSchwabDocument(raw) else { throw schwabError("Absender oder Auszugstyp fehlt.") }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "USD" else {
            throw schwabError("Wähle ein Verrechnungskonto in USD.")
        }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping
        }.filter { !$0.isEmpty }
        let dateRange = try schwabPeriod(lines)
        let rows = try schwabBookings(lines, dateRange: dateRange)
        var preview = ImportPreview(source: schwabIssuer)
        for type in ["BUY", "DIVIDENDS"] {
            for row in rows where row.type == type {
                let security = try importSecurity(&preview, context, name: row.name, ticker: row.ticker, currency: "USD")
                guard security.currency == "USD",
                    security.ticker.map({ $0.uppercased() == row.ticker }) ?? true
                else { throw schwabError("Die Wertpapierkennung verweist auf eine widersprüchliche Zuordnung.") }
                try appendImportTransaction(&preview, context, type: row.type, date: row.date,
                    amount: decimalString(row.amount), currency: "USD", shares: row.shares,
                    securityID: security.id, units: row.units)
            }
        }
        return preview
    } catch {
        var preview = ImportPreview(source: schwabIssuer)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func schwabError(_ message: String) -> PortfolioIOError { .invalid("Schwab: " + message) }

private func schwabPeriod(_ lines: [String]) throws -> ClosedRange<String> {
    var periods: Set<ClosedRange<String>> = []
    for index in lines.indices where lines[index] == schwabPeriodHeader {
        guard index + 1 < lines.count, let row = regexFirst(lines[index + 1],
            #"^.+ ([A-Z][a-z]+) ([0-9]{1,2})-([0-9]{1,2}), ([0-9]{4})$"#),
            let monthIndex = schwabMonths.firstIndex(of: row[1]),
            let startDay = Int(row[2]), let endDay = Int(row[3])
        else { throw schwabError("Der Auszugszeitraum fehlt oder hat ein unbelegtes Format.") }
        let month = String(format: "%02d", monthIndex + 1)
        let start = try importDate(row[4] + "-" + month + "-" + String(format: "%02d", startDay))
        let end = try importDate(row[4] + "-" + month + "-" + String(format: "%02d", endDay))
        guard start <= end else { throw schwabError("Der Auszugszeitraum ist widersprüchlich.") }
        periods.insert(start...end)
    }
    guard periods.count == 1, let period = periods.first else {
        throw schwabError("Die Auszugsseiten nennen unterschiedliche Zeiträume.")
    }
    return period
}

private func schwabAmount(_ text: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(text, locale: "en", precision: precision))
}

private func schwabBookings(_ lines: [String], dateRange: ClosedRange<String>) throws -> [SchwabBooking] {
    var rows: [SchwabBooking] = []
    var open = false
    var sawDetails = false
    var summary: Decimal?
    var date: String?
    var eligibleDividends: [String: Int] = [:]
    var columnsRemaining = 0
    let year = String(dateRange.lowerBound.prefix(4))
    for original in lines {
        try Task.checkCancellation()
        if original == schwabDetails || original == schwabDetails + " (continued)" {
            guard !open, summary == nil, sawDetails == (original != schwabDetails) else {
                throw schwabError("Die Buchungstabellen sind nicht eindeutig getrennt.")
            }
            open = true
            sawDetails = true
            columnsRemaining = schwabColumns.count
            continue
        }
        guard open else { continue }
        if columnsRemaining > 0 {
            guard original == schwabColumns[schwabColumns.count - columnsRemaining] else {
                throw schwabError("Die Spalten der Buchungstabelle haben ein unbekanntes Layout.")
            }
            columnsRemaining -= 1
            continue
        }
        if regexFirst(original, #"^[0-9]+ of [0-9]+$"#) != nil {
            open = false
            continue
        }
        if let total = regexFirst(original, #"^Total Transactions (\()?\$("#
            + schwabNumber + #")(\))?$"#) {
            guard total[1].isEmpty == total[3].isEmpty else {
                throw schwabError("Das Vorzeichen der Abschlusssumme ist nicht eindeutig.")
            }
            let amount = try schwabAmount(total[2])
            summary = total[1].isEmpty ? amount : -amount
            open = false
            continue
        }

        let dated = regexFirst(original, #"^([0-9]{2})/([0-9]{2}) (.+)$"#)
        let line = dated?[3] ?? original
        if let dated {
            let explicitDate = try importDate(year + "-" + dated[1] + "-" + dated[2])
            guard dateRange.contains(explicitDate) else { throw schwabError("Ein Buchungstag liegt außerhalb des Auszugs.") }
            date = explicitDate
            eligibleDividends.removeAll(keepingCapacity: true)
        }
        guard let date else { throw schwabError("Der ersten Buchung fehlt der Buchungstag.") }
        if let trade = regexFirst(line, "^Purchase (?:Reinvested Shares )?(" + schwabTicker +
            ") (.+?) (" + schwabNumber + ") (" + schwabNumber + ") \\((" + schwabNumber + ")\\)$") {
            let shares = try schwabAmount(trade[3], precision: 8)
            let price = try schwabAmount(trade[4], precision: 8)
            let amount = try schwabAmount(trade[5])
            // The original parser guards against shifted interest or charge columns.
            let tolerance = Decimal(string: "0.01")! + (price + shares) * Decimal(string: "0.0001")!
            guard shares > 0, price > 0, amount > 0, abs(shares * price - amount) <= tolerance else {
                throw schwabError("Kaufbetrag, Kurs und Anteile stimmen nicht überein.")
            }
            rows.append(SchwabBooking(type: "BUY", date: date, ticker: trade[1], name: trade[2],
                shares: decimalString(shares), amount: amount))
        } else if let dividend = regexFirst(line, "^Dividend (?:Qual\\. Dividend|Qual Div Reinvest) (" +
            schwabTicker + ") (.+?) (" + schwabNumber + ")$") {
            let gross = try schwabAmount(dividend[3])
            guard gross > 0 else { throw schwabError("Die Bruttodividende muss positiv sein.") }
            eligibleDividends[dividend[1]] = rows.count
            rows.append(SchwabBooking(type: "DIVIDENDS", date: date, ticker: dividend[1], name: dividend[2],
                shares: "0", amount: gross))
        } else if let fee = regexFirst(line, "^Expense ADR Pass Thru (" + schwabTicker +
            ") .+? \\((" + schwabNumber + ")\\)$") {
            guard dated == nil, let dividendIndex = eligibleDividends[fee[1]] else {
                throw schwabError("Eine ADR-Gebühr lässt sich keiner Dividende im Tagesblock zuordnen.")
            }
            let amount = try schwabAmount(fee[2])
            guard amount > 0, rows[dividendIndex].amount >= amount else {
                throw schwabError("Die ADR-Gebühr ist größer als die verbliebene Dividende.")
            }
            rows[dividendIndex].amount -= amount
            rows[dividendIndex].units.append(TransactionUnit(type: "FEE", amount: decimalString(amount), currency: "USD"))
        } else {
            // Known line breaks contain only the remainder of the security name.
            guard dated == nil, regexFirst(line, #"^(?:BOND ETF|(?:Fee )?FSPONSORED ADR [0-9]+ ADR|REPS)$"#) != nil
            else { throw schwabError("Die Buchungstabelle enthält eine unbekannte Buchungszeile.") }
        }
    }
    guard !rows.isEmpty, !open, let summary else {
        throw schwabError("Die Buchungstabelle ist leer oder die Abschlusssumme fehlt.")
    }
    let net = rows.reduce(Decimal.zero) { $0 + ($1.type == "BUY" ? -$1.amount : $1.amount) }
    guard net == summary else { throw schwabError("Die Buchungen stimmen nicht mit der Abschlusssumme überein.") }
    return rows
}
