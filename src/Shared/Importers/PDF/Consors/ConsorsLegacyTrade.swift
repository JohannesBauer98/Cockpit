import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Rules and legacy WKN layouts based on ConsorsbankPDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

func appendConsorsLegacyTrade(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let execution = try pdfMatch(text, "(?i)^(KAUF|VERKAUF) AM (\(pdfDay))(?: UM ([0-9]{2}:[0-9]{2}:[0-9]{2}))?", "Ausführung")
    let type = execution[1].uppercased() == "KAUF" ? "BUY" : "SELL", date = try importDate(execution[2] + (execution[3].isEmpty ? "" : " " + execution[3]))
    let position = try pdfMatch(text, "^ST (\(pdfNumber)) WKN: ([A-Z0-9]{6})$", "WKN/Stückzahl"), shares = try importNumber(position[1], locale: "de")
    let lines = text.components(separatedBy: "\n"), start = lines.firstIndex(of: position[0])!
    var names: [String] = []
    for line in lines.dropFirst(start + 1) {
        if regexFirst(line, "^(?i)(Kurs|Kurswert|Preis pro Anteil|Ges\\. Preis)|^-{3,}$") != nil { break }
        if !line.isEmpty { names.append(line) }
    }
    guard !names.isEmpty else { throw PortfolioIOError.invalid("WKN-Wertpapiername fehlt") }
    let net = regexFirst(text, "(?i)^WERT \(pdfDay) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
        ?? regexFirst(text, "(?i)^([A-Z]{3}) (\(pdfNumber))\nWERT \(pdfDay)$", options: .anchorsMatchLines)
    guard let net else { throw PortfolioIOError.invalid("Legacy-Kontobetrag fehlt") }
    let code = try importCurrency(net[1]), amount = try pdfAmount(net[2])
    let grossRow = regexFirst(text, "(?i)^KURSWERT ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
        ?? regexFirst(text, "^Ges\\. Preis inkl\\. Ausgabegeb\\. \(pdfNumber) [A-Z]{3} ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard let grossRow, grossRow[1] == code else { throw PortfolioIOError.invalid("Legacy-Kurswertwährung ohne eindeutige Zuordnung") }
    var units: [TransactionUnit] = [], rebates = Decimal.zero, charges = Decimal.zero
    for line in lines {
        if let row = regexFirst(line, "(?i)^(PROVISION|COURTAGE|EIG\\. ?SPESEN|GRUNDGEBUEHR|BOERSENPLATZGEBUEHR) ([A-Z]{3}) (\(pdfNumber))$") {
            guard row[2] == code else { throw PortfolioIOError.invalid("Legacy-Gebühr ohne FX-Zuordnung") }
            let amount = try pdfAmount(row[3]); charges += decimalValue(amount)
            if amount != "0" { units.append(TransactionUnit(type: "FEE", amount: amount, currency: code)) }
        }
        if let row = regexFirst(line, "(?i)^(?:BONIFIKAT\\.|abz\\. CortalConsors Discount) \(pdfNumber) % ([A-Z]{3}) (\(pdfNumber))$") {
            guard type == "BUY", row[1] == code else { throw PortfolioIOError.invalid("Nicht unterstützte Bonifikation") }
            let amount = try pdfAmount(row[2]); rebates += decimalValue(amount)
            // PP ordnet diese historischen Ausgabeaufschlags-/Rabattzeilen als FEE zu.
            if amount != "0" { units.append(TransactionUnit(type: "FEE", amount: amount, currency: code)) }
        }
    }
    let expected = decimalValue(try pdfAmount(grossRow[2])) + (type == "BUY" ? charges - rebates : -charges)
    guard expected == decimalValue(amount) else { throw PortfolioIOError.invalid("Legacy-Brutto-/Nettoabgleich fehlgeschlagen") }
    let security = try importSecurity(&result, context, name: names.joined(separator: " "), isin: nil, wkn: position[2], currency: code)
    try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: code, shares: shares, securityID: security.id, units: units, note: "Consorsbank · historische Wertpapierabrechnung")
    result.warnings.append("Historisches WKN-Format ohne ISIN; Wertpapierzuordnung anhand WKN prüfen.")
}
