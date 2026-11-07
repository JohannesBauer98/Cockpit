import ImportKit
import Foundation
import PortfolioCore

private let revolutSource = "Revolut"
private let revolutTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let revolutISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let revolutMoney = #"((?:US)?\$|€)([0-9][0-9,.]*)"#
private let revolutEnglishDay = #"[0-9]{2} [A-Z][a-z]{2} [0-9]{4}"#

private struct RevolutPosition: Equatable {
    let name: String
    let isin: String
    let currency: String
}

private struct RevolutBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    var shares: String = "0"
    var ticker: String?
    var name: String?
    var isin: String?
    var fees: [Decimal] = []
    var note: String?
}

func isRevolutDocument(_ raw: String) -> Bool {
    let issuer = raw.contains("Revolut Trading Ltd") || raw.contains("Revolut Securities Europe UAB")
    return issuer && (raw.contains("Account Statement") || raw.contains("Trade Confirmation"))
}

func parseRevolutPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var preview = ImportPreview(source: revolutSource)
    let lines = raw.split(whereSeparator: \.isNewline).map {
        $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    do {
        let bookings: [RevolutBooking]
        if lines.contains("Trade Confirmation") {
            bookings = [try revolutConfirmation(lines)]
        } else if lines.contains(where: { $0.hasPrefix("Account Statement Revolut Trading Ltd") }) {
            bookings = try revolutLegacyActivity(lines)
        } else {
            bookings = try revolutModernActivity(lines, warnings: &preview.warnings)
        }
        guard !bookings.isEmpty else { throw revolutError("Keine belegten Buchungen gefunden.") }
        for booking in bookings {
            var target = context
            if let account = context.currencyAccountIds[booking.currency] {
                target.accountId = account
                target.accountCurrency = booking.currency
            }
            var securityID: String?
            if let ticker = booking.ticker {
                let security = try importSecurity(&preview, context, name: booking.name, isin: booking.isin,
                    ticker: ticker, currency: booking.currency)
                if let actual = security.isin, let expected = booking.isin, actual != expected {
                    throw revolutError("Wertpapierkennung und vorhandener Ticker widersprechen sich.")
                }
                securityID = security.id
            }
            let units = booking.fees.map {
                TransactionUnit(type: "FEE", amount: decimalString($0), currency: booking.currency)
            }
            try appendImportTransaction(&preview, target, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: booking.currency, shares: booking.shares,
                securityID: securityID, units: units, note: booking.note)
        }
        return preview
    } catch {
        var rejected = ImportPreview(source: revolutSource)
        rejected.errors = [error.localizedDescription]
        return rejected
    }
}

private func revolutConfirmation(_ lines: [String]) throws -> RevolutBooking {
    guard let first = lines.firstIndex(of: "Order details"),
          let end = lines.firstIndex(of: "Fees summary"), end == first + 3,
          lines[first + 1].contains("Total Amount") else {
        throw revolutError("In der Handelsbestätigung fehlt ein eindeutig ausgewiesener Abrechnungsbetrag.")
    }
    let pattern = "^(" + revolutTicker + ") (.+) (" + revolutISIN + #") (Buy|Sell) (\S+) "#
        + revolutMoney + " " + revolutMoney + " (" + revolutEnglishDay + ")$"
    guard let row = regexFirst(lines[first + 2], pattern) else {
        throw revolutError("Die Handelsbestätigung enthält keine eindeutige Orderzeile.")
    }
    let currency = revolutCurrency(row[6])
    let shares = try importNumber(row[5], locale: "en")
    let price = try revolutValue(row[7], precision: 8)
    let amount = try revolutValue(row[9])
    let fees = lines.compactMap { regexFirst($0, "^Total Fee charged " + revolutMoney + "$") }
    guard currency == revolutCurrency(row[8]), fees.count == 1, revolutCurrency(fees[0][1]) == currency else {
        throw revolutError("Währungen oder Gebühren der Order stimmen nicht überein.")
    }
    let fee = try revolutValue(fees[0][2])
    let isBuy = row[4] == "Buy"
    guard amount > 0, fee >= 0, price > 0, decimalValue(shares) > 0,
          rounded(decimalValue(shares) * price) + (isBuy ? fee : -fee) == amount else {
        throw revolutError("Kurs, Stückzahl, Gebühren und Abrechnungsbetrag stimmen nicht überein.")
    }
    return RevolutBooking(type: isBuy ? "BUY" : "SELL", date: try revolutDate(row[10]),
        currency: currency, amount: amount, shares: shares, ticker: row[1], name: row[2], isin: row[3], fees: [fee])
}

private func revolutLegacyActivity(_ lines: [String]) throws -> [RevolutBooking] {
    let header = "Trade Date Settle Date Currency Activity Type Symbol / Description Quantity Price Amount"
    let pattern = #"^([0-9]{2})/([0-9]{2})/([0-9]{4}) ([0-9]{2})/([0-9]{2})/([0-9]{4}) ([A-Z]{3}) (.+)$"#
    let tradePattern = "^BUY (" + revolutTicker + ") - (.+) - TRD (" + revolutTicker
        + #") B (\S+) at (\S+) (?:Principal|Agency)\. (\S+) (\S+) \(([0-9][0-9,.]*)\)$"#
    var deposits: [RevolutBooking] = []
    var trades: [RevolutBooking] = []
    var active = false
    var seenActivity = false
    for (index, line) in lines.enumerated() {
        if line == "ACTIVITY" {
            guard !seenActivity, lines.dropFirst(index + 1).first == header else {
                throw revolutError("Der Aktivitätsabschnitt ist nicht eindeutig.")
            }
            seenActivity = true
            active = true
        }
        if line == "SWEEP ACTIVITY" || line.hasPrefix("Clearing and Execution provided by") { active = false }
        guard regexFirst(line, #"^[0-9]{2}/[0-9]{2}/[0-9]{4}\b"#) != nil else { continue }
        guard active, let row = regexFirst(line, pattern), row[7] == "USD" else {
            throw revolutError("Unbekannte Buchung im älteren Kontoauszug.")
        }
        let date = try importDate("\(row[3])-\(row[1])-\(row[2])")
        let settlement = try importDate("\(row[6])-\(row[4])-\(row[5])")
        guard date <= settlement else { throw revolutError("Das Abwicklungsdatum liegt vor dem Handel.") }
        if let cash = regexFirst(row[8], #"^CDEP Cash Disbursement - Wallet \(USD\) ([0-9][0-9,.]*)$"#) {
            let amount = try revolutValue(cash[1])
            guard amount > 0 else { throw revolutError("Die Einzahlung ist nicht positiv.") }
            deposits.append(RevolutBooking(type: "DEPOSIT", date: date, currency: "USD", amount: amount))
        } else if let trade = regexFirst(row[8], tradePattern) {
            let shares = try importNumber(trade[6], locale: "en")
            let price = try revolutValue(trade[7], precision: 8)
            let debit = try revolutValue(trade[8])
            guard trade[1] == trade[3], decimalValue(shares) > 0, price > 0,
                  try shares == importNumber(trade[4], locale: "en"),
                  try price == revolutValue(trade[5], precision: 8),
                  debit >= rounded(decimalValue(shares) * price) else {
                throw revolutError("Der ältere Kauf enthält widersprüchliche Beträge.")
            }
            // The cash column is an explicit debit. This layout does not itemize the difference from the fill.
            trades.append(RevolutBooking(type: "BUY", date: date, currency: "USD", amount: debit,
                shares: shares, ticker: trade[1], name: trade[2]))
        } else {
            throw revolutError("Unbekannte Buchungsart im älteren Kontoauszug.")
        }
    }
    return deposits + trades
}

private func revolutModernActivity(_ lines: [String], warnings: inout [String]) throws -> [RevolutBooking] {
    var positions: [String: RevolutPosition] = [:]
    var balances: [String: Decimal] = [:]
    let positionPattern = "^(" + revolutTicker + ") (.+) (" + revolutISIN + #") \S+ "#
        + revolutMoney + " " + revolutMoney + #" [0-9,.]+%$"#
    for line in lines {
        if let row = regexFirst(line, positionPattern) {
            let currency = revolutCurrency(row[4])
            let position = RevolutPosition(name: row[2], isin: row[3], currency: currency)
            let key = currency + ":" + row[1]
            guard currency == revolutCurrency(row[6]), positions[key] == nil || positions[key] == position else {
                throw revolutError("Der Positionsüberblick enthält widersprüchliche Wertpapierdaten.")
            }
            positions[key] = position
        }
        if let row = regexFirst(line, #"^Cash value\* "# + revolutMoney + " " + revolutMoney + "$") {
            let currency = revolutCurrency(row[1])
            let change = try revolutValue(row[4]) - revolutValue(row[2])
            guard currency == revolutCurrency(row[3]), balances[currency] == nil || balances[currency] == change else {
                throw revolutError("Der Kontowert ist mehrdeutig.")
            }
            balances[currency] = change
        }
    }

    var transactions: [RevolutBooking] = []
    var currency: String?
    for line in lines {
        if let header = regexFirst(line, #"^([A-Z]{3}) Transactions$"#) { currency = header[1] }
        if line == "Account Statement" { currency = nil }
        guard regexFirst(line, #"^[0-9]{2} [A-Za-z]{3} [0-9]{4}\b"#) != nil else { continue }
        guard let currency, let row = regexFirst(line, "^(" + revolutEnglishDay + #") ([0-9]{2}:[0-9]{2}:[0-9]{2}) GMT (.+)$"#) else {
            throw revolutError("Buchungsabschnitt oder GMT-Datum fehlt.")
        }
        let date = try importDate(String(revolutDate(row[1]).prefix(10)) + "T" + row[2])
        var booking = try revolutModernBooking(row[3], date: date, currency: currency)
        if let ticker = booking.ticker, let position = positions[currency + ":" + ticker] {
            booking.name = position.name
            booking.isin = position.isin
        }
        transactions.append(booking)
    }
    for (code, change) in balances.sorted(by: { $0.key < $1.key }) {
        let movement = transactions.filter { $0.currency == code }.reduce(Decimal.zero) {
            $0 + (["BUY", "FEES"].contains($1.type) ? -$1.amount : $1.amount)
        }
        if change != movement {
            warnings.append("Der ausgewiesene \(code)-Kassenbestand weicht von der Summe der aufgeführten Buchungen ab.")
        }
    }
    return transactions.filter { ["BUY", "SELL"].contains($0.type) }
        + ["DIVIDENDS", "DEPOSIT", "FEES"].flatMap { type in transactions.filter { $0.type == type } }
}

private func revolutModernBooking(_ line: String, date: String, currency: String) throws -> RevolutBooking {
    let columns = revolutMoney + " " + revolutMoney + " " + revolutMoney + "$"
    let tradePattern = "^(" + revolutTicker + #") Trade - Market (\S+) "# + revolutMoney + " (Buy|Sell) " + columns
    if let row = regexFirst(line, tradePattern) {
        guard [row[3], row[6], row[8], row[10]].allSatisfy({ revolutCurrency($0) == currency }) else {
            throw revolutError("Die Währungen der Handelszeile stimmen nicht überein.")
        }
        let shares = try importNumber(row[2], locale: "en")
        let price = try revolutValue(row[4], precision: 8)
        let gross = try revolutValue(row[7])
        let fees = try [revolutValue(row[9]), revolutValue(row[11])]
        let isBuy = row[5] == "Buy"
        let totalFees = fees.reduce(0, +)
        let net = gross + (isBuy ? totalFees : -totalFees)
        guard decimalValue(shares) > 0, price > 0, gross == rounded(decimalValue(shares) * price),
              fees.allSatisfy({ $0 >= 0 }), net > 0 else {
            throw revolutError("Die Beträge der Handelszeile stimmen nicht überein.")
        }
        return RevolutBooking(type: isBuy ? "BUY" : "SELL", date: date, currency: currency, amount: net,
            shares: shares, ticker: row[1], fees: fees)
    }
    let cashPattern = "^(?:(" + revolutTicker + ") Dividend |(Cash top-up) |(Robo management fee) -)" + columns
    guard let row = regexFirst(line, cashPattern),
          [row[4], row[6], row[8]].allSatisfy({ revolutCurrency($0) == currency }),
          try revolutValue(row[7]) == 0, try revolutValue(row[9]) == 0 else {
        throw revolutError("Unbekannte Kontobuchung oder unbelegte Gebühren.")
    }
    let amount = try revolutValue(row[5])
    guard amount > 0 else { throw revolutError("Der Betrag der Kontobuchung ist nicht positiv.") }
    let type = !row[1].isEmpty ? "DIVIDENDS" : !row[2].isEmpty ? "DEPOSIT" : "FEES"
    return RevolutBooking(type: type, date: date, currency: currency, amount: amount,
        ticker: row[1].isEmpty ? nil : row[1], note: row[3].isEmpty ? nil : row[3])
}

private func revolutCurrency(_ symbol: String) -> String { symbol == "€" ? "EUR" : "USD" }

private func revolutValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

private func revolutDate(_ date: String) throws -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "dd MMM yyyy"
    formatter.isLenient = false
    guard let value = formatter.date(from: date), formatter.string(from: value) == date else {
        throw revolutError("Ungültiges Belegdatum.")
    }
    formatter.dateFormat = "yyyy-MM-dd"
    return try importDate(formatter.string(from: value))
}

private func revolutError(_ message: String) -> PortfolioIOError { .invalid("\(revolutSource): \(message)") }
