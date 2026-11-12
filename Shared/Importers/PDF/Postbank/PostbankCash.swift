import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Semantics and layouts: PP0.90.0 PostbankPDFExtractor, advance tax / SEPA statement.
import Foundation
import PortfolioCore

func appendPostbankAdvanceTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    func rows(_ pattern: String) -> [[String]] { regexMatches(text, pattern, options: .anchorsMatchLines) }
    guard rows("^Vorabpauschale$").count == 1,
          rows("^St.ck WKN ISIN$").count == 1,
          rows("^\(pdfNumber) [A-Z0-9]{6} [A-Z]{2}[A-Z0-9]{9}[0-9]$").count == 1,
          let position = regexFirst(text, "(?m)^St.ck WKN ISIN\\n(\(pdfNumber)) ([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9])\\n([^\\n]+)\\nVorabpauschale Jahreswert .* ([A-Z]{3}) Kalenderjahr ([0-9]{4})$") else {
        throw PortfolioIOError.invalid("Postbank-Vorabpauschale: genau eine vollständige Wertpapierposition erwartet")
    }
    guard rows("^(?:Kontoauszug|Wertpapier Abrechnung|Abrechnung:|Dividendengutschrift|Ertragsgutschrift|Aussch.ttung Investmentfonds|Zinsgutschrift|Kupongutschrift).*$").isEmpty else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: gemischte Dokumentarten werden nicht teilweise übernommen") }
    let shares = try importNumber(position[1], locale: "de"), currency = try importCurrency(position[5])
    guard decimalValue(shares) > 0, rows("^Vorabpauschale Jahreswert .*$").count == 1 else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: ungültige oder mehrdeutige Position") }
    if let target = context.accountCurrency, target != currency { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Kontowährung passt nicht") }
    let bases = rows("^KESt-pflichtige Vorabpauschale (\(pdfNumber)) ([A-Z]{3})$")
    guard !bases.isEmpty, bases.count <= 2 else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Steuerbasis fehlt oder ist mehrdeutig") }
    let basis = try pdfAmount(bases[0][1])
    for row in bases { guard row[2] == currency, try pdfAmount(row[1]) == basis else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: widersprüchliche Steuerbasis") } }
    let charges = rows("^Belastung mit Wert (\(pdfDay)) (\(pdfNumber)) ([A-Z]{3})$")
    let taxRows = rows("^(Kapitalertragsteuer \\(KESt\\)|Solidarit.tszuschlag auf KESt) - (\(pdfNumber)) ([A-Z]{3})$")
    for line in text.components(separatedBy: "\n") {
        if (regexFirst(line, "^(?:Belastung mit Wert|KESt-pflichtige Vorabpauschale|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer|.*Quellensteuer)") != nil || regexFirst(line, " - \(pdfNumber) [A-Z]{3}$") != nil),
           !charges.contains(where: { $0[0] == line }), !bases.contains(where: { $0[0] == line }), !taxRows.contains(where: { $0[0] == line }) {
            throw PortfolioIOError.invalid("Postbank-Vorabpauschale: unbekannte oder fehlerhafte Steuer-/Belastungszeile")
        }
    }
    guard charges.count <= 1, taxRows.count <= 2 else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: doppelte Belastung oder Steuerzeile") }
    if let charge = charges.first {
        let amount = try pdfAmount(charge[2]), date = try importDate(charge[1])
        guard charge[3] == currency, decimalValue(amount) > 0, decimalValue(basis) > 0,
              taxRows.count == 2, Set(taxRows.map { $0[1] }).count == 2 else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Belastung und Steueraufteilung fehlen oder widersprechen sich") }
        var total = Decimal.zero
        for row in taxRows { guard row[3] == currency else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Fremdwährungssteuer ungeklärt") }; total += decimalValue(try pdfAmount(row[2])) }
        guard total == decimalValue(amount) else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Steuerbetrag stimmt nicht mit Belastung überein") }
        let confirmations = rows("^Wir belasten den Betrag von (\(pdfNumber)) ([A-Z]{3}) Ihrem Konto .+\\.$")
        guard confirmations.count == 1, confirmations[0][2] == currency, try pdfAmount(confirmations[0][1]) == amount else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Zahlungsbestätigung fehlt oder widerspricht Belastung") }
        let security = try importSecurity(&result, context, name: position[4], isin: position[3], wkn: position[2], currency: currency)
        try appendImportTransaction(&result, context, type: "TAXES", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id)
    } else {
        guard basis == "0", taxRows.isEmpty, rows("^Wir belasten .*$").isEmpty else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: positive Steuerbasis ohne belegte Belastung") }
        let dates = rows("^([0-9]{1,2})\\. ([A-Za-zÄÖÜäöüß]+) ([0-9]{4})$")
        let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        guard dates.count == 1, let month = months.firstIndex(of: dates[0][2]) else { throw PortfolioIOError.invalid("Postbank-Vorabpauschale: Dokumentdatum für steuerfreien Beleg fehlt") }
        let date = try importDate(String(format: "%02d.%02d.%@", Int(dates[0][1])!, month + 1, dates[0][3]))
        let reason = "Vorabpauschale ohne Steuerbelastung: keine Buchung und keine neue Wertpapieranlage."
        result.skippedItems = [ImportSkippedItem(reason: reason, date: date, amount: "0", currency: currency, shares: shares, isin: position[3])]
        result.warnings.append("Übersprungen: " + reason)
    }
}

func appendPostbankCashStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    func rows(_ pattern: String) -> [[String]] { regexMatches(text, pattern, options: .anchorsMatchLines) }
    let periods = rows("^Kontoauszug vom (\(pdfDay)) bis (\(pdfDay))$")
    guard periods.count == 1, rows("^Kontoauszug.*$").count == 1 else { throw PortfolioIOError.invalid("Postbank: nur modernes SEPA-Kontoauszugsfragment unterstützt; alter/mehrdeutiger Auszug bleibt gesperrt") }
    guard rows("^(?:Vorabpauschale|Wertpapier Abrechnung|Abrechnung:|Dividendengutschrift|Ertragsgutschrift|Aussch.ttung Investmentfonds|Zinsgutschrift|Kupongutschrift).*$").isEmpty else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: gemischte Dokumentarten werden nicht teilweise übernommen") }
    let start = try importDate(periods[0][1]), end = try importDate(periods[0][2]), year = String(end.prefix(4))
    guard start <= end, start.prefix(4) == end.prefix(4) else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: Jahreswechsel benötigt eigene Datumszuordnung") }
    let headers = rows("^[0-9]+ ([0-9]+) ([0-9]+) [A-Za-z]{2}(?: ?[0-9]){18,20} ([A-Z]{3}) [+-] \(pdfNumber)$")
    guard headers.count == 1, rows("^Buchung Valuta Vorgang Soll Haben$").count == 1 else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: genau ein Seiten-/Kontokopf erwartet") }
    let currency = try importCurrency(headers[0][3])
    var deposits: [Transaction] = [], removals: [Transaction] = []
    let lines = text.components(separatedBy: "\n")
    for index in lines.indices {
        let line = lines[index]
        guard regexFirst(line, "^[0-9]{2}\\.[0-9]{2}\\.") != nil else {
            if regexFirst(line, " [+-] \(pdfNumber)$") != nil && !headers.contains(where: { $0[0] == line }) {
                throw PortfolioIOError.invalid("Postbank-Kontoauszug: Geldzeile ohne eindeutige Buchungszuordnung")
            }
            continue
        }
        guard let row = regexFirst(line, "^([0-9]{2}\\.[0-9]{2}\\.) ([0-9]{2}\\.[0-9]{2}\\.) (SEPA Überweisung|SEPA Lastschrifteinzug) von ([+-]) (\(pdfNumber))$"),
              index + 1 < lines.count, let years = regexFirst(lines[index + 1], "^([0-9]{4}) ([0-9]{4})(?: .*)?$"), years[1] == year, years[2] == year else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: unbekannte Buchungszeile oder abweichende Jahreszuordnung") }
        let date = try importDate(row[1] + year), valueDate = try importDate(row[2] + year), amount = try pdfAmount(row[5])
        guard date >= start, date <= end, valueDate.prefix(4) == year, decimalValue(amount) > 0,
              row[3] != "SEPA Lastschrifteinzug" || row[4] == "-" else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: Buchungsdatum, Betrag oder Richtung ungültig") }
        var one = ImportPreview(source: "Postbank")
        try appendImportTransaction(&one, context, type: row[4] == "+" ? "DEPOSIT" : "REMOVAL", date: date, amount: amount, currency: currency, note: row[3])
        if row[4] == "+" { deposits += one.transactions } else { removals += one.transactions }
    }
    guard !deposits.isEmpty || !removals.isEmpty else { throw PortfolioIOError.invalid("Postbank-Kontoauszug: keine vollständigen unterstützten Buchungen") }
    result.transactions += deposits + removals
    result.warnings.append("SEPA-Kontoauszugsfragment: nur die sichtbaren Buchungen auf Seite \(headers[0][1]) von \(headers[0][2]); kein vollständiger Auszugs- oder Saldoabgleich. Einzelabrechnungen nicht doppelt übernehmen.")
}
