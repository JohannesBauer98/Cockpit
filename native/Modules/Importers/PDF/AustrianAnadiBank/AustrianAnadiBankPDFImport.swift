import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement types based on AustrianAnadiBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let anadiNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let anadiDay = #"[0-9]{1,2}\.[0-9]{1,2}"#
private let anadiFullDay = anadiDay + #"\.[0-9]{4}"#
private let anadiHeader = #"^.*\b[0-9]{6}-[0-9] vom "#
private let anadiTable = "Datum Buchungstext Wert Betrag"
private let anadiSource = "Austrian Anadi Bank"

private struct AnadiPosting {
    let date: String
    let amount: Decimal
    let note: String?
    var units: [TransactionUnit] = []
}

private func anadiLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

func isAustrianAnadiBankDocument(_ raw: String) -> Bool {
    raw.contains("KONTOAUSZUG") && (raw.contains("anadibank.at") || raw.contains("HAABAT2K"))
        && anadiLines(raw).contains(anadiTable)
}

func parseAustrianAnadiBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: anadiSource)
    do {
        guard isAustrianAnadiBankDocument(raw) else { throw anadiInvalid("Absender oder Auszugstabelle fehlt.") }
        let lines = anadiLines(raw)
        let tables = lines.indices.filter { lines[$0] == anadiTable }
        guard tables.count == 1 else { throw anadiInvalid("Zusammengesetzte Auszüge sind nicht unterstützt.") }
        let table = tables[0]
        let head = lines[..<table].joined(separator: "\n")
        let header = try anadiOne(head, anadiHeader + "(\(anadiFullDay))$", "Auszugsdatum")[1]
        let closeDate = try anadiDate(header)
        let year = String(header.suffix(4))
        let opening = try anadiOne(
            head, "^Alter Saldo per (\(anadiFullDay)) (\(anadiNumber)-?)$", "Anfangssaldo")
        let openDate = try anadiDate(opening[1])
        let openAmount = try anadiAmount(opening[2])
        let credits = try anadiAmount(anadiOne(
            head, "^Summe der Gutschriften (\(anadiNumber))$", "Gutschriften")[1])
        let debits = try anadiAmount(anadiOne(
            head, "^Summe der Lastschriften (\(anadiNumber)-?)$", "Lastschriften")[1])
        let closeAmount = try anadiAmount(anadiOne(
            head, "^Neuer Saldo zu Ihren (?:Gunsten|Lasten)\\n[^\\n]+ EUR (\(anadiNumber)-?)$", "EUR-Endsaldo")[1])
        guard openDate <= closeDate, debits <= 0, openAmount + credits + debits == closeAmount else {
            throw anadiInvalid("Auszugssummen im Kopf sind widersprüchlich.")
        }

        let tail = lines[(table + 1)...]
        let footers = tail.indices.filter { tail[$0].hasPrefix("Neuer Saldo zu Ihren ") }
        guard footers.count == 1 else { throw anadiInvalid("Tabellen-Endsaldo fehlt oder ist mehrdeutig.") }
        let footer = footers[0]
        let tableEnd = try anadiOne(
            tail[footer], "^Neuer Saldo zu Ihren (?:Gunsten|Lasten) (\(anadiNumber)-?)$", "Tabellen-Endsaldo")
        guard try anadiAmount(tableEnd[1]) == closeAmount else {
            throw anadiInvalid("Kopf- und Tabellen-Endsaldo widersprechen sich.")
        }

        let rows = lines[(table + 1)..<footer]
        let positions = rows.indices.filter { regexFirst(rows[$0], #"^[0-9]{1,2}\.[0-9]{1,2} "#) != nil }
        guard !positions.isEmpty else { throw anadiInvalid("Keine Buchungszeile im Auszug.") }
        var regularDeposits: [AnadiPosting] = []
        var termDeposits: [AnadiPosting] = []
        var removals: [AnadiPosting] = []
        var regularInterest: [AnadiPosting] = []
        var termInterest: [AnadiPosting] = []
        var printedCredits = Decimal.zero
        var printedDebits = Decimal.zero
        for (offset, index) in positions.enumerated() {
            try Task.checkCancellation()
            let row = try anadiOne(
                rows[index], "^(\(anadiDay)) (.+?) (\(anadiDay)) (\(anadiNumber)-?)$", "Buchungszeile")
            let date = try anadiDate(row[1] + "." + year)
            let signed = try anadiAmount(row[4])
            guard date > openDate, date <= closeDate, signed != 0 else {
                throw anadiInvalid("Buchungsdatum oder -betrag liegt außerhalb des Auszugs.")
            }
            if signed > 0 { printedCredits += signed } else { printedDebits += signed }
            let next = offset + 1 < positions.count ? positions[offset + 1] : rows.endIndex
            let details = rows[(index + 1)..<next].joined(separator: "\n")

            if row[2] == "Abschluss", signed > 0 {
                let gross = try anadiAmount(anadiOne(details, "(?i)^Habenzinsen (\(anadiNumber))$", "Habenzinsen")[1])
                let tax = try anadiTax(details)
                guard gross - (tax ?? 0) == signed else { throw anadiInvalid("Zinsabschluss und Steuer stimmen nicht überein.") }
                regularInterest.append(AnadiPosting(
                    date: date, amount: signed, note: "Abschluss " + row[3] + "." + year, units: anadiTaxUnits(tax)))
            } else if let maturity = regexFirst(row[2], #"^ABRECHNUNG ZU KONTO ([0-9]+)$"#), signed > 0 {
                let principal = try anadiPrincipal(details)
                _ = try anadiOne(details, "^Habenzinsen$", "Festgeld-Zinsübersicht")
                let gross = try anadiAmount(anadiOne(
                    details, "^AB [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9.,]+% (\(anadiNumber))$", "Festgeldzins")[1])
                let tax = try anadiTax(details)
                let net = gross - (tax ?? 0)
                guard principal > 0, net > 0, principal + net == signed else {
                    throw anadiInvalid("Festgeldrückzahlung und Nettozins stimmen nicht mit dem Eingang überein.")
                }
                let note = "Abrechnung zu Konto: " + maturity[1]
                termDeposits.append(AnadiPosting(date: date, amount: principal, note: note))
                termInterest.append(AnadiPosting(date: date, amount: net, note: note, units: anadiTaxUnits(tax)))
            } else if signed < 0, row[2].hasPrefix("ONLINE-FESTGELD / KONTO ") {
                guard try anadiPrincipal(details) == -signed else {
                    throw anadiInvalid("Festgeldanlage und Kontobelastung stimmen nicht überein.")
                }
                removals.append(AnadiPosting(date: date, amount: -signed, note: row[2]))
            } else if signed < 0, row[2].hasPrefix("IBAN: ") {
                removals.append(AnadiPosting(date: date, amount: -signed, note: row[2]))
            } else if signed > 0, !row[2].hasPrefix("Abschluss"), !row[2].hasPrefix("ABRECHNUNG ZU KONTO"),
                !row[2].hasPrefix("ONLINE-FESTGELD"), !row[2].hasPrefix("IBAN: ")
            {
                let note = try anadiOptional(details, #"^(IBAN: \S.*)$"#, "Überweisungsreferenz")?[1]
                regularDeposits.append(AnadiPosting(date: date, amount: signed, note: note))
            } else {
                throw anadiInvalid("Unbekannte Buchungsart oder falsches Vorzeichen.")
            }
        }
        guard credits == printedCredits, debits == printedDebits else {
            throw anadiInvalid("Buchungszeilen stimmen nicht mit den Auszugssummen überein.")
        }
        // This order follows the original transaction blocks.
        for (type, postings) in [
            ("DEPOSIT", regularDeposits + termDeposits),
            ("REMOVAL", removals),
            ("INTEREST", regularInterest + termInterest),
        ] {
            for posting in postings {
                try appendImportTransaction(
                    &result, context, type: type, date: posting.date,
                    amount: decimalString(posting.amount), currency: "EUR", units: posting.units, note: posting.note)
            }
        }
    } catch {
        result = ImportPreview(source: anadiSource)
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func anadiPrincipal(_ details: String) throws -> Decimal {
    try anadiAmount(anadiOne(details, "^VERANLAGUNGSBETRAG (\(anadiNumber))$", "Veranlagungsbetrag")[1])
}

private func anadiTax(_ details: String) throws -> Decimal? {
    let taxes = regexMatches(details, "(?i)^KESt ", options: .anchorsMatchLines)
    guard !taxes.isEmpty else { return nil }
    guard taxes.count == 1 else { throw anadiInvalid("Steuer ist mehrfach vorhanden.") }
    return try anadiAmount(anadiOne(details, "(?i)^KESt (\(anadiNumber))-$", "Kapitalertragsteuer")[1])
}

private func anadiTaxUnits(_ tax: Decimal?) -> [TransactionUnit] {
    tax.map { [TransactionUnit(type: "TAX", amount: decimalString($0), currency: "EUR")] } ?? []
}

private func anadiAmount(_ raw: String) throws -> Decimal {
    if raw.hasSuffix("-") {
        return try -decimalValue(importNumber(String(raw.dropLast()), locale: "de", precision: 2))
    }
    return decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func anadiDate(_ raw: String) throws -> String {
    let parts = raw.split(separator: ".")
    guard parts.count == 3, let day = Int(parts[0]), let month = Int(parts[1]) else {
        throw anadiInvalid("Ungültiges Datum.")
    }
    return try importDate(String(parts[2]) + String(format: "-%02d-%02d", month, day))
}

private func anadiOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try anadiOptional(text, pattern, label) else { throw anadiInvalid("\(label) fehlt.") }
    return row
}

private func anadiOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count <= 1 else { throw anadiInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func anadiInvalid(_ message: String) -> PortfolioIOError {
    .invalid(anadiSource + ": " + message)
}
