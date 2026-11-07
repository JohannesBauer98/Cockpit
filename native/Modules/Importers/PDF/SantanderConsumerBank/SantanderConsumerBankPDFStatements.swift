import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on SantanderConsumerBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct SantanderCashBooking {
    let type: String
    let date: String
    var amount: Decimal
    let note: String
    var units: [TransactionUnit] = []
}

func parseSantanderBestFlex(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let period = try santanderField(lines,
        "^Kontostand per (\(santanderDay)) Kontostand per (\(santanderDay)) Summe Gutschriften Summe Belastungen Zinserträge Steuern .+$",
        "Auszugszeitraum")
    let dates = (try importDate(period.fields[1]), try importDate(period.fields[2]))
    guard lines.indices.contains(period.index + 2), dates.0 <= dates.1,
        lines[period.index + 2].hasPrefix("Buchungsdatum Valutadatum Betrag Saldo Buchungstext")
    else { throw santanderError("Zeitraum und Umsatzkopf sind nicht eindeutig.") }
    let summary = Array(repeating: "€ (-?\(santanderMoney))", count: 6).joined(separator: " +")
    let rawTotals = try santanderField([lines[period.index + 1]], "^" + summary + "$", "Saldo- und Summenübersicht").fields
    let totals = try rawTotals.dropFirst().map { try santanderDecimal($0) }
    let end = lines.dropFirst(period.index + 3).firstIndex { $0.hasPrefix("Ihre Einlagen bei der Santander Consumer Bank GmbH") }
    guard let end else { throw santanderError("Der Abschluss des BestFlex-Kontoauszugs fehlt.") }

    let row = "^(\(santanderDay)) (\(santanderDay)) (-?\(santanderMoney)) (-?\(santanderMoney))(?: (.*))?$"
    let continued = #"^Einzahlung von Konto +([A-Za-z0-9]+) lautend auf(?: .*)?$"#
    let taxes = ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"]
    var balance = totals[0]
    var credits: Decimal = 0
    var debits: Decimal = 0
    var grossInterest: Decimal = 0
    var totalTax: Decimal = 0
    var interest: [SantanderCashBooking] = []
    var inlineDeposits: [SantanderCashBooking] = []
    var splitDeposits: [SantanderCashBooking] = []
    var removals: [SantanderCashBooking] = []
    var pending: String?
    var previousInterest: (index: Int, date: String, value: String, labels: Set<String>)?
    for line in lines[(period.index + 3)..<end] {
        if let heading = regexFirst(line, continued) {
            guard pending == nil else { throw santanderError("Einzahlungen sind nicht eindeutig abgegrenzt.") }
            pending = "Einzahlung von Konto " + heading[1]
            previousInterest = nil
            continue
        }
        guard let fields = regexFirst(line, row) else {
            if pending != nil || regexFirst(line, "^(?:\(santanderDay)|Einzahlung |Auszahlung |Zinsgutschrift |Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer)") != nil {
                throw santanderError("Eine BestFlex-Umsatzzeile ist nicht eindeutig lesbar.")
            }
            continue
        }
        let date = try importDate(fields[1])
        let valueDate = try importDate(fields[2])
        let signed = try santanderDecimal(fields[3])
        let printedBalance = try santanderDecimal(fields[4])
        guard date >= dates.0, date <= dates.1, signed != 0, balance + signed == printedBalance else {
            throw santanderError("Umsatz, Buchungstag oder laufender Saldo sind widersprüchlich.")
        }
        balance = printedBalance
        if signed > 0 { credits += signed } else { debits -= signed }
        let label = fields[5].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let labelNote = pending {
            guard signed > 0, !label.hasPrefix("Einzahlung "), !label.hasPrefix("Auszahlung "),
                !label.hasPrefix("Zinsgutschrift "), !taxes.contains(label)
            else { throw santanderError("Die mehrzeilige Einzahlung passt nicht zum Umsatz.") }
            splitDeposits.append(SantanderCashBooking(type: "DEPOSIT", date: date, amount: signed, note: labelNote))
            pending = nil
        } else if label.hasPrefix("Einzahlung von Konto "), signed > 0 {
            inlineDeposits.append(SantanderCashBooking(type: "DEPOSIT", date: date, amount: signed,
                note: String(label.dropFirst("Einzahlung ".count))))
        } else if label.hasPrefix("Auszahlung auf Konto "), signed < 0 {
            removals.append(SantanderCashBooking(type: "REMOVAL", date: date, amount: -signed,
                note: String(label.dropFirst("Auszahlung ".count))))
        } else if label == "Zinsgutschrift Habenzinsen", signed > 0 {
            grossInterest += signed
            interest.append(SantanderCashBooking(type: "INTEREST", date: date, amount: signed, note: "Habenzinsen"))
            previousInterest = (interest.count - 1, date, valueDate, [])
            continue
        } else if taxes.contains(label), signed < 0, var related = previousInterest,
            related.date == date, related.value == valueDate, related.labels.insert(label).inserted {
            totalTax -= signed
            interest[related.index].amount += signed
            interest[related.index].units.append(TransactionUnit(type: "TAX", amount: decimalString(-signed), currency: "EUR"))
            previousInterest = related
            continue
        } else {
            throw santanderError("Umsatzart, Vorzeichen oder Steuerzuordnung sind nicht belegt.")
        }
        previousInterest = nil
    }
    let bookings = interest + inlineDeposits + splitDeposits + removals
    guard pending == nil, !bookings.isEmpty, interest.allSatisfy({ $0.amount > 0 }),
        [balance, credits, debits, grossInterest, totalTax] == Array(totals.dropFirst()) else {
        throw santanderError("BestFlex-Umsätze und gedruckte Auszugssummen stimmen nicht überein.")
    }
    try appendSantanderCash(bookings, context: context, result: &result)
}

func parseSantanderGermanStatement(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let statementDate = #"[0-9] *[0-9] *\. *[0-9] *[0-9] *\. *[0-9] *[0-9] *[0-9] *[0-9]"#
    let period = try santanderField(lines,
        "^(\(statementDate)) +BIS +(\(statementDate))$", "Auszugszeitraum").fields
    let first = try importDate(santanderCompact(period[1]))
    let last = try importDate(santanderCompact(period[2]))
    guard let firstYear = Int(first.prefix(4)), let lastYear = Int(last.prefix(4)),
        first <= last, (0...1).contains(lastYear - firstYear)
    else { throw santanderError("Der Auszugszeitraum ist nicht eindeutig.") }
    let old = try santanderField(lines,
        "^(-?[0-9., ]+) +ALTER SALDO GEM\\. KONTOAUSZUG VOM (\(statementDate))$", "Alter Saldo")
    let end = try santanderField(lines, "^(-?[0-9., ]+) +NEUER SALDO$", "Neuer Saldo")
    guard old.index < end.index, try importDate(santanderCompact(old.fields[2])) < first else {
        throw santanderError("Alter und neuer Saldo sind zeitlich nicht eindeutig.")
    }
    let shortDate = #"[0-9] *[0-9] *\. *[0-9] *[0-9] *\."#
    let transaction = "^(\(shortDate)) +(\(shortDate)) +(-?[0-9., ]+?) +(.+)$"
    let intermediate = "^(-?[0-9., ]+) +(ZWISCHENSALDO|ÜBERTRAG GELD-MANAGEMENT-KONTO)$"
    var balance = try santanderDecimal(santanderCompact(old.fields[1]))
    var carried: Decimal?
    var deposits: [SantanderCashBooking] = []
    var interest: [SantanderCashBooking] = []
    for line in lines[(old.index + 1)..<end.index] {
        if let item = regexFirst(line, transaction) {
            guard carried == nil else { throw santanderError("Der Seitensaldo wurde vor dem nächsten Umsatz nicht übernommen.") }
            let bookDate = try santanderShortDate(item[1], years: firstYear...lastYear, first: first, last: last)
            let valueDate = try santanderShortDate(item[2], years: firstYear...lastYear, first: first, last: last)
            let amount = try santanderDecimal(santanderCompact(item[3]))
            guard amount > 0, valueDate <= bookDate else {
                throw santanderError("Vorzeichen, Buchungsdatum und Wertstellung sind widersprüchlich.")
            }
            let description = santanderCompact(item[4])
            if let stated = regexFirst(description, "^Habenzinsen(\(santanderMoney))$"),
                try santanderDecimal(stated[1]) == amount {
                interest.append(SantanderCashBooking(type: "INTEREST", date: valueDate, amount: amount, note: "Habenzinsen"))
            } else if description.hasPrefix("ÜBERWEISUNGVON") {
                deposits.append(SantanderCashBooking(type: "DEPOSIT", date: valueDate, amount: amount, note: "ÜBERWEISUNG"))
            } else {
                throw santanderError("Eine Umsatzart des Geld-Management-Kontos ist nicht belegt.")
            }
            balance += amount
        } else if let checkpoint = regexFirst(line, intermediate) {
            let printed = try santanderDecimal(santanderCompact(checkpoint[1]))
            guard printed == balance else { throw santanderError("Der Seitensaldo stimmt nicht mit den Umsätzen überein.") }
            if checkpoint[2] == "ZWISCHENSALDO" {
                guard carried == nil else { throw santanderError("Zwischensalden sind mehrdeutig.") }
                carried = balance
            } else {
                guard carried == printed else { throw santanderError("Der Übertrag stimmt nicht mit dem Zwischensaldo überein.") }
                carried = nil
            }
        } else if regexFirst(line, "^\(shortDate) +") != nil || line.hasPrefix("NEUER SALDO") {
            throw santanderError("Eine datierte Umsatzzeile ist nicht eindeutig lesbar.")
        }
    }
    let bookings = deposits + interest
    guard carried == nil, !bookings.isEmpty, try balance == santanderDecimal(santanderCompact(end.fields[1])) else {
        throw santanderError("Umsätze und Endsaldo des Geld-Management-Kontos stimmen nicht überein.")
    }
    try appendSantanderCash(bookings, context: context, result: &result)
}

private func santanderShortDate(_ value: String, years: ClosedRange<Int>, first: String, last: String) throws -> String {
    let candidates = years.compactMap { year in try? importDate(santanderCompact(value) + String(year)) }
        .filter { $0 >= first && $0 <= last }
    guard candidates.count == 1 else { throw santanderError("Buchungsjahr oder Wertstellung sind mehrdeutig.") }
    return candidates[0]
}

private func santanderCompact(_ value: String) -> String {
    value.filter { !$0.isWhitespace }
}

private func appendSantanderCash(_ bookings: [SantanderCashBooking], context: ImportContext,
    result: inout ImportPreview) throws {
    for booking in bookings {
        try appendImportTransaction(&result, context, type: booking.type, date: booking.date,
            amount: decimalString(booking.amount), currency: "EUR", units: booking.units, note: booking.note)
    }
}
