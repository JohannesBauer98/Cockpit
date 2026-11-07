import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Period statement based on DebitumInvestmentsPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let debitumIssuer = "https://debitum.investments"
private let debitumDecimal = #"[0-9]+(?:\.[0-9]{1,2})?"#
private let debitumDate = #"[0-9]{4}-[0-9]{2}-[0-9]{2}"#

func isDebitumInvestmentsDocument(_ raw: String) -> Bool {
    raw.contains(debitumIssuer) &&
        regexFirst(raw, #"(?m)^\h*https://debitum\.investments\h*$"#) != nil
}

func parseDebitumInvestmentsPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let source = "Debitum Investments"
    do {
        let text = raw.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard isDebitumInvestmentsDocument(text) else { throw debitumError("Absender fehlt.") }
        _ = try debitumOne(text, "^ACCOUNT STATEMENT$", "Kontoauszug")
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "EUR" else {
            throw debitumError("Wähle ein Verrechnungskonto in EUR.")
        }
        let start = try importDate(debitumOne(text, "^Report date from \\(inclusive\\): (" + debitumDate + ")$", "Berichtsbeginn")[1])
        let end = try importDate(debitumOne(text, "^Report date to \\(inclusive\\): (" + debitumDate + ")$", "Berichtsende")[1])
        guard start <= end else { throw debitumError("Der Berichtszeitraum ist widersprüchlich.") }

        let deposit = try debitumValue(text, "DEPOSITS during reporting period:")
        let removal = try debitumValue(text, "WITHDRAWALS during reporting period:")
        let bonus = try debitumValue(text, "Other balance increases during reporting period:")
        let interest = try debitumValue(text, "Paid interest\\*\\*")
        let tax = try debitumTax(text)
        let net = interest + bonus - (tax ?? 0)
        guard net >= 0 else { throw debitumError("Die Quellensteuer übersteigt Zins und Bonus.") }

        var preview = ImportPreview(source: source)
        try debitumCheckBalance(text, start: start, end: end, importedChange: deposit - removal + net, preview: &preview)
        try debitumAppend(&preview, context: context, type: "DEPOSIT", date: end, amount: deposit)
        try debitumAppend(&preview, context: context, type: "REMOVAL", date: end, amount: removal)
        try debitumAppend(&preview, context: context, type: "INTEREST", date: end, amount: net,
            units: tax.map { [TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR")] } ?? [])
        if let skipped = preview.skippedItems {
            let rows = skipped.count == 1 ? "Summenzeile" : "Summenzeilen"
            preview.warnings.append("\(skipped.count) \(rows) ohne Buchungsbetrag übersprungen.")
        }
        return preview
    } catch {
        var preview = ImportPreview(source: source)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func debitumError(_ message: String) -> PortfolioIOError {
    .invalid("Debitum Investments: " + message)
}

private func debitumOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count == 1 else { throw debitumError(label + " fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func debitumMoney(_ amount: String) throws -> Decimal {
    decimalValue(try importNumber(amount, locale: "en", precision: 2))
}

private func debitumValue(_ text: String, _ label: String, signed: Bool = false) throws -> Decimal {
    let match = try debitumOne(text, "^" + label + " (" + (signed ? "-?" : "") +
        debitumDecimal + ")$", "Betrag der Berichtszeile")
    return try debitumMoney(match[1])
}

private func debitumTax(_ text: String) throws -> Decimal? {
    let lines = regexMatches(text, "^Income tax withheld(?: |$).*$", options: .anchorsMatchLines)
    guard !lines.isEmpty else { return nil }
    guard lines.count == 1, let tax = regexFirst(lines[0][0], "^Income tax withheld (-?)(" + debitumDecimal + ")$")
    else { throw debitumError("Die einbehaltene Steuer ist nicht eindeutig.") }
    let amount = try debitumMoney(tax[2])
    if tax[1] == "-" { return amount }
    guard amount == 0 else { throw debitumError("Eine Steuergutschrift wird in diesem Layout nicht unterstützt.") }
    return nil
}

private func debitumCheckBalance(
    _ text: String, start: String, end: String, importedChange: Decimal, preview: inout ImportPreview
) throws {
    let investing = try debitumValue(text, "New investments", signed: true)
    let repaid = try debitumValue(text, "Repaid principal")
    let penalty = try debitumValue(text, "Paid penalty\\*\\*")
    let otherDecreases = try debitumValue(text, "Other balance decreases during reporting(?:\\n| )period:", signed: true)
    guard investing <= 0, penalty == 0, otherDecreases == 0 else {
        throw debitumError("Der Auszug enthält nicht unterstützte Strafzinsen oder sonstige Bewegungen.")
    }
    let balances = regexMatches(text, "^Balance on (" + debitumDate + ") (-?" +
        debitumDecimal + ")$", options: .anchorsMatchLines)
    guard balances.count == 2, try importDate(balances[0][1]) == start,
          try importDate(balances[1][1]) == end else {
        throw debitumError("Anfangs- oder Endsaldo passt nicht zum Berichtszeitraum.")
    }
    let opening = try debitumMoney(balances[0][2])
    let closing = try debitumMoney(balances[1][2])
    let discrepancy = abs(opening + importedChange + investing + repaid - closing)
    guard discrepancy <= Decimal(sign: .plus, exponent: -2, significand: 2) else {
        throw debitumError("Der Endsaldo weicht von den ausgewiesenen Bewegungen ab.")
    }
    if investing != 0 || repaid != 0 {
        preview.warnings.append("Anlagebeträge und Tilgungen sind als Summen ausgewiesen und werden nicht als Einzelbuchungen übernommen.")
    }
    if discrepancy > 0 {
        preview.warnings.append("Die Bewegungen weichen um \(decimalString(discrepancy)) EUR vom ausgewiesenen Endsaldo ab.")
    }
}

private func debitumAppend(
    _ preview: inout ImportPreview, context: ImportContext, type: String, date: String,
    amount: Decimal, units: [TransactionUnit] = []
) throws {
    if amount == 0 {
        preview.skippedItems = (preview.skippedItems ?? []) + [ImportSkippedItem(
            reason: "Buchung wird nicht unterstützt bzw. benötigt.", date: date,
            amount: "0", currency: "EUR", shares: "0")]
    } else {
        try appendImportTransaction(&preview, context, type: type, date: date,
            amount: decimalString(amount), currency: "EUR", units: units)
    }
}
