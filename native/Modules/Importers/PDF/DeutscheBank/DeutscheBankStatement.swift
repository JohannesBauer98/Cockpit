import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 DeutscheBankPDFExtractor account-statement blocks. Visible original skips retained separately.
import Foundation
import PortfolioCore

func appendDeutscheBankStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let periods = regexMatches(text, "^Kontoauszug vom ([0-9]{2}\\.[0-9]{2}\\.([0-9]{4})) bis (\(pdfDay))$", options: .anchorsMatchLines)
    guard periods.count <= 1 else { throw PortfolioIOError.invalid("Deutsche Bank: mehrere Auszugszeiträume") }
    let period = periods.first
    if let period { _ = try importDate(period[1]); _ = try importDate(period[3]) }
    let currencies = Set(regexMatches(text, "^.*[0-9]{4} [0-9]{4} [0-9]{4} [0-9]{4} [0-9]{2} .*([A-Z]{3}) [-+] [0-9.,]+.*$", options: .anchorsMatchLines).map { $0[1] })
    guard currencies.count == 1, let currency = currencies.first else { throw PortfolioIOError.invalid("Deutsche Bank: Auszugskontowährung nicht eindeutig") }
    let lines = text.components(separatedBy: "\n"), candidates = lines.indices.filter { regexFirst(lines[$0], "^[0-9]{2}\\.[0-9]{2}\\. [0-9]{2}\\.[0-9]{2}\\. ") != nil }
    guard !candidates.isEmpty else { throw PortfolioIOError.invalid("Deutsche Bank: keine Auszugsbuchungen") }
    var fees: [(String,String)] = [], skipped: [ImportSkippedItem] = []
    for index in candidates {
        guard index + 1 < lines.count, let row = regexFirst(lines[index], "^[0-9]{2}\\.[0-9]{2}\\. ([0-9]{2}\\.[0-9]{2}\\.) (?:SEPA )?((?:Dauerauftrag|.berweisung|Lastschrifteinzug|Echtzeit.berweisung) .*|Bargeldauszahlung GAA|Kartenzahlung|Verwendungszweck/ Kundenreferenz|.bertrag \\(.berweisung\\) von) ([-+]) ([0-9.,]+)$") else { throw PortfolioIOError.invalid("Deutsche Bank: unbekannte Auszugsbuchungszeile") }
        var next = lines[index + 1], year = period?[2] ?? "", explicitYear = false
        if let y = regexFirst(next, "^[0-9]{4} ([0-9]{4}) (?:Buchung )?(.*)$") { year = y[1]; next = y[2]; explicitYear = true }
        guard !year.isEmpty, !next.isEmpty, regexFirst(next, "^[0-9]{2}\\.[0-9]{2}\\. [0-9]{2}\\.[0-9]{2}\\.") == nil else { throw PortfolioIOError.invalid("Deutsche Bank: Auszugs-Folgezeile fehlt") }
        let date = try importDate(row[1] + year), amount = try dbAmount(row[4])
        guard decimalValue(amount) > 0 else { throw PortfolioIOError.invalid("Deutsche Bank: Original markiert Nullbuchung als fehlerhaft") }
        var type = row[3] == "+" ? "DEPOSIT" : "REMOVAL", note = row[2]
        if !next.hasPrefix("Verwendungszweck") { note += " " + next }
        if note.hasPrefix("Lastschrifteinzug") { note = next }
        if note.hasPrefix("Verwendungszweck") { note = "" }
        if next.contains("Steuererstattung") { guard row[3] == "+" else { throw PortfolioIOError.invalid("Deutsche Bank: Steuererstattung als Belastung widersprüchlich") }; type = "TAX_REFUND"; note = "Steuererstattung" }
        if next == "Saldo der Abschlussposten" || next.contains("WERTPAPIER") || next.contains("DEPOT-NR:") || next.contains("STK/NOM") {
            let reason = "Original-PP überspringt die Auszugszeile mangels Wertpapier-/Steuerdetails; separaten Beleg importieren."
            skipped.append(ImportSkippedItem(reason: reason, date: date, amount: amount, currency: currency, shares: "0"))
            if next == "Saldo der Abschlussposten" {
                guard row[3] == "-", !explicitYear else { throw PortfolioIOError.invalid("Deutsche Bank: Abschlussposten mit abweichender Original-Jahreszuordnung") }
                fees.append((date,amount))
            }
            continue
        }
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, note: note.isEmpty ? nil : note)
    }
    // The original second document block appends all fee entries after deposit/removal entries.
    for (date,amount) in fees { try appendImportTransaction(&result, context, type: "FEES", date: date, amount: amount, currency: currency, note: "Saldo der Abschlussposten") }
    if !skipped.isEmpty { result.skippedItems = skipped; result.warnings.append("\(skipped.count) Auszugszeilen sind wie im Original als Skips sichtbar; erkannte Abschlussposten werden separat als Gebühren gebucht.") }
}
