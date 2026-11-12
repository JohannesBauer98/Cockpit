import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement routing based on SwissquotePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let swissquoteSource = "Swissquote Bank AG / Swissquote Bank Europe SA / Yuh (powered by Swissquote Bank AG)"
let swissquoteNumber = #"(?:[0-9]{1,3}(?:['’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
let swissquoteDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let swissquoteISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let swissquoteMoney = "([A-Z]{3}) (" + swissquoteNumber + ")"

struct SwissquoteBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    var shares = "0"
    var securityID: String? = nil
    var note: String? = nil
    var units: [TransactionUnit] = []

    func append(to preview: inout ImportPreview, context: ImportContext, multipleCurrencies: Bool = false) throws {
        guard amount > 0 else { throw swissquoteError("Buchungsbetrag muss positiv sein.") }
        var destination = context
        if context.accountCurrency != currency && (context.accountCurrency != nil || multipleCurrencies) {
            guard let account = context.currencyAccountIds[currency], !account.isEmpty,
                  context.accountCurrency == nil || account != context.accountId else {
                throw swissquoteError("Eindeutiges Zielkonto für \(currency) fehlt.")
            }
            destination.accountId = account
            destination.accountCurrency = currency
        }
        try appendImportTransaction(&preview, destination, type: type, date: date, amount: decimalString(amount),
            currency: currency, shares: shares, securityID: securityID, units: units, note: note)
    }
}

func isSwissquoteDocument(_ raw: String) -> Bool {
    regexFirst(raw, #"^\h*(?:Yuh banking services are provided by )?Swissquote Bank (?:AG|Ltd|Europe SA)\b"#,
        options: .anchorsMatchLines) != nil
}

func parseSwissquotePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isSwissquoteDocument(raw) else { throw swissquoteError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
        let protected = #"^(?:(?:Börsen|Derivate)transaktion: )?(?:Verfall|Titelumbuchung|Storno|Korrektur)\b"#
        guard !lines.contains(where: { regexFirst($0, protected) != nil }) else {
            throw swissquoteError("Titelumbuchung, Optionsverfall oder Korrektur benötigt eine belegte Zuordnung zum Bestand.")
        }
        var preview = ImportPreview(source: swissquoteSource)
        let trades = lines.filter {
            regexFirst($0, #"^(?:(?:Börsen|Derivate)transaktion: |Stock-Exchange Transaction: )?(?:Kauf|Verkauf|Buy|Sell)\b.* (?:Unsere Referenz|Our reference):"#) != nil
        }
        let income = lines.filter {
            regexFirst($0, #"^(?:Dividende|Kapitalgewinn|Option Premium) Unsere Referenz:"#) != nil
        }
        let payments = lines.filter {
            regexFirst($0, #"^(?:Zahlungsverkehr - (?:Gutschrift|Belastung)|Depotgebühren) Unsere Referenz:"#) != nil
        }
        let statement = lines.contains { $0.hasPrefix("KONTOAUSZUG in ") || $0.hasPrefix("Transaction statement in ") }
        let interest = lines.contains { $0.hasPrefix("Zinsabrechnung vom ") }
        let groups = [!trades.isEmpty, !income.isEmpty, !payments.isEmpty, statement, interest]
        guard groups.filter({ $0 }).count == 1, trades.count <= 1, income.count <= 1, payments.count <= 1 else {
            throw swissquoteError("Belegtyp fehlt oder mehrere Buchungsgruppen sind nicht eindeutig getrennt.")
        }
        let bookings: [SwissquoteBooking]
        if let heading = trades.first {
            bookings = [try swissquoteTrade(lines, heading: heading, context: context, preview: &preview)]
        } else if let heading = income.first {
            bookings = [try swissquoteDividend(lines, heading: heading, context: context, preview: &preview)]
        } else if let heading = payments.first {
            bookings = [try swissquotePayment(lines, heading: heading)]
        } else if interest {
            bookings = try swissquoteInterest(lines)
        } else {
            let statement = try swissquoteStatement(lines)
            bookings = statement.bookings
            if statement.summaryRows > 0 {
                preview.warnings.append("\(statement.summaryRows) Handels-, Ertrags- oder Umbuchungszeilen sind Übersichten. Dafür werden die Einzelbelege benötigt.")
            }
        }
        guard !bookings.isEmpty else { throw swissquoteError("Der Beleg enthält keine unterstützten Buchungen.") }
        let multipleCurrencies = Set(bookings.map(\.currency)).count > 1
        var currencyByAccount: [String: String] = [:]
        for booking in bookings {
            try Task.checkCancellation()
            let account = context.accountCurrency == booking.currency ? context.accountId
                : context.currencyAccountIds[booking.currency]
            if multipleCurrencies, let account {
                guard currencyByAccount[account] == nil || currencyByAccount[account] == booking.currency else {
                    throw swissquoteError("Mehrere Währungen sind demselben Zielkonto zugeordnet.")
                }
                currencyByAccount[account] = booking.currency
            }
            try booking.append(to: &preview, context: context, multipleCurrencies: multipleCurrencies)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: swissquoteSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func swissquoteError(_ reason: String) -> PortfolioIOError { .invalid("Swissquote: " + reason) }

func swissquoteValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

func swissquoteOptional(_ lines: [String], _ pattern: String, label: String) throws -> [String]? {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count <= 1 else { throw swissquoteError(label + " ist nicht eindeutig.") }
    return rows.first
}

func swissquoteRequired(_ lines: [String], _ pattern: String, label: String) throws -> [String] {
    guard let row = try swissquoteOptional(lines, pattern, label: label) else { throw swissquoteError(label + " fehlt.") }
    return row
}

func swissquoteNote(_ heading: String) throws -> String {
    if let row = regexFirst(heading, #"\b(Referenz: .+)$"#) { return row[1] }
    if let row = regexFirst(heading, #"\bOur reference: (.+)$"#) { return "Ref.-Nr.: " + row[1] }
    throw swissquoteError("Referenz der Buchung fehlt.")
}
