import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Individual statements based on AlpianPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let alpianSource = "Alpian SA"
private let alpianIssuer = #"^\h*Alpian (?:SA|Bank)\h*$"#
private let alpianDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let alpianISODate = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#
private let alpianISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let alpianNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let alpianMoney = "([A-Z]{3}) (?:- *)?(" + alpianNumber + ")"

private struct AlpianBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    var shares = "0"
    var securityID: String? = nil
    var units: [TransactionUnit] = []
    var note: String? = nil
    var exDate: String? = nil
}

func isAlpianDocument(_ raw: String) -> Bool {
    regexFirst(raw, alpianIssuer, options: .anchorsMatchLines) != nil
}

func parseAlpianPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isAlpianDocument(raw) else { throw alpianError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
        if lines.contains("Portfolio statement") {
            throw alpianError("Die Portfolioübersicht erfordert separate Handels-, Dividenden-, Steuer- oder Gebührenbelege.")
        }
        let headings = lines.filter {
            regexFirst($0, #"^(?:Contract Note (?:Buy|Sell) - |Payment dividend advice$|Managed by Alpian fee advice\b|Account statement - )"#) != nil
        }
        guard headings.count == 1, let heading = headings.first else {
            throw alpianError("Belegtyp fehlt oder Buchungsgruppen sind nicht eindeutig getrennt.")
        }
        var preview = ImportPreview(source: alpianSource)
        let bookings: [AlpianBooking]
        if heading.hasPrefix("Contract Note ") {
            bookings = [try alpianTrade(lines, heading: heading, context: context, preview: &preview)]
        } else if heading == "Payment dividend advice" {
            bookings = [try alpianDividend(lines, context: context, preview: &preview)]
        } else if heading.hasPrefix("Managed by Alpian fee advice") {
            bookings = [try alpianFee(lines)]
        } else {
            bookings = try alpianAccountStatement(lines, heading: heading)
        }
        guard !bookings.isEmpty else { throw alpianError("Der Beleg enthält keine unterstützten Buchungen.") }
        let multiple = Set(bookings.map(\.currency)).count > 1
        var usedAccounts: [String: String] = [:]
        for booking in bookings {
            try Task.checkCancellation()
            guard booking.amount > 0 else { throw alpianError("Buchungsbetrag muss positiv sein.") }
            var destination = context
            if context.accountCurrency != booking.currency && (context.accountCurrency != nil || multiple) {
                guard let account = context.currencyAccountIds[booking.currency], !account.isEmpty,
                      context.accountCurrency == nil || account != context.accountId else {
                    throw alpianError("Eindeutiges Zielkonto für \(booking.currency) fehlt.")
                }
                destination.accountId = account
                destination.accountCurrency = booking.currency
            }
            guard usedAccounts[destination.accountId] == nil || usedAccounts[destination.accountId] == booking.currency else {
                throw alpianError("Mehrere Währungen sind demselben Zielkonto zugeordnet.")
            }
            usedAccounts[destination.accountId] = booking.currency
            try appendImportTransaction(&preview, destination, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: booking.currency, shares: booking.shares,
                securityID: booking.securityID, units: booking.units, note: booking.note)
            if let exDate = booking.exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
        }
        return preview
    } catch {
        var preview = ImportPreview(source: alpianSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func alpianError(_ message: String) -> PortfolioIOError { .invalid("Alpian: " + message) }

private func alpianValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private func alpianOptional(_ lines: [String], _ pattern: String, label: String) throws -> [String]? {
    let matches = lines.compactMap { regexFirst($0, pattern) }
    guard matches.count <= 1 else { throw alpianError(label + " ist nicht eindeutig.") }
    return matches.first
}

private func alpianRequired(_ lines: [String], _ pattern: String, label: String) throws -> [String] {
    guard let row = try alpianOptional(lines, pattern, label: label) else { throw alpianError(label + " fehlt.") }
    return row
}

private func alpianTax(_ lines: [String]) throws -> [(currency: String, amount: Decimal)] {
    try ["Stamp tax duty", "Withh?olding tax"].compactMap { label in
        guard let row = try alpianOptional(lines, "^" + label + ": " + alpianMoney + "$", label: "Steuer")
        else { return nil }
        return (row[1], try alpianValue(row[2]))
    }
}

private func alpianSecurity(
    name: String, isin: String, currency: String, settlement: String,
    context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name.trimmingCharacters(in: .whitespaces),
        isin: isin, currency: currency)
    guard security.isin == isin, security.currency == currency || security.currency == settlement else {
        throw alpianError("ISIN oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    return security
}

private func alpianTrade(
    _ lines: [String], heading: String, context: ImportContext, preview: inout ImportPreview
) throws -> AlpianBooking {
    guard let reference = regexFirst(heading, #"^Contract Note (Buy|Sell) - ([A-Za-z0-9_]+)$"#) else {
        throw alpianError("Handelsart oder Auftragsnummer fehlt.")
    }
    let buy = reference[1] == "Buy"
    let name = try alpianRequired(lines, "^Security name: (.+)$", label: "Wertpapiername")[1]
    let isin = try alpianRequired(lines, "^ISIN: (" + alpianISIN + ")$", label: "ISIN")[1]
    let titleCurrency = try alpianRequired(lines, "^Currency: ([A-Z]{3})$", label: "Handelswährung")[1]
    let shares = try alpianValue(alpianRequired(lines, "^Quantity: (" + alpianNumber + ")$", label: "Stückzahl")[1],
        precision: 8)
    let day = try importDate(alpianRequired(lines, "^Trade date: (" + alpianDay + ")$", label: "Handelstag")[1])
    let execution = try alpianOptional(lines, "^Time of execution: (" + alpianISODate + ")-([0-9]{2}:[0-9]{2}:[0-9]{2})$",
        label: "Ausführungszeit")
    let date: String
    if let execution {
        guard execution[1] == String(day.prefix(10)) else { throw alpianError("Ausführungsdatum widerspricht dem Handelstag.") }
        date = try importDate(execution[1] + "T" + execution[2])
    } else {
        guard !lines.contains(where: { $0.hasPrefix("Time of execution:") }) else {
            throw alpianError("Ausführungszeit ist nicht eindeutig.")
        }
        date = day
    }

    let payment = try alpianRequired(lines, "^Total net amount (debited|credited): " + alpianMoney + "$",
        label: "Abrechnungsbetrag")
    let net = try alpianRequired(lines, "^(?:Total net amount paid|Net amount): " + alpianMoney + "$",
        label: "Nettobetrag in Handelswährung")
    let unitPrice = try alpianRequired(lines, "^Unit gross price: " + alpianMoney + "$", label: "Bruttopreis")
    let currency = payment[2]
    let amount = try alpianValue(payment[3])
    let titleNet = try alpianValue(net[2])
    let charges = try alpianTax(lines)
    guard shares > 0, amount > 0, titleNet > 0, buy == (payment[1] == "debited"),
          net[1] == titleCurrency, unitPrice[1] == titleCurrency,
          charges.allSatisfy({ $0.currency == titleCurrency }) else {
        throw alpianError("Handelsart, Betrag oder Währung ist widersprüchlich.")
    }
    let titleTax = charges.reduce(Decimal.zero) { $0 + $1.amount }
    let titleGross = titleNet + (buy ? -titleTax : titleTax)
    let printedGross = try alpianValue(unitPrice[2], precision: 12) * shares
    guard titleGross > 0, rounded(printedGross) == titleGross else {
        throw alpianError("Bruttopreis, Steuern und Handelsnetto stimmen nicht überein.")
    }

    let security = try alpianSecurity(name: name, isin: isin, currency: titleCurrency, settlement: currency,
        context: context, preview: &preview)
    var units: [TransactionUnit] = []
    if currency == titleCurrency {
        guard titleNet == amount else { throw alpianError("Nettobeträge stimmen nicht überein.") }
        units = charges.map { TransactionUnit(type: "TAX", amount: decimalString($0.amount), currency: currency) }
    } else {
        let titlePerSettlement = rounded(titleNet / amount, scale: 10)
        guard titlePerSettlement > 0 else { throw alpianError("Der abgeleitete Wechselkurs ist zu klein.") }
        let settlementPerTitle = rounded(1 / titlePerSettlement, scale: 10)
        let converted = charges.map { rounded($0.amount * settlementPerTitle) }
        let localGross = amount + (buy ? -converted.reduce(0, +) : converted.reduce(0, +))
        guard settlementPerTitle > 0, localGross > 0 else {
            throw alpianError("Der abgeleitete Wechselkurs ergibt keinen plausiblen Bruttobetrag.")
        }
        let usesForeign = security.currency != currency
        if usesForeign {
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(localGross), currency: currency,
                forexAmount: decimalString(titleGross), forexCurrency: titleCurrency, exchangeRate: decimalString(settlementPerTitle)))
        }
        units += zip(charges, converted).map { charge, local in
            TransactionUnit(type: "TAX", amount: decimalString(local), currency: currency,
                forexAmount: usesForeign ? decimalString(charge.amount) : nil, forexCurrency: usesForeign ? titleCurrency : nil,
                exchangeRate: usesForeign ? decimalString(settlementPerTitle) : nil)
        }
    }
    return AlpianBooking(type: buy ? "BUY" : "SELL", date: date, currency: currency, amount: amount,
        shares: decimalString(shares), securityID: security.id, units: units, note: "Ref.-Nr.: " + reference[2])
}

private func alpianDividend(
    _ lines: [String], context: ImportContext, preview: inout ImportPreview
) throws -> AlpianBooking {
    let identity = try alpianRequired(lines, "^Security ISIN & name: (?:[0-9]+-[0-9]+ )?(.+?)(" + alpianISIN + ")$",
        label: "Wertpapier")
    let currency = try alpianRequired(lines, "^Currency: ([A-Z]{3})$", label: "Wertpapierwährung")[1]
    let net = try alpianRequired(lines, "^Net amount: " + alpianMoney + "$", label: "Nettobetrag")
    let gross = try alpianRequired(lines, "^Gross total amount: " + alpianMoney + "$", label: "Bruttobetrag")
    let amount = try alpianValue(net[2])
    let taxes = try alpianTax(lines)
    let shares = try alpianValue(alpianRequired(lines, "^Qualifying nominal: (" + alpianNumber + ")$",
        label: "Ausschüttungsbestand")[1], precision: 8)
    guard shares > 0, net[1] == currency, gross[1] == currency,
          taxes.allSatisfy({ $0.currency == currency }),
          try alpianValue(gross[2]) == amount + taxes.reduce(0, { $0 + $1.amount }) else {
        throw alpianError("Ausschüttungswährung, Brutto, Steuern und Nettobetrag stimmen nicht überein.")
    }
    let security = try alpianSecurity(name: identity[1], isin: identity[2], currency: currency, settlement: currency,
        context: context, preview: &preview)
    let date = try importDate(alpianRequired(lines, "^Value date: (" + alpianDay + ")$", label: "Valutadatum")[1])
    let exDate = try alpianOptional(lines, "^Trade date: (" + alpianDay + ")$", label: "Ex-Tag")
        .map { try importDate($0[1]) }
    return AlpianBooking(type: "DIVIDENDS", date: date, currency: currency, amount: amount, shares: decimalString(shares),
        securityID: security.id, units: taxes.map { TransactionUnit(type: "TAX", amount: decimalString($0.amount),
            currency: currency) }, exDate: exDate)
}

private func alpianFee(_ lines: [String]) throws -> AlpianBooking {
    let wording = try alpianRequired(lines, "^We would like to inform you that your account has been " +
        "(debited|credited) on (" + alpianDay + ") *\\.$", label: "Gebührenrichtung und Datum")
    let amount = try alpianRequired(lines, "^Amount: " + alpianMoney + "$", label: "Gebührenbetrag")
    let note = try alpianOptional(lines, "^(Period: .+)$", label: "Gebührenzeitraum")?[1]
    return AlpianBooking(type: wording[1] == "credited" ? "FEES_REFUND" : "FEES", date: try importDate(wording[2]),
        currency: amount[1], amount: try alpianValue(amount[2]), note: note)
}

private func alpianAccountStatement(_ lines: [String], heading: String) throws -> [AlpianBooking] {
    guard let period = regexFirst(heading, "^Account statement - .+ (" + alpianDay + ") - (" + alpianDay + ")$") else {
        throw alpianError("Kontoauszugszeitraum fehlt.")
    }
    let dates = try AlpianStatementPeriod(start: period[1], end: period[2])
    let monthDay = "([0-9]{1,2} [A-Za-z]{3,4})"
    let tail = " " + monthDay + " " + monthDay + " " + alpianMoney + "$"
    let pattern = "^(Domestic Clearing(?: .+?)?|Debit Internal Transfer)" + tail
    let headings = try alpianRequired(lines, "^((?:[A-Z]{3} Account )*[A-Z]{3} Account)$", label: "Kontowährungen")
    let currencies = regexMatches(headings[1], "([A-Z]{3}) Account").map { $0[1] }
    guard !currencies.isEmpty, Set(currencies).count == currencies.count else {
        throw alpianError("Kontowährungen sind nicht eindeutig.")
    }
    func balances(_ label: String) throws -> [Decimal] {
        let row = try alpianRequired(lines, "^" + label + " (.+)$", label: label)
        let fields = row[1].replacingOccurrences(of: "- ", with: "-").split(separator: " ").map(String.init)
        guard fields.count == currencies.count, fields.allSatisfy({
            regexFirst($0, "^-?" + alpianNumber + "$") != nil
        }) else { throw alpianError("Kontosalden und Währungsspalten sind nicht eindeutig.") }
        return try fields.map { field in
            let negative = field.hasPrefix("-")
            return try alpianValue(negative ? String(field.dropFirst()) : field) * (negative ? -1 : 1)
        }
    }
    let openingBalance = try balances("Start period balance")
    let totalCredits = try balances("Total credit")
    let totalDebits = try balances("Total debit")
    let closingBalance = try balances("End period balance")

    var credits: [AlpianBooking] = []
    var debits: [AlpianBooking] = []
    for line in lines {
        try Task.checkCancellation()
        if let row = regexFirst(line, pattern) {
            guard currencies.contains(row[4]) else { throw alpianError("Buchungswährung fehlt in der Kontoübersicht.") }
            let deposit = row[1].hasPrefix("Domestic Clearing")
            _ = try dates.resolve(row[2])
            let booking = AlpianBooking(type: deposit ? "DEPOSIT" : "REMOVAL", date: try dates.resolve(row[3]),
                currency: row[4], amount: try alpianValue(row[5]), note: row[1])
            if deposit { credits.append(booking) } else { debits.append(booking) }
        } else if line.hasPrefix("Domestic Clearing") || line.hasPrefix("Debit Internal Transfer")
            || regexFirst(line, "^.+" + tail) != nil {
            throw alpianError("Der Kontoauszug enthält eine noch nicht belegte Umsatzzeile.")
        }
    }
    for (index, currency) in currencies.enumerated() {
        let credit = credits.filter { $0.currency == currency }.reduce(Decimal.zero) { $0 + $1.amount }
        let debit = debits.filter { $0.currency == currency }.reduce(Decimal.zero) { $0 + $1.amount }
        guard totalCredits[index] == credit, abs(totalDebits[index]) == debit,
              openingBalance[index] + credit - debit == closingBalance[index] else {
            throw alpianError("Kontobewegungen, Summen und Endsaldo für \(currency) stimmen nicht überein.")
        }
    }
    return credits + debits
}

private struct AlpianStatementPeriod {
    private static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private let start: Date
    private let end: Date
    private let calendar: Calendar

    init(start: String, end: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func date(_ raw: String) throws -> Date {
            let iso = try importDate(raw).prefix(10).split(separator: "-").compactMap { Int($0) }
            guard iso.count == 3, let date = calendar.date(from: DateComponents(year: iso[0], month: iso[1], day: iso[2]))
            else { throw alpianError("Ungültiger Kontoauszugszeitraum.") }
            return date
        }
        self.start = try date(start)
        self.end = try date(end)
        self.calendar = calendar
        guard self.start <= self.end, self.end.timeIntervalSince(self.start) <= 366 * 86_400 else {
            throw alpianError("Kontoauszugszeitraum ist nicht eindeutig.")
        }
    }

    func resolve(_ monthDay: String) throws -> String {
        let fields = monthDay.split(separator: " ")
        guard fields.count == 2, let day = Int(fields[0]) else {
            throw alpianError("Buchungstag ist ungültig.")
        }
        let monthName = fields[1].lowercased() == "sept" ? "Sep" : String(fields[1])
        guard let monthIndex = Self.monthNames.firstIndex(where: { $0.caseInsensitiveCompare(monthName) == .orderedSame })
        else { throw alpianError("Monat ist ungültig.") }
        let month = monthIndex + 1
        let firstYear = calendar.component(.year, from: start)
        let lastYear = calendar.component(.year, from: end)
        let candidates = ((firstYear - 1)...(lastYear + 1)).compactMap { year -> (year: Int, distance: TimeInterval)? in
            guard let candidate = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  calendar.component(.day, from: candidate) == day, calendar.component(.month, from: candidate) == month
            else { return nil }
            return (year, max(0, start.timeIntervalSince(candidate), candidate.timeIntervalSince(end)))
        }.sorted { $0.distance < $1.distance }
        guard let best = candidates.first, candidates.dropFirst().first?.distance != best.distance else {
            throw alpianError("Das Buchungsdatum ist dem Kontoauszugszeitraum nicht eindeutig zugeordnet.")
        }
        return try importDate(String(format: "%04d-%02d-%02d", best.year, month, day))
    }
}
