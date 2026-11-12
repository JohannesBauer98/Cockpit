import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement types based on AkfBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let akfSource = "akf bank GmbH & Co KG"
private let akfTable = "Nr. Valuta / Buchungstag Buchungstext EUR"
private let akfDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let akfMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let akfRow = "^([0-9]{2}) (\(akfDay)) / (\(akfDay)) (.+?) (-?\(akfMoney))$"
private let akfDepositLabels: Set<String> = ["Gutschrift", "SEPA Gutschrift", "SEPA Gutschrift Bank"]
private let akfTaxLabels = ["Abgeltungssteuer", "Solidaritätszuschlag", "Kirchensteuer"]

private struct AkfPosting {
    let type: String
    let date: String
    let bookingDate: String
    var amount: Decimal
    let note: String
    var units: [TransactionUnit] = []
}

private func akfLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

func isAkfBankDocument(_ raw: String) -> Bool {
    raw.contains(akfSource) && akfLines(raw).contains { $0.hasPrefix("Nr. Valuta / Buchungstag Buchungstext ") }
}

func parseAkfBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: akfSource)
    do {
        guard raw.contains(akfSource) else { throw akfInvalid("Absender fehlt.") }
        let lines = akfLines(raw)
        let tables = lines.indices.filter { lines[$0].hasPrefix("Nr. Valuta / Buchungstag Buchungstext ") }
        guard tables.count == 1, lines[tables[0]] == akfTable else {
            throw akfInvalid("EUR-Buchungstabelle fehlt oder ist mehrdeutig.")
        }
        let table = tables[0]
        let openings = lines[..<table].indices.filter {
            regexFirst(lines[$0], "^alter Saldo zum \(akfDay)(?: |$)") != nil
        }
        let closings = lines[(table + 1)...].indices.filter {
            regexFirst(lines[$0], "(?:^| )neuer Saldo zum \(akfDay)$") != nil
        }
        guard openings.count == 1, closings.count == 1 else {
            throw akfInvalid("Anfangs- und Endsaldo sind nicht eindeutig.")
        }
        let close = closings[0]
        let openingBalance = try akfBalance(lines[(openings[0] + 1)..<table])
        let closingBalance = try akfBalance(lines[(close + 1)..<min(close + 4, lines.count)])
        let rows = lines[(table + 1)..<close]
        let positions = rows.indices.filter { regexFirst(rows[$0], #"^[0-9]{2} [0-9]"#) != nil }
        guard !positions.isEmpty else { throw akfInvalid("Keine Buchungen gefunden.") }

        var balance = openingBalance
        var deposits: [AkfPosting] = []
        var removals: [AkfPosting] = []
        var interest: [AkfPosting] = []
        var pendingTaxIndex: Int?
        for (offset, index) in positions.enumerated() {
            try Task.checkCancellation()
            guard let row = regexFirst(rows[index], akfRow), Int(row[1]) == offset + 1 else {
                throw akfInvalid("Buchungszeile oder laufende Nummer ist unvollständig.")
            }
            let date = try importDate(row[2])
            let booking = try importDate(row[3])
            let amount = try akfAmount(row[5])
            guard amount != 0 else { throw akfInvalid("Buchungsbetrag ist null.") }
            balance += amount
            let next = offset + 1 < positions.count ? positions[offset + 1] : rows.endIndex
            let details = rows[(index + 1)..<next].filter { !$0.isEmpty }

            if akfDepositLabels.contains(row[4]), amount > 0 {
                deposits.append(AkfPosting(type: "DEPOSIT", date: date, bookingDate: booking, amount: amount, note: row[4]))
                pendingTaxIndex = nil
            } else if ["Kontoabschluss", "Kontoabschluß"].contains(row[4]) {
                if amount > 0 {
                    let note = try akfInterestNote(details)
                    interest.append(AkfPosting(type: "INTEREST", date: date, bookingDate: booking, amount: amount, note: note))
                    pendingTaxIndex = interest.indices.last
                } else {
                    guard let taxIndex = pendingTaxIndex, interest[taxIndex].date == date,
                        interest[taxIndex].bookingDate == booking,
                        let label = details.first,
                        let taxKind = akfTaxLabels.firstIndex(where: { label == $0 || label.hasPrefix($0 + " ") }),
                        interest[taxIndex].units.count == taxKind,
                        interest[taxIndex].amount + amount > 0
                    else { throw akfInvalid("Steuer ist nicht eindeutig einem gleichdatierten Zinsabschluss zugeordnet.") }
                    interest[taxIndex].amount += amount
                    interest[taxIndex].units.append(
                        TransactionUnit(type: "TAX", amount: decimalString(-amount), currency: "EUR"))
                }
            } else if amount < 0, row[4].contains("berweisung") || row[4] == "Festgeld Anlage" || row[4] == "Sparkonto Kündigung" {
                guard let first = details.first else { throw akfInvalid("Beschreibung der Belastung fehlt.") }
                let type = first == "Gebühren" || first.hasPrefix("Gebühren ") ? "FEES" : "REMOVAL"
                removals.append(AkfPosting(type: type, date: date, bookingDate: booking, amount: -amount, note: row[4]))
                pendingTaxIndex = nil
            } else {
                throw akfInvalid("Unbekannte Buchungsart oder falsches Vorzeichen.")
            }
        }
        guard balance == closingBalance else {
            throw akfInvalid("Anfangs-, Buchungs- und Endsaldo stimmen nicht überein.")
        }
        // PP outputs credits, debits, then interest settlements.
        for posting in deposits + removals + interest {
            try appendImportTransaction(
                &result, context, type: posting.type, date: posting.date,
                amount: decimalString(posting.amount), currency: "EUR", units: posting.units, note: posting.note)
        }
    } catch {
        result = ImportPreview(source: akfSource)
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func akfBalance(_ lines: ArraySlice<String>) throws -> Decimal {
    let values = lines.compactMap { line in
        regexFirst(line, "(?:^| )in EUR (-?\(akfMoney))$")?[1]
            // In an older two-column layout, the extractor shifts the currency line to the right.
            ?? regexFirst(line, "^(-?\(akfMoney)) netzenin EUR$")?[1]
    }
    guard values.count == 1 else { throw akfInvalid("EUR-Saldo fehlt oder ist mehrdeutig.") }
    return try akfAmount(values[0])
}

private func akfInterestNote(_ details: [String]) throws -> String {
    let periods = details.compactMap { regexFirst($0, "^v\\. (\(akfDay)) b\\. (\(akfDay))$") }
    let rates = details.compactMap { regexFirst($0, #"^Zinsen zu ([0-9]+(?:,[0-9]+)?)(?: %)?$"#) }
    guard details.contains("Habenzinsen"), periods.count == 1, rates.count == 1,
        try importDate(periods[0][1]) <= importDate(periods[0][2])
    else { throw akfInvalid("Zinszeitraum und Zinssatz fehlen oder sind widersprüchlich.") }
    return periods[0][1] + " - " + periods[0][2] + " (" + rates[0][1] + " %)"
}

private func akfAmount(_ raw: String) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func akfInvalid(_ reason: String) -> PortfolioIOError {
    .invalid("akf bank: " + reason)
}
