import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: QuestradeGroupPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let questradeSource = "Questrade, Inc."
private let questradeConfirmationHeading = "TRADE CONFIRMATION REPORT"
private let questradeNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let questradeMoney = #"(?:\("# + questradeNumber + #"\)|"# + questradeNumber + ")"
private let questradeTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let questradeMonthDate = #"[0-9]{2}-[0-9]{2}-[0-9]{4}"#
private let questradeShortDate = #"[0-9]{2}-[0-9]{2}-[0-9]{2}"#
private let questradeWrappedName = #"^[A-Z][A-Z0-9 .,'&|/-]+[ |]PORTFOLIO(?: ETF)?$"#
private let questradeStatementDatePair = "^(" + questradeMonthDate + ") (" + questradeMonthDate + ") (.+)$"
private let questradeConfirmationDatePair = "^(" + questradeShortDate + ") (" + questradeShortDate + ") "

private struct QuestradeBooking {
    let type: String
    let date: String
    let amount: Decimal
    let currency: String
    var shares: Decimal = 0
    var ticker: String? = nil
    var name: String? = nil
    var fees: [Decimal] = []
    var note: String? = nil
}

func isQuestradeDocument(_ raw: String) -> Bool {
    raw.contains(questradeSource) && (raw.contains("04. ACTIVITY DETAILS") || raw.contains(questradeConfirmationHeading))
}

func parseQuestradePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isQuestradeDocument(raw) else { throw questradeError("Absender oder Belegtyp fehlt.") }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
        let isConfirmation = lines.contains(questradeConfirmationHeading)
        guard !isConfirmation || !lines.contains("04. ACTIVITY DETAILS") else {
            throw questradeError("Der Beleg enthält verschiedene Berichtstypen.")
        }
        let bookings = try isConfirmation ? questradeConfirmations(lines) : questradeStatement(lines)
        guard !bookings.isEmpty else { throw questradeError("Der Beleg enthält keine unterstützten Buchungen.") }
        var preview = ImportPreview(source: questradeSource)
        for booking in bookings {
            try Task.checkCancellation()
            var securityID: String?
            if let ticker = booking.ticker {
                let security = try importSecurity(&preview, context, name: booking.name, ticker: ticker, currency: booking.currency)
                guard security.ticker == ticker, security.currency == booking.currency else {
                    throw questradeError("Ticker oder Währung widerspricht dem vorhandenen Wertpapier.")
                }
                securityID = security.id
            }
            let fees = booking.fees.filter { $0 > 0 }.map {
                TransactionUnit(type: "FEE", amount: decimalString($0), currency: booking.currency)
            }
            try appendImportTransaction(&preview, context, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: booking.currency, shares: decimalString(booking.shares),
                securityID: securityID, units: fees, note: booking.note)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: questradeSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func questradeError(_ message: String) -> PortfolioIOError { .invalid("Questrade: " + message) }

private func questradeValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

private func questradeDate(_ raw: String, short: Bool = false, separator: Character = "-") throws -> String {
    let parts = raw.split(separator: separator)
    guard parts.count == 3 else { throw questradeError("Ungültiges Buchungsdatum.") }
    let year = parts[2].count == 2 ? "20" + parts[2] : String(parts[2])
    return try importDate(short ? "\(year)-\(parts[1])-\(parts[0])" : "\(year)-\(parts[0])-\(parts[1])")
}

private func questradeTradeValues(shares: String, price: String, gross: Decimal, net: Decimal,
    fees: [Decimal], buy: Bool) throws -> Decimal {
    let quantity = try questradeValue(shares, precision: 8)
    let unitPrice = try questradeValue(price, precision: 8)
    let digits = price.split(separator: ".").dropFirst().first?.count ?? 0
    let tolerance = quantity / (2 * pow(Decimal(10), digits)) + Decimal(5) / 1000
    let feeTotal = fees.reduce(0, +)
    guard quantity > 0, unitPrice > 0, gross > 0, net > 0,
          abs(quantity * unitPrice - gross) <= tolerance,
          buy ? net == gross + feeTotal : net == gross - feeTotal else {
        throw questradeError("Stückzahl, Kurs, Brutto, Gebühren und Netto stimmen nicht überein.")
    }
    return quantity
}

private func questradeStatement(_ lines: [String]) throws -> [QuestradeBooking] {
    let accounts = Set(lines.compactMap { regexFirst($0, #"Account #: ([0-9]+)(?: |$)"#)?[1] })
    let table = "Trans Date.¹ Settle Date.¹ Activity type Symbol Description"
    let headers = lines.indices.filter { lines[$0] == table }
    guard accounts.count == 1, lines.contains("ACCOUNT STATEMENT"), headers.count == 1, let header = headers.first,
          header >= 2, lines[header - 2] == "CAD USD",
          lines[header - 1] == "Qty¹ Price Gross.¹ Com.¹ Net¹ Price Gross.¹ Com.¹ Net¹",
          header + 1 < lines.count, lines[header + 1].hasPrefix("Opening balance "),
          let closing = lines.indices.dropFirst(header + 2).first(where: { lines[$0].hasPrefix("Closing balance ") }) else {
        throw questradeError("Konto oder Währungsspalten des Monatsauszugs sind nicht eindeutig.")
    }
    let range = (header + 2)..<closing
    let rowStarts = lines.indices.filter { regexFirst(lines[$0], questradeStatementDatePair) != nil }
    guard let first = rowStarts.first, rowStarts.allSatisfy(range.contains),
          lines[range.lowerBound..<first].allSatisfy({ regexFirst($0, questradeWrappedName) != nil }) else {
        throw questradeError("Der Auszug enthält Buchungen außerhalb der belegten Transaktionstabelle.")
    }
    let ends = Array(rowStarts.dropFirst()) + [closing]
    let rows = try zip(rowStarts, ends).map { start, end in
        var details = Array(lines[start..<end])
        if end != closing, details.count > 1, let description = details.last,
           regexFirst(description, questradeWrappedName) != nil {
            details.removeLast()
        }
        return try questradeStatementRow(details)
    }
    return rows.filter { $0.type == "BUY" } + rows.filter { $0.type == "DIVIDENDS" } + rows.filter { $0.type == "DEPOSIT" }
}

private func questradeStatementRow(_ lines: [String]) throws -> QuestradeBooking {
    guard let dates = regexFirst(lines[0], questradeStatementDatePair) else {
        throw questradeError("Buchungs- und Valutadatum fehlen.")
    }
    let date = try questradeDate(dates[1])
    let settle = try questradeDate(dates[2])
    guard date <= settle else { throw questradeError("Die Valuta liegt vor dem Buchungstag.") }
    let value = "(" + questradeNumber + ")"
    let signed = "(" + questradeMoney + ")"
    let cadCash = " - - - - " + value + " - - - -$"
    if lines.count == 1, let contribution = regexFirst(dates[3], #"^Contribution CONT [0-9]+"# + cadCash) {
        let amount = try questradeValue(contribution[1])
        guard amount > 0 else { throw questradeError("Die Einzahlung muss positiv sein.") }
        return QuestradeBooking(type: "DEPOSIT", date: date, amount: amount, currency: "CAD")
    }
    let dividend = #"^\."# + "(" + questradeTicker + #") UNITS?[ |]DIST ON "# + value
        + #" SHS[ |](REC [0-9]{2}/[0-9]{2}/[0-9]{2})( PAY)?"# + cadCash
    if let distribution = regexFirst(dates[3], dividend), lines.count == 2,
       let payment = regexFirst(lines[1], #"^(?:PAY )?([0-9]{2}/[0-9]{2}/[0-9]{2})$"#) {
        let shares = try questradeValue(distribution[2], precision: 8)
        let record = try questradeDate(String(distribution[3].dropFirst(4)), separator: "/")
        let paid = try questradeDate(payment[1], separator: "/")
        let amount = try questradeValue(distribution[5])
        guard record <= date, paid == date, shares > 0, amount > 0 else {
            throw questradeError("Ausschüttungsdatum, Stückzahl oder Betrag ist nicht plausibel.")
        }
        return QuestradeBooking(type: "DIVIDENDS", date: date, amount: amount, currency: "CAD", shares: shares,
            ticker: distribution[1], note: distribution[3])
    }
    let trade = #"^Buy \."# + "(" + questradeTicker + #") (.+?)WE ACTED AS AGENT(\|AVG PRICE - ASK)? "#
        + value + " " + value + " " + signed + " (" + questradeMoney + "|-) " + signed + " - - - -$"
    let hasPriceNote = Array(lines.dropFirst()) == ["US FOR DETAILS"]
    let details = hasPriceNote ? dates[3] : ([dates[3]] + lines.dropFirst()).joined(separator: " ")
    guard let row = regexFirst(details, trade) else {
        throw questradeError("Buchungstyp oder CAD-/USD-Betragsspalten sind nicht eindeutig.")
    }
    let name: String?
    if row[2] == "UNITS|" && !row[3].isEmpty && hasPriceNote {
        name = nil
    } else if row[3].isEmpty, !hasPriceNote, let security = regexFirst(row[2], #"^(.+?)[ |]PORTFOLIO[ |]+(?:ETF )?UNITS?[ |]+$"#) {
        name = security[1]
    } else {
        throw questradeError("Wertpapierbezeichnung fehlt oder ist nicht eindeutig.")
    }
    let gross = try questradeValue(row[6])
    let fee = row[7] == "-" ? 0 : try questradeValue(row[7])
    let net = try questradeValue(row[8])
    guard gross < 0, net < 0, fee <= 0 else { throw questradeError("Vorzeichen des Kaufbetrags oder der Gebühr ist ungültig.") }
    let shares = try questradeTradeValues(shares: row[4], price: row[5], gross: -gross, net: -net, fees: [-fee], buy: true)
    return QuestradeBooking(type: "BUY", date: date, amount: -net, currency: "CAD", shares: shares,
        ticker: row[1], name: name, fees: [-fee])
}

private func questradeConfirmations(_ lines: [String]) throws -> [QuestradeBooking] {
    let starts = lines.indices.filter { lines[$0] == questradeConfirmationHeading }
    let ends = Array(starts.dropFirst()) + [lines.count]
    var result: [QuestradeBooking] = []
    var account: String?
    var currency: String?
    var references = Set<String>()
    for (start, end) in zip(starts, ends) {
        try Task.checkCancellation()
        let page = Array(lines[(start + 1)..<end])
        let headers = page.indices.filter { page[$0].contains("Net amount (") }
        let dated = page.indices.filter { regexFirst(page[$0], questradeConfirmationDatePair) != nil }
        let totals = page.indices.filter { page[$0].hasPrefix("Totals ") }
        if headers.isEmpty && dated.isEmpty && totals.isEmpty { continue }
        guard let accountLine = page.first, let owner = regexFirst(accountLine,
            #"^Account #: ([0-9]+) Dealer: Questrade, Inc\. Type: [A-Z0-9 ]+$"#),
              headers.count == 1, let header = headers.first,
              let code = regexFirst(page[header], #"Net amount \((CAD|USD)\)$"#)?[1],
              account == nil || account == owner[1], currency == nil || currency == code else {
            throw questradeError("Bestätigungen benötigen ein eindeutiges Konto und eine gemeinsame Währung.")
        }
        account = owner[1]
        currency = code
        guard let first = dated.first, totals.count == 1, let total = totals.first,
              header + 1 < page.count, first == header + (page[header + 1] == "(\(code))" ? 2 : 1),
              dated.allSatisfy({ $0 < total }),
              page.count == total + 2, page[total + 1].hasPrefix("Report generated on ") else {
            throw questradeError("Bestätigungstabelle oder Abschlusswerte fehlen.")
        }
        let codes = Set(page[0..<first].flatMap { regexMatches($0, #"\(([A-Z]{3})\)"#).map { $0[1] } })
        guard codes == [code] else { throw questradeError("Betragsspalten weisen unterschiedliche Währungen auf.") }
        let fields = Array(repeating: "(" + questradeMoney + ")", count: 5).joined(separator: " ")
        let tradePattern = questradeConfirmationDatePair + "([A-Z0-9]+) (Buy|Sell) (" + questradeNumber
            + #") \.?("# + questradeTicker + ") [A-Z] [A-Z]+ (" + questradeNumber + ") " + fields + "$"
        var sums = Array(repeating: Decimal(0), count: 5)
        let rowEnds = Array(dated.dropFirst()) + [total]
        for (index, next) in zip(dated, rowEnds) {
            guard next == index + 2, let row = regexFirst(page[index], tradePattern),
                  let description = regexFirst(page[index + 1], #"^Description (.+?)(?:, AVG PRICE - ASK.*)?$"#),
                  references.insert(row[3]).inserted else {
                throw questradeError("Bestätigte Buchung, Wertpapiername oder Handelsnummer ist nicht eindeutig.")
            }
            let date = try questradeDate(row[1], short: true)
            let settle = try questradeDate(row[2], short: true)
            let amounts = try row[8...12].map { try questradeValue($0) }
            let buy = row[4] == "Buy"
            let direction: Decimal = buy ? -1 : 1
            let fees = [abs(amounts[1]), abs(amounts[2])]
            guard date <= settle, amounts[3] == 0 else {
                throw questradeError("Valuta oder Zinsbetrag der Bestätigung wird nicht unterstützt.")
            }
            let gross = direction * amounts[0]
            let net = direction * amounts[4]
            let shares = try questradeTradeValues(shares: row[5], price: row[7], gross: gross, net: net,
                fees: fees, buy: buy)
            sums = zip(sums, amounts).map(+)
            result.append(QuestradeBooking(type: buy ? "BUY" : "SELL", date: date, amount: net, currency: code,
                shares: shares, ticker: row[6], name: description[1], fees: fees, note: "Trade #: " + row[3]))
        }
        guard let printed = regexFirst(page[total], "^Totals " + fields + "$"),
              try printed.dropFirst().map({ try questradeValue($0) }) == sums else {
            throw questradeError("Die Bestätigungssummen stimmen nicht mit den Buchungen überein.")
        }
    }
    return result
}
