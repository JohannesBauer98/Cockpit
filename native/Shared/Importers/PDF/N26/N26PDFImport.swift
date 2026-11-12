import ImportKit
// SPDX-License-Identifier: EPL-1.0
// N26 account statements: PP 0.90.0 N26BankAGPDFExtractor.
import Foundation
import PortfolioCore

func isN26Document(_ text: String) -> Bool {
    let normalized = text.precomposedStringWithCanonicalMapping
    let issuer = regexFirst(normalized, "^N26 Bank (?:AG|SE) \\| Voltairestraße 8, 10179 Berlin, Deutschland", options: .anchorsMatchLines) != nil
    let activityIssuer = regexFirst(normalized, "^IBAN: [A-Za-z0-9]+ • BIC: NTSBDEB1XXX$", options: .anchorsMatchLines) != nil
    let statement = regexFirst(normalized, "^(?:Vorläufiger )?Kontoauszug(?: .*)?$", options: .anchorsMatchLines) != nil
    let activity = regexFirst(normalized, "^Kontoaktivität$", options: .anchorsMatchLines) != nil
    return (issuer && (statement || activity)) || (activity && activityIssuer)
}

func parseN26PDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let text = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    var result = ImportPreview(source: "N26 Bank")
    do {
        guard isN26Document(text) else { throw PortfolioIOError.invalid("N26-Kontoauszug nicht erkannt") }
        let lines = text.components(separatedBy: "\n")
        let periodPattern = "^([0-9]{2}\\.[0-9]{2}\\.[0-9]{4}) bis [0-9]{2}\\.[0-9]{2}\\.[0-9]{4}$"
        let entryPattern = "^(.+) ([0-9]{2}\\.[0-9]{2}\\.[0-9]{4}) ([+-])([0-9.,]+)€$"
        for line in lines {
            if regexFirst(line, "^.+ [0-9]{2}\\.[0-9]{2}\\.[0-9]{4} [+-][0-9.,]+\\s*(?:[A-Za-z]{3}|[^€0-9.,\\s])$") != nil {
                throw PortfolioIOError.invalid("N26-Buchung in anderer Währung wird nicht unterstützt")
            }
            guard let entry = regexFirst(line, entryPattern) else { continue }
            if ["Zinsertrag", "Abgeltungssteuer", "Solidaritätszuschlag"].contains(entry[1]) { continue }
            let amount = try pdfAmount(entry[4])
            if decimalValue(amount) == 0 { continue }
            try appendImportTransaction(&result, context, type: entry[3] == "+" ? "DEPOSIT" : "REMOVAL", date: importDate(entry[2]), amount: amount, currency: "EUR")
        }
        let interestLines = lines.filter { regexFirst($0, "^Zinsertrag [0-9]{2}\\.[0-9]{2}\\.[0-9]{4} \\+[0-9.,]+€$") != nil }
        let starts = lines.indices.filter { regexFirst(lines[$0], periodPattern) != nil }
        var sections: [(String, String, String, [TransactionUnit])] = []
        for (offset, start) in starts.enumerated() {
            let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
            let block = Array(lines[start..<end])
            guard let interestLine = block.firstIndex(where: { regexFirst($0, "^Zinsertrag \\+[0-9.,]+€$") != nil }),
                  block.dropFirst(interestLine + 1).contains(where: { regexFirst($0, "^Gesamt \\+[0-9.,]+€$") != nil }) else { continue }
            let interest = regexFirst(block[interestLine], "^Zinsertrag \\+([0-9.,]+)€$")!
            let grossTotals = block.dropFirst(interestLine + 1).compactMap { regexFirst($0, "^Gesamt \\+([0-9.,]+)€$") }
            guard grossTotals.count == 1, try pdfAmount(grossTotals[0][1]) == pdfAmount(interest[1]) else {
                throw PortfolioIOError.invalid("N26-Zinssumme stimmt nicht mit dem Zinsertrag überein")
            }
            let before = Array(block[..<interestLine])
            let taxRows = before.compactMap { regexFirst($0, "^(Abgeltungssteuer|Solidarit.tszuschlag) -([0-9.,]+)€$") }
            let units = try taxRows.map { TransactionUnit(type: "TAX", amount: try pdfAmount($0[2]), currency: "EUR") }
            let totalRow = before.last(where: { regexFirst($0, "^(?:Gesamt|Steuern?) -?[0-9.,]+€$") != nil })
            guard let totalRow, let tax = regexFirst(totalRow, "^(?:Gesamt|Steuern?) -?([0-9.,]+)€$") else { throw PortfolioIOError.invalid("N26-Zinssteuer fehlt") }
            let taxTotal = decimalValue(try pdfAmount(tax[1])), sum = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
            guard taxTotal == sum else { throw PortfolioIOError.invalid("N26-Zinssteuer und Einzelbeträge stimmen nicht überein") }
            let gross = decimalValue(try pdfAmount(interest[1])), net = gross - taxTotal
            guard net >= 0 else { throw PortfolioIOError.invalid("N26-Zinssteuer übersteigt Bruttozins") }
            let day = regexFirst(lines[start], periodPattern)![1]
            sections.append((day, decimalString(net), interest[1], units))
        }
        guard sections.count <= 1 else { throw PortfolioIOError.invalid("Mehrere N26-Zinsabschnitte sind nicht eindeutig") }
        if let section = sections.first {
            let dated = interestLines.compactMap { regexFirst($0, "^Zinsertrag ([0-9]{2}\\.[0-9]{2}\\.[0-9]{4}) \\+([0-9.,]+)€$") }
            guard dated.count == 1, dated[0][1] == section.0,
                  try pdfAmount(dated[0][2]) == pdfAmount(section.2) else {
                throw PortfolioIOError.invalid("N26-Zinsbuchung und Zinsübersicht stimmen nicht überein")
            }
            if section.1 != "0" { try appendImportTransaction(&result, context, type: "INTEREST", date: importDate(section.0), amount: section.1, currency: "EUR", units: section.3) }
        } else if !interestLines.isEmpty && sections.isEmpty {
            throw PortfolioIOError.invalid("N26-Zinsübersicht fehlt oder ist nicht lesbar")
        }
        if result.transactions.isEmpty { throw PortfolioIOError.invalid("Keine unterstützten N26-Buchungen") }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}
