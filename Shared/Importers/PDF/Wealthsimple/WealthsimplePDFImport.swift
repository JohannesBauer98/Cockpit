import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on WealthsimpleInvestmentsIncPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let wealthIssuer = #"^Wealthsimple Inc\..* Canada Conversion rate \$[0-9.]+ USD = \$[0-9.]+ (CAD)$"#
private let wealthTitle = "Portfolio Performance Report — TFSA"
private let wealthDay = #"([A-Za-z]{3,4}) ([0-9]{2})"#
private let wealthNumber = #"[0-9][0-9,.]*"#
private let wealthTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#
private let wealthColumns = #"[–-] [–-]"#

func isWealthsimpleDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192))
    return head.contains(wealthTitle) && regexFirst(head, wealthIssuer, options: .anchorsMatchLines) != nil
}

func parseWealthsimplePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Wealthsimple Investments Inc.")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let years = Set(lines.compactMap { regexFirst($0, #"([0-9]{4}) Performance Report(?: |$)"#)?[1] })
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), years.count == 1, let year = years.first,
            lines.filter({ $0.hasPrefix(wealthTitle) }).count == 1,
            lines.contains(where: { regexFirst($0, wealthIssuer) != nil })
        else {
            throw wealthError("Reportjahr, TFSA-Konto oder Absender ist nicht eindeutig.")
        }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "CAD" else {
            throw wealthError("Wähle ein CAD-Konto für den Performance Report.")
        }
        let report = try readWealthsimple(lines, year: year)
        try report.append(to: &result, context: context)
        guard !result.transactions.isEmpty else { throw wealthError("Keine unterstützten Buchungen gefunden.") }
    } catch {
        result.transactions = []
        result.securities = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct WealthsimpleReport {
    struct Cash {
        let type: String
        let date: String
        let amount: String
    }

    struct SecurityRow {
        let date: String
        let ticker: String
        let name: String
        let shares: String
        let amount: String
        let type: String
        var taxKey: String { date + "/" + ticker }
    }

    var cash: [Cash] = []
    var trades: [SecurityRow] = []
    var dividends: [SecurityRow] = []
    var taxes: [String: String] = [:]
    var grossFees: [(date: String, amount: Decimal)] = []
    var discounts: [String: Decimal] = [:]
    var salesTaxes: [String: Decimal] = [:]

    func append(to result: inout ImportPreview, context: ImportContext) throws {
        let feeDates = Set(grossFees.map(\.date))
        guard feeDates.count == grossFees.count,
            Set(discounts.keys).isSubset(of: feeDates),
            Set(salesTaxes.keys).isSubset(of: feeDates)
        else {
            throw wealthError("Gebühr, Rabatt oder Steuer ist nicht eindeutig demselben Tag zugeordnet.")
        }
        let dividendKeys = Set(dividends.map(\.taxKey))
        guard Set(taxes.keys).isSubset(of: dividendKeys), taxes.keys.allSatisfy({ key in
            dividends.filter { $0.taxKey == key }.count == 1
        }) else {
            throw wealthError("Quellensteuer ist nicht eindeutig einer Ausschüttung zugeordnet.")
        }
        for row in cash {
            try appendImportTransaction(
                &result, context, type: row.type, date: row.date, amount: row.amount, currency: "CAD")
        }
        for row in trades + dividends {
            let security = try importSecurity(
                &result, context, name: row.name, ticker: row.ticker, currency: "CAD")
            guard security.currency == "CAD", security.ticker == row.ticker else {
                throw wealthError("Vorhandenes Wertpapier hat eine andere Währung oder ein anderes Ticker-Symbol.")
            }
            let units = taxes[row.taxKey].flatMap { amount in
                row.type == "DIVIDENDS" ? [TransactionUnit(type: "TAX", amount: amount, currency: "CAD")] : nil
            } ?? []
            try appendImportTransaction(
                &result, context, type: row.type, date: row.date, amount: row.amount,
                currency: "CAD", shares: row.shares, securityID: security.id, units: units)
        }
        for row in grossFees {
            let fee = row.amount + (salesTaxes[row.date] ?? 0) - (discounts[row.date] ?? 0)
            guard fee > 0 else { throw wealthError("Verrechnete Verwaltungsgebühr muss positiv sein.") }
            try appendImportTransaction(
                &result, context, type: "FEES", date: row.date, amount: decimalString(fee), currency: "CAD",
                note: "Management fee to Wealthsimple")
        }
    }
}

private enum WealthsimpleSection: Int {
    case cash, trades, dividends, taxes, fees
}

private func readWealthsimple(_ lines: [String], year: String) throws -> WealthsimpleReport {
    var report = WealthsimpleReport()
    var current: WealthsimpleSection?
    var sections: [WealthsimpleSection] = []
    var totaled: Set<WealthsimpleSection> = []
    var cursor = 0
    while cursor < lines.count {
        try Task.checkCancellation()
        let line = lines[cursor]
        let next = cursor + 1 < lines.count ? lines[cursor + 1] : nil
        cursor += 1
        if let section = wealthSection(line) {
            guard section.rawValue == sections.count else {
                throw wealthError("Reihenfolge der Buchungsabschnitte ist mehrdeutig.")
            }
            sections.append(section)
            current = section
            continue
        }
        if line.hasPrefix("Total - ") {
            if let current {
                try validateWealthTotal(line, section: current, report: report)
                totaled.insert(current)
            }
            current = nil
            continue
        }
        guard let row = regexFirst(line, "^\(wealthDay) (.+)$") else {
            if current != nil,
                (line.contains("$") && !line.hasPrefix("Wealthsimple Inc."))
                    || regexFirst(line, #"^(?:(?:convert to )?CAD @|@ |[0-9]+\.[0-9]+\)?$)"#) != nil
            {
                throw wealthError("Betrags- oder Wechselkurszeile ohne eindeutig zugehörige Buchung.")
            }
            continue
        }
        let date = try wealthDate(month: row[1], day: row[2], year: year)
        let details = row[3]
        switch current {
        case .cash:
            try readWealthCash(details, date: date, year: year, report: &report)
        case .trades:
            try readWealthTrade(details, date: date, year: year, report: &report)
        case .dividends:
            let (dividend, usedNext) = try readWealthDividend(details, next: next, date: date)
            report.dividends.append(dividend)
            if usedNext { cursor += 1 }
        case .taxes:
            let (key, amount, usedNext) = try readWealthTax(details, next: next, date: date)
            guard report.taxes.updateValue(amount, forKey: key) == nil else {
                throw wealthError("Mehrere Quellensteuerzeilen für denselben Ticker und Tag.")
            }
            if usedNext { cursor += 1 }
        case .fees:
            try readWealthFee(details, date: date, report: &report)
        case nil:
            throw wealthError("Eine datierte Buchung liegt außerhalb der bekannten Abschnitte.")
        }
    }
    guard sections.count == 5, totaled == [.cash, .dividends, .taxes, .fees] else {
        throw wealthError("Der Report enthält nicht alle geprüften Buchungsabschnitte und Summen.")
    }
    return report
}


private func validateWealthTotal(
    _ line: String, section: WealthsimpleSection, report: WealthsimpleReport
) throws {
    let label: String
    let expected: Decimal
    switch section {
    case .cash:
        label = "Contributions and Deposits"
        expected = report.cash.reduce(0) { partial, row in
            partial + (row.type == "DEPOSIT" ? 1 : -1) * decimalValue(row.amount)
        }
    case .dividends:
        label = "Canadian and Foreign Dividends"
        expected = report.dividends.reduce(0) { $0 + decimalValue($1.amount) }
    case .taxes:
        label = "Tax"
        expected = report.taxes.values.reduce(0) { $0 - decimalValue($1) }
    case .fees:
        label = "Management Fees(?: [0-9]+)?"
        expected = report.grossFees.reduce(0) { partial, row in
            partial - row.amount - (report.salesTaxes[row.date] ?? 0) + (report.discounts[row.date] ?? 0)
        }
    case .trades:
        throw wealthError("Unerwartete Summenzeile im Handelsabschnitt.")
    }
    let pattern = "^Total - \(label) (-?)\\$(\(wealthNumber))$"
    guard let total = regexFirst(line, pattern),
        try wealthValue(total[2]) * (total[1] == "-" ? -1 : 1) == expected
    else {
        throw wealthError("Gedruckte Summe stimmt nicht mit den Buchungszeilen überein.")
    }
}

private func wealthSection(_ line: String) -> WealthsimpleSection? {
    switch line {
    case "Contributions and Deposits": .cash
    case "Trades": .trades
    case "Canadian and Foreign Dividends": .dividends
    case "Tax": .taxes
    case let fee where regexFirst(fee, #"^Management Fees(?: [0-9]+)?$"#) != nil: .fees
    default: nil
    }
}

private func readWealthCash(
    _ text: String, date: String, year: String, report: inout WealthsimpleReport
) throws {
    let pattern = "^(?:settled \(wealthDay) )?Electronic Funds Transfer (In|Out): \\$?(\(wealthNumber)) CAD "
        + "\(wealthColumns) (-?)\\$(\(wealthNumber))$"
    guard let row = regexFirst(text, pattern) else { throw wealthError("Unbekannte Zahlung im Ein-/Auszahlungsabschnitt.") }
    if !row[1].isEmpty { _ = try wealthDate(month: row[1], day: row[2], year: year) }
    let amount = try wealthValue(row[4])
    let outgoing = row[3] == "Out"
    guard amount > 0, try wealthValue(row[6]) == amount, (row[5] == "-") == outgoing else {
        throw wealthError("Auszahlungsrichtung oder gedruckte Zahlungsbeträge stimmen nicht überein.")
    }
    report.cash.append(.init(type: outgoing ? "REMOVAL" : "DEPOSIT", date: date, amount: decimalString(amount)))
}

private func readWealthTrade(
    _ text: String, date: String, year: String, report: inout WealthsimpleReport
) throws {
    let pattern = "^settled \(wealthDay) (Bought|Sold) (\(wealthNumber)) of (\(wealthTicker)) [-–] "
        + "(.+?) for (\(wealthNumber)) CAD (-?)(\(wealthNumber)) \\$(\(wealthNumber)) (-?)\\$(\(wealthNumber))$"
    guard let row = regexFirst(text, pattern) else { throw wealthError("Unbekannte oder unvollständige Handelszeile.") }
    _ = try wealthDate(month: row[1], day: row[2], year: year)
    let shares = try wealthValue(row[4], precision: 8)
    let amount = try wealthValue(row[7])
    let sale = row[3] == "Sold"
    guard shares > 0, amount > 0, (row[8] == "-") == sale, (row[11] == "-") == sale,
        try wealthValue(row[9], precision: 8) == shares, try wealthValue(row[12]) == amount,
        try wealthValue(row[10], precision: 8) > 0
    else {
        throw wealthError("Stückzahl, Betrag oder Richtung der Handelszeile ist widersprüchlich.")
    }
    report.trades.append(.init(
        date: date, ticker: row[5], name: row[6], shares: decimalString(shares),
        amount: decimalString(amount), type: sale ? "SELL" : "BUY"))
}

private func readWealthDividend(
    _ text: String, next: String?, date: String
) throws -> (WealthsimpleReport.SecurityRow, Bool) {
    let prefix = "^(\(wealthTicker)) *[-–] *(.+?): [0-9]{2}-[A-Z]{3}-[0-9]{2} \\(record date\\) (\(wealthNumber)) shares"
    guard let row = regexFirst(text, prefix + "(.*)$") else {
        if text.contains("(record date)") {
            throw wealthError("Ticker-Symbol fehlt oder ist bei einer Ausschüttung nicht eindeutig.")
        }
        throw wealthError("Unbekannte oder unvollständige Ausschüttung.")
    }
    let shares = try wealthValue(row[3], precision: 8)
    guard shares > 0 else { throw wealthError("Ausschüttung hat keine positive Stückzahl.") }
    let amount: Decimal
    var usedNext = false
    if let local = regexFirst(row[4], "^ \(wealthColumns) \\$(\(wealthNumber))$") {
        amount = try wealthValue(local[1])
    } else {
        let pattern = "^, gross (\(wealthNumber)) USD, ?(.*?) *\(wealthColumns) \\$(\(wealthNumber))$"
        guard let foreign = regexFirst(row[4], pattern) else {
            throw wealthError("Fremdwährungsausschüttung ist unvollständig.")
        }
        let rates = try wealthRate(foreign[2], next: next)
        amount = try wealthValue(foreign[3])
        try validateWealthFX(usd: foreign[1], cad: amount, rate: rates.rate)
        usedNext = rates.usedNext
    }
    guard amount > 0 else { throw wealthError("Ausschüttungsbetrag muss positiv sein.") }
    return (.init(date: date, ticker: row[1], name: row[2], shares: decimalString(shares),
                  amount: decimalString(amount), type: "DIVIDENDS"), usedNext)
}

private func readWealthTax(_ text: String, next: String?, date: String) throws -> (String, String, Bool) {
    let pattern = "^(\(wealthTicker)) *[-–] *.+?: Non-resident tax withheld at source "
        + "\\((\(wealthNumber)) USD, (.*?) *[–-] \\$1[.]00 -\\$(\(wealthNumber))$"
    guard let row = regexFirst(text, pattern) else { throw wealthError("Unbekannte Quellensteuerzeile.") }
    let rates = try wealthRate(row[3], next: next)
    let amount = try wealthValue(row[4])
    try validateWealthFX(usd: row[2], cad: amount, rate: rates.rate)
    return (date + "/" + row[1], decimalString(amount), rates.usedNext)
}

private func wealthRate(_ printed: String, next: String?) throws -> (rate: Decimal, usedNext: Bool) {
    if let inline = regexFirst(printed, #"^convert to CAD @ ([0-9]+\.[0-9]+)\)?$"#) {
        return (try wealthValue(inline[1], precision: 8), false)
    }
    guard let next,
        let continuation = regexFirst(next, #"^(?:(?:convert to )?CAD @ |@ )?([0-9]+\.[0-9]+)\)?$"#),
        ["", "convert to", "convert to CAD", "convert to CAD @"].contains(printed)
    else {
        throw wealthError("USD-Angabe ohne eindeutigen CAD-Umrechnungskurs.")
    }
    return (try wealthValue(continuation[1], precision: 8), true)
}

private func validateWealthFX(usd: String, cad: Decimal, rate: Decimal) throws {
    let foreign = try wealthValue(usd)
    guard foreign > 0, cad > 0, rate > 0,
        abs(rounded(foreign * rate) - cad) <= Decimal(string: "0.01")!
    else {
        throw wealthError("Gedruckte USD-/CAD-Beträge widersprechen dem Wechselkurs.")
    }
}

private func readWealthFee(_ text: String, date: String, report: inout WealthsimpleReport) throws {
    let pattern = "^(Gross management fee to Wealthsimple|Promotions and discounts applied to Wealthsimple fee|"
        + "Sales tax on management fee to Wealthsimple) \(wealthColumns) (-?)\\$(\(wealthNumber))$"
    guard let row = regexFirst(text, pattern) else { throw wealthError("Unbekannte Verwaltungsgebührenzeile.") }
    let amount = try wealthValue(row[3])
    guard amount > 0, (row[2] == "-") == !row[1].hasPrefix("Promotions") else {
        throw wealthError("Verwaltungsgebühr oder Rabatt hat ein widersprüchliches Vorzeichen.")
    }
    if row[1].hasPrefix("Gross") {
        report.grossFees.append((date, amount))
    } else if row[1].hasPrefix("Promotions") {
        guard report.discounts.updateValue(amount, forKey: date) == nil else { throw wealthError("Mehrfacher Gebührenrabatt.") }
    } else {
        guard report.salesTaxes.updateValue(amount, forKey: date) == nil else { throw wealthError("Mehrfache Gebührensteuer.") }
    }
}

private func wealthDate(month: String, day: String, year: String) throws -> String {
    let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    guard let index = names.firstIndex(of: String(month.prefix(3))) else {
        throw wealthError("Monat im Buchungsdatum ist unbekannt.")
    }
    return try importDate(year + "-" + String(format: "%02d", index + 1) + "-" + day)
}

private func wealthValue(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "en", precision: precision))
}

private func wealthError(_ message: String) -> PortfolioIOError {
    .invalid("Wealthsimple: " + message)
}
