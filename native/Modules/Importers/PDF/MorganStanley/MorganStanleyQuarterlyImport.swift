import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Quarterly statements based on MorganStanleyPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let morganShortDate = #"[0-9]{1,2}/[0-9]{1,2}/[0-9]{2}"#
private let morganQuarterlyMoney = "\\$?(" + morganNumber + ")"
private let morganAlternativeDocument = "Die Buchung wird mit diesem Dokument nicht verarbeitet. Ihre Bank oder Ihr Broker stellt ein anderes Dokument dafür zur Verfügung."
private let morganIncludedTax = "Diese Buchung ist bereits in einer anderen Buchung dieses Dokuments enthalten, zum Beispiel die Quellensteuer in der Dividende."

private struct MorganStatementRow {
    let date: String
    let kind: String
    var amount: Decimal = 0
    var shares: Decimal = 0
    var negative = false
    var net: Decimal? = nil
}

func morganQuarterly(_ lines: [String], context: ImportContext, preview: inout ImportPreview) throws -> [MorganBooking] {
    let issuer = try morganRequired(lines, #"^Issuer Description: (.+?) P\.O\. Box .+$"#, label: "Wertpapiername")[1]
    _ = try morganRequired(lines, "^Share Price " + morganDollar + " " + morganDollar + "$", label: "USD-Wertpapierkurs")
    let shareBalance = try morganRequired(lines, "^Number of Shares (" + morganNumber + ") (" + morganNumber + ")$",
        label: "Anfangs- und Endbestand")
    let opening = try morganValue(shareBalance[1], precision: 8)
    let closing = try morganValue(shareBalance[2], precision: 8)
    let cashBalance = try morganRequired(lines, "^Cash Value " + morganDollar + " " + morganDollar + "$",
        label: "Kontosalden")
    let period = try morganRequired(lines, "^\\(as of (" + morganShortDate + ")\\) \\(as of (" + morganShortDate +
        ")\\)$", label: "Auszugszeitraum")
    let firstDate = try morganStatementDate(period[1])
    let lastDate = try morganStatementDate(period[2])
    guard firstDate <= lastDate, let start = lines.firstIndex(where: { $0.hasPrefix("Transaction Date Activity Type ") })
    else { throw morganError("Auszugszeitraum oder Umsatzübersicht fehlt.") }

    let rowPattern = "^(" + morganShortDate + ") (.+)$"
    let section = lines.dropFirst(start + 1).prefix { !$0.hasPrefix("Sell Transactions are provided") }
    let rows = try section.map { line -> MorganStatementRow in
        guard let row = regexFirst(line, rowPattern) else { throw morganError("Umsatzzeile ist unvollständig.") }
        let date = try morganStatementDate(row[1])
        guard firstDate <= date, date <= lastDate else { throw morganError("Buchung liegt außerhalb des Auszugszeitraums.") }
        return try morganStatementRow(row[2], date: date)
    }
    let changes = rows.filter { $0.kind == "RELEASE" || $0.kind == "REINVESTMENT" }
    let reinvestments = rows.filter { $0.kind == "REINVESTMENT" }
    let dividends = rows.filter { $0.kind == "DIVIDENDS" }
    let withholding = rows.filter { $0.kind == "WITHHOLDING" }
    guard opening + changes.reduce(0, { $0 + $1.shares }) == closing,
          Set(dividends.map(\.date)).count == dividends.count else {
        throw morganError("Anteilsbestände oder Ausschüttungstage sind nicht eindeutig.")
    }
    var income: [MorganBooking] = []
    var cash: [MorganBooking] = []
    var corrections: [MorganBooking] = []
    var cancellations: [MorganBooking] = []
    var skippedDividends: [ImportSkippedItem] = []
    var skippedTaxes: [ImportSkippedItem] = []
    var matched: Set<Int> = []
    let dividendDates = Set(dividends.map(\.date))
    for dividend in dividends {
        let taxes = withholding.filter { $0.date == dividend.date }
        guard taxes.allSatisfy(\.negative) else { throw morganError("Quellensteuergutschrift am Ausschüttungstag ist mehrdeutig.") }
        let deductions = taxes.map(\.amount)
        let net = dividend.amount - deductions.reduce(0, +)
        let matching = reinvestments.indices.filter {
            let reinvestment = reinvestments[$0]
            return reinvestment.amount == dividend.amount && morganFollows(dividend.date, reinvestment.date)
        }
        guard net > 0, matching.count <= 1 else { throw morganError("Ausschüttung oder Wiederanlage ist mehrdeutig.") }
        if let index = matching.first {
            guard matched.insert(index).inserted, reinvestments[index].net == net else {
                throw morganError("Wiederanlage und Nettodividende stimmen nicht überein.")
            }
            skippedDividends.append(morganSkip(morganAlternativeDocument, date: dividend.date))
        } else {
            let shares = opening + changes.filter { $0.date < dividend.date }.reduce(0, { $0 + $1.shares })
            guard shares > 0 else { throw morganError("Anzahl der zur Dividende berechtigten Anteile fehlt.") }
            income.append(MorganBooking(type: "DIVIDENDS", date: dividend.date, amount: net,
                shares: shares, taxes: deductions))
        }
    }
    guard matched.count == reinvestments.count else {
        throw morganError("Eine Wiederanlage hat keine eindeutig zugeordnete Dividende im Auszug.")
    }
    for row in rows {
        switch row.kind {
        case "REMOVAL":
            cash.append(MorganBooking(type: "REMOVAL", date: row.date, amount: row.amount))
        case "WITHHOLDING":
            if dividendDates.contains(row.date) {
                skippedTaxes.append(morganSkip(morganIncludedTax, date: row.date))
            } else {
                corrections.append(MorganBooking(type: row.negative ? "TAXES" : "TAX_REFUND", date: row.date,
                    amount: row.amount))
            }
        case "CANCEL_WITHHOLDING":
            cancellations.append(MorganBooking(type: row.negative ? "TAXES" : "TAX_REFUND", date: row.date,
                amount: row.amount))
        default:
            break
        }
    }
    var bookings = income + cash + corrections + cancellations
    let movements = bookings.reduce(Decimal.zero) { total, booking in
        total + (["REMOVAL", "TAXES"].contains(booking.type) ? -booking.amount : booking.amount)
    }
    guard try morganValue(cashBalance[1]) + movements == morganValue(cashBalance[2]) else {
        throw morganError("Kontobewegungen und ausgewiesener Endsaldo stimmen nicht überein.")
    }
    if !income.isEmpty || !corrections.isEmpty || !cancellations.isEmpty {
        let security = try morganSecurity(name: issuer, context: context, preview: &preview)
        for index in bookings.indices where bookings[index].type != "REMOVAL" {
            bookings[index].securityID = security.id
        }
    }
    let skips = skippedDividends + skippedTaxes
    if !skips.isEmpty {
        preview.skippedItems = skips
        preview.warnings.append("Ausgelassene Buchungen sind im Einzelbeleg oder in einer anderen Buchung dieses Auszugs enthalten.")
    }
    if changes.contains(where: { $0.kind == "RELEASE" }) {
        preview.warnings.append("Freigaben aus dem Quartalsauszug werden über den jeweiligen Release Detail Report importiert.")
    }
    return bookings
}

private func morganStatementRow(_ text: String, date: String) throws -> MorganStatementRow {
    if let row = regexFirst(text, "^Release (" + morganNumber + ") " + morganDollar + "$") {
        return MorganStatementRow(date: date, kind: "RELEASE", shares: try morganValue(row[1], precision: 8))
    }
    if let row = regexFirst(text, "^Dividend Reinvested (" + morganNumber + ") " + morganQuarterlyMoney +
        " \\(" + morganQuarterlyMoney + "\\) \\(" + morganQuarterlyMoney + "\\)$") {
        return MorganStatementRow(date: date, kind: "REINVESTMENT", amount: try morganValue(row[3]),
            shares: try morganValue(row[1], precision: 8), net: try morganValue(row[4]))
    }
    if let row = regexFirst(text, "^Dividend Credit " + morganQuarterlyMoney + " " + morganQuarterlyMoney + "$") {
        let gross = try morganValue(row[1])
        guard try morganValue(row[2]) == gross else { throw morganError("Bruttodividende ist widersprüchlich.") }
        return MorganStatementRow(date: date, kind: "DIVIDENDS", amount: gross)
    }
    if let row = regexFirst(text, "^(Withholding Tax|Cancel Withholding Tax|Proceeds Disbursement) \\$?(\\()?" +
        morganQuarterlyMoney + "(\\))?$") {
        let negative = !row[2].isEmpty
        guard negative == !row[4].isEmpty, row[1] != "Proceeds Disbursement" || negative else {
            throw morganError("Richtung der Kontobuchung ist widersprüchlich.")
        }
        let kind = row[1] == "Withholding Tax" ? "WITHHOLDING" :
            (row[1] == "Cancel Withholding Tax" ? "CANCEL_WITHHOLDING" : "REMOVAL")
        return MorganStatementRow(date: date, kind: kind, amount: try morganValue(row[3]), negative: negative)
    }
    throw morganError("Der Quartalsauszug enthält eine noch nicht belegte Buchungsart.")
}

private func morganStatementDate(_ raw: String) throws -> String {
    let fields = raw.split(separator: "/").compactMap { Int($0) }
    guard fields.count == 3 else { throw morganError("Ungültiges Buchungsdatum.") }
    return try importDate(String(format: "%04d-%02d-%02d", 2000 + fields[2], fields[0], fields[1]))
}

private func morganFollows(_ date: String, _ later: String) -> Bool {
    let formatter = ISO8601DateFormatter()
    guard let start = formatter.date(from: date + "Z"), let end = formatter.date(from: later + "Z") else { return false }
    let elapsed = end.timeIntervalSince(start)
    return elapsed >= 0 && elapsed <= 10 * 86_400
}

private func morganSkip(_ reason: String, date: String) -> ImportSkippedItem {
    ImportSkippedItem(reason: reason, date: date, amount: "0", currency: "USD", shares: "0")
}
