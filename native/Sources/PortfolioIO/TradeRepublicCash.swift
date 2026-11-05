// SPDX-License-Identifier: EPL-1.0
// Originalregeln: PP 0.90.0 TradeRepublicPDFExtractor (Zinsen und Steuerkorrekturen).
import Foundation
import PortfolioCore

func appendTradeRepublicInterest(_ raw: String, context: ImportContext, result: inout ImportPreview) throws {
    var localized = raw
    for (label, normalized) in [("FACTURE - INTÉRÊTS", "ABRECHNUNG - ZINSEN"), ("JUSTIFICANTE - INTERÉS", "ABRECHNUNG - ZINSEN"), ("Base fiscale", "Besteuerungsgrundlage"), ("Base imponible", "Besteuerungsgrundlage"), ("Cash Interest", "Cash Zinsen"), ("Espèces Intérêts", "Cash Zinsen"), ("Liquidità Interessi", "Cash Zinsen"), ("Efectivo Interés", "Cash Zinsen"), ("COMPTABILISATION", "BUCHUNG"), ("CONTABILIDAD", "BUCHUNG"), ("PAGAMENTO", "BUCHUNG"), ("Total ", "Gesamt ")] { localized = localized.replacingOccurrences(of: label, with: normalized) }
    let text = localized.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    guard !text.contains("Steuerkorrektur für Rechnung") else { throw PortfolioIOError.invalid("Überarbeitete Zinsabrechnung benötigt Zuordnung zur ursprünglichen Buchung") }
    let booking = try pdfMatch(text, "^(?:IBAN|VERRECHNUNGSKONTO).*\\n\\S+ (\(pdfDay)) (\(pdfNumber)) ([A-Z]{3})$", "Zinsgutschrift")
    let date = try importDate(booking[1]), code = try importCurrency(booking[3]), settlement = decimalValue(try pdfAmount(booking[2]))
    guard !booking[2].hasPrefix("-") else { throw PortfolioIOError.invalid("Negative Zinsgutschrift benötigt eigene Regel") }
    let lines = text.components(separatedBy: "\n")
    let headings = lines.indices.filter { regexFirst(lines[$0], "^ABRECHNUNG(?: - (?:ZINSEN|DIVIDENDE))?$") != nil }
    var blocks: [String] = []
    for start in headings {
        let end = lines.indices.first { $0 > start && (headings.contains($0) || lines[$0] == "BUCHUNG") } ?? lines.endIndex
        blocks.append(lines[(start + 1)..<end].joined(separator: "\n"))
    }
    if blocks.isEmpty { blocks = [text] }
    var imported = Decimal.zero
    for block in blocks {
        let nets = regexMatches(block, "^(?:Gesamt|GESAMT) (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
        guard nets.count <= 1 || headings.isEmpty else { throw PortfolioIOError.invalid("Mehrere Summen in einem Zinsabschnitt") }
        let net = headings.isEmpty ? settlement : decimalValue(try pdfAmount(required(nets.first?[1], "Abschnittssumme")))
        if let row = nets.first { guard row[2] == code else { throw PortfolioIOError.invalid("Zinsabschnitt in anderer Währung") } }
        var units: [TransactionUnit] = []
        for row in regexMatches(block, "^(Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|Zinsabschlagsteuer|Retención IRPF|Prélèvements sociaux|Impôt sur le revenu des personnes physiques) (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines) {
            guard row[3] == code else { throw PortfolioIOError.invalid("Zinssteuer in anderer Währung") }
            let tax = try pdfAmount(row[2]); if tax != "0" { units.append(TransactionUnit(type: "TAX", amount: tax, currency: code)) }
        }
        let taxes = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let basis = regexFirst(block, "^(?:Besteuerungsgrundlage|Zwischensumme) (\(pdfNumber)) \(code)$", options: .anchorsMatchLines)
        if let basis { guard decimalValue(try pdfAmount(basis[1])) - taxes == net else { throw PortfolioIOError.invalid("Zins-/Steuerabgleich fehlgeschlagen") } }
        else {
            let cash = regexMatches(block, "^Cash Zinsen .* (\(pdfNumber)) \(code)$", options: .anchorsMatchLines)
            guard !cash.isEmpty, try cash.reduce(Decimal.zero, { $0 + decimalValue(try pdfAmount($1[1])) }) - taxes == net else { throw PortfolioIOError.invalid("Zinsgrundlage nicht vollständig erkannt") }
        }
        try appendImportTransaction(&result, context, type: "INTEREST", date: date, amount: decimalString(net), currency: code, units: units, note: "Trade Republic · Zinsabrechnung")
        imported += net
    }
    guard imported == settlement else { throw PortfolioIOError.invalid("Zinsabschnitte stimmen nicht mit der Kontogutschrift überein") }
}

func appendTradeRepublicTaxCorrection(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let booking = try pdfMatch(text, "^VERRECHNUNGSKONTO (?:WERTSTELLUNG|DATUM DER ZAHLUNG) BETRAG\\n\\S+ (\(pdfDay)) (\(pdfNumber)) ([A-Z]{3})$", "Steuerbuchung")
    let code = try importCurrency(booking[3]), amount = try pdfAmount(booking[2]), date = try importDate(booking[1])
    let totals = regexMatches(text, "^GESAMT (\(pdfNumber)) \(code)$", options: .anchorsMatchLines)
    guard totals.count == 1, try pdfAmount(totals[0][1]) == amount, totals[0][1].hasPrefix("-") == booking[2].hasPrefix("-") else { throw PortfolioIOError.invalid("Steuerkorrektur stimmt nicht mit Kontobuchung überein") }
    let position = try pdfMatch(text, "^(.+?) (\(pdfNumber)) Stk\\.\\n([^\\n]+)\\nISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$", "Steuerwertpapier")
    let shares = try importNumber(position[2], locale: "de")
    var units: [TransactionUnit] = [], securityCurrency = code
    if let fx = regexFirst(text, "^Zwischensumme (\(pdfNumber)) ([A-Z]{3})\\nZwischensumme (\(pdfNumber)) \(code)/([A-Z]{3}) (\(pdfNumber)) \(code)$", options: .anchorsMatchLines) {
        guard fx[2] == fx[4], try pdfAmount(fx[5]) == amount else { throw PortfolioIOError.invalid("Steuer-FX widersprüchlich") }
        let quoted = decimalValue(try importNumber(fx[3], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Steuerwechselkurs") }
        securityCurrency = fx[2]
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: amount, currency: code, forexAmount: try pdfAmount(fx[1]), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
    }
    let security = try importSecurity(&result, context, name: position[1] + " " + position[3], isin: position[4], currency: securityCurrency)
    try appendImportTransaction(&result, context, type: booking[2].hasPrefix("-") ? "TAXES" : "TAX_REFUND", date: date, amount: amount, currency: code, shares: shares, securityID: security.id, units: units, note: "Trade Republic · Steuerkorrektur")
}

func appendTradeRepublicTaxStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    if text.contains("AUSSCHÜTTUNG / AUSSCHÜTTUNGSGLEICHER ERTRAG") {
        let rows = regexMatches(text, "^([A-Z]{2}[A-Z0-9]{9}[0-9]) \\| (.+?) (\(pdfNumber)) €$", options: .anchorsMatchLines)
        guard rows.count == 1 else { throw PortfolioIOError.invalid("Ausschüttungsgleicher Ertrag benötigt genau eine Steuerzeile") }
        let row = rows[0], signed = decimalValue(try importNumber(row[3], locale: "de", precision: 2))
        let date = try importDate(pdfMatch(text, "^DATUM (\(pdfDay))$", "Steuerdatum")[1])
        let security = try importSecurity(&result, context, name: row[2], isin: row[1], currency: "EUR")
        try appendImportTransaction(&result, context, type: signed < 0 ? "TAXES" : "TAX_REFUND", date: date, amount: decimalString(abs(signed)), currency: "EUR", securityID: security.id, note: "Trade Republic · ausschüttungsgleicher Ertrag")
        return
    }
    let booking = try pdfMatch(text, "^VERRECHNUNGSKONTO (?:VALUTA|WERTSTELLUNG|DATUM DER ZAHLUNG) BETRAG\\n\\S+ (\(pdfDay)) (\(pdfNumber))(?: ([A-Z]{3}))?$", "Steuerbuchung")
    let signed = decimalValue(try importNumber(booking[2], locale: "de", precision: 2)), date = try importDate(booking[1])
    let rows = regexMatches(text, "^(?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|Erstattung US-Quellensteuer)(?: Optimierung)? (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
    let currencies = Set(rows.map { $0[2] })
    guard !rows.isEmpty, currencies.count == 1, let code = currencies.first,
          booking[3].isEmpty || booking[3] == code,
          try rows.reduce(Decimal.zero, { $0 + decimalValue(try importNumber($1[1], locale: "de", precision: 2)) }) == signed else { throw PortfolioIOError.invalid("Steuerzeilen stimmen nicht mit Kontobuchung überein") }
    let totals = regexMatches(text, "^GESAMT (\(pdfNumber))(?: \(code))?$", options: .anchorsMatchLines)
    guard !totals.isEmpty, try totals.allSatisfy({ decimalValue(try importNumber($0[1], locale: "de", precision: 2)) == signed }) else { throw PortfolioIOError.invalid("Steuersumme widersprüchlich") }
    var security: Security?, shares = "0"
    if let position = regexFirst(text, "^(.+?) (\(pdfNumber)) Stk\\. (\(pdfNumber)) ([A-Z]{3})\\n([^\\n]+)\\nISIN: ([A-Z]{2}[A-Z0-9]{9}[0-9])$", options: .anchorsMatchLines) {
        security = try importSecurity(&result, context, name: position[1] + " " + position[5], isin: position[6], currency: position[4])
        shares = try importNumber(position[2], locale: "de")
    } else if regexFirst(text, "\\b[A-Z]{2}[A-Z0-9]{9}[0-9]\\b") != nil { throw PortfolioIOError.invalid("Steuer-Wertpapierzuordnung unvollständig") }
    try appendImportTransaction(&result, context, type: signed < 0 ? "TAXES" : "TAX_REFUND", date: date, amount: decimalString(abs(signed)), currency: code, shares: shares, securityID: security?.id, note: "Trade Republic · Steuerabrechnung")
}
