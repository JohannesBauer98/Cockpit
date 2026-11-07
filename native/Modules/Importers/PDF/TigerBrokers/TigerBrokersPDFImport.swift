import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on TigerBrokersPteLtdPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let tigerSource = "Tiger Brokers (Singapore) Pte. Ltd."
let tigerIssuer = "Tiger Brokers (Singapore) PTE.LTD."
let tigerTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
let tigerDay = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#
let tigerClock = #"[0-9]{2}:[0-9]{2}:[0-9]{2}"#
let tigerNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#

struct TigerBooking {
    let type: String
    let date: String
    let amount: Decimal
    var shares = "0"
    var ticker: String? = nil
    var note: String? = nil
    var units: [TransactionUnit] = []
    var printedSecurityName: String? = nil
}

func isTigerBrokersDocument(_ raw: String) -> Bool {
    regexFirst(raw, #"^\h*Tiger Brokers \(Singapore\) PTE\.LTD\.\h*$"#, options: .anchorsMatchLines) != nil
}

func parseTigerBrokersPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isTigerBrokersDocument(raw) else { throw tigerError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty && $0 != tigerIssuer && !$0.hasPrefix("Address: 1 Raffles Place,") }
        let periods = Set(lines.compactMap {
            regexFirst($0, #"^Activity Statement : ([0-9]{4}\.[0-9]{2}\.[0-9]{2}) - ([0-9]{4}\.[0-9]{2}\.[0-9]{2})$"#)?[0]
        })
        guard periods.count == 1 else { throw tigerError("Auszugszeitraum ist nicht eindeutig.") }
        let currencies = Set(lines.compactMap {
            regexFirst($0, "^(?:.* (?:Base Currency :|Cash)|Stock Currency:) ([A-Z]{3})$")?[1]
        })
        guard currencies == ["USD"] else { throw tigerError("Es ist genau eine belegte USD-Kontowährung erforderlich.") }
        let rows = lines.filter { !$0.hasPrefix("Activity Statement : ") }
        let securities = tigerSecurityNames(rows)
        let trades = try tigerTrades(rows)
        let distributions = try tigerDistributions(rows)
        let cash = try tigerCash(rows)
        let bookings = trades.bookings + distributions.dividends + distributions.refunds + cash
        if trades.requiresCashReconciliation {
            let period = regexFirst(periods.first!, #"^Activity Statement : ([0-9.]+) - ([0-9.]+)$"#)!
            let start = try importDate(period[1].replacingOccurrences(of: ".", with: "-"))
            let end = try importDate(period[2].replacingOccurrences(of: ".", with: "-"))
            guard start <= end, bookings.allSatisfy({ $0.date.prefix(10) >= start.prefix(10) && $0.date.prefix(10) <= end.prefix(10) }) else {
                throw tigerError("A booking is outside the wrapped statement period.")
            }
            try tigerReconcileWrappedStatement(rows, trades: trades.bookings, dividends: distributions.dividends,
                                                otherCash: distributions.refunds + cash)
        }
        guard !bookings.isEmpty else { throw tigerError("Der Auszug enthält keine unterstützten Buchungen.") }
        var preview = ImportPreview(source: tigerSource)
        for booking in bookings {
            try Task.checkCancellation()
            guard booking.amount > 0 else { throw tigerError("Buchungsbetrag muss positiv sein.") }
            let security = try booking.ticker.map { ticker in
                guard let names = securities[ticker], names.count == 1, let name = names.first else {
                    throw tigerError("Wertpapier zu \(ticker) ist nicht eindeutig zugeordnet.")
                }
                guard booking.printedSecurityName == nil || booking.printedSecurityName == name else {
                    throw tigerError("The purchase name contradicts the financial instrument table.")
                }
                let title = try importSecurity(&preview, context, name: name, ticker: ticker, currency: "USD")
                guard title.ticker == ticker, title.currency == "USD" else {
                    throw tigerError("Wertpapierkennung oder Währung ist widersprüchlich.")
                }
                return title
            }
            try appendImportTransaction(&preview, context, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: "USD", shares: booking.shares,
                securityID: security?.id, units: booking.units, note: booking.note)
        }
        if trades.requiresCashReconciliation {
            preview.warnings.append("Both Tiger purchases are included and reconcile with the cash report. PP 0.90.0 omits the wrapped commission purchase.")
        }
        return preview
    } catch {
        var preview = ImportPreview(source: tigerSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func tigerError(_ message: String) -> PortfolioIOError { .invalid("Tiger Brokers: " + message) }

func tigerValue(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "en", precision: precision))
}

func tigerSection(_ rows: [String], start: String, end: Set<String>) -> [String] {
    guard let first = rows.firstIndex(of: start) else { return [] }
    return Array(rows.dropFirst(first + 1).prefix { !end.contains($0) })
}

func tigerUnit(_ type: String, _ amount: Decimal) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: "USD")
}

private func tigerSecurityNames(_ lines: [String]) -> [String: Set<String>] {
    let entries = tigerSection(lines, start: "Financial Instrument Information", end: ["Base Currency Exchange Rate", "Disclaimer"])
    let pattern = "^(" + tigerTicker + ") (.+) 1$"
    var securities: [String: Set<String>] = [:]
    for line in entries {
        if let row = regexFirst(line, pattern) {
            securities[row[1], default: []].insert(row[2])
        }
    }
    return securities
}

private func tigerCash(_ rows: [String]) throws -> [TigerBooking] {
    let pattern = "^(" + tigerDay + ") Deposit (.+?) (" + tigerNumber + ")$"
    var deposits: [TigerBooking] = []
    for line in rows where regexFirst(line, "^" + tigerDay + " (?:Deposit|Withdrawal)\\b") != nil {
        guard let row = regexFirst(line, pattern), !row[2].isEmpty,
              regexFirst(row[2], "^[0-9.,]+$") == nil else {
            throw tigerError("Zahlungsverkehr enthält eine noch nicht belegte Buchungszeile.")
        }
        deposits.append(TigerBooking(type: "DEPOSIT", date: try importDate(row[1]), amount: try tigerValue(row[3]), note: row[2]))
    }
    return deposits
}
