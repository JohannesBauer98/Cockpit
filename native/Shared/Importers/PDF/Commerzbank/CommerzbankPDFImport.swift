import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Booking/layout semantics: PP 0.90.0 CommerzbankPDFExtractor, independently ported to Swift.
import Foundation
import PortfolioCore

private func cbCompact(_ text: String) -> String { text.replacingOccurrences(of: "[\\s_]+", with: "", options: .regularExpression) }
func isCommerzbankDocument(_ text: String) -> Bool {
    text.components(separatedBy: .newlines).contains { let line = cbCompact($0); return line == "COMMERZBANK" || line == "CommerzbankAG" }
}

func parseCommerzbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Commerzbank AG")
    do {
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }
        let compact = lines.map(cbCompact), text = compact.joined(separator: "\n")
        let headings = compact.filter { $0 == "Wertpapierkauf" || $0 == "Wertpapierverkauf" || $0.hasPrefix("Dividendengutschrift") || $0.hasPrefix("Ertragsgutschrift") || $0.hasPrefix("SteuerlicheBehandlung:") }
        guard headings.count == 1 else { throw PortfolioIOError.invalid("Commerzbank: genau eine Einzelabrechnung erwartet; kombinierte Abrechnungen benötigen den gemeinsamen Import") }
        guard !text.localizedCaseInsensitiveContains("storno") else { throw PortfolioIOError.invalid("Commerzbank-Storno benötigt die ursprüngliche Buchung") }
        if headings[0].hasPrefix("SteuerlicheBehandlung:") { try appendCommerzbankTax(lines, compact: compact, context: context, result: &result); return result }
        let trade = headings[0].hasPrefix("Wertpapier"), type = trade ? (headings[0] == "Wertpapierverkauf" ? "SELL" : "BUY") : "DIVIDENDS"
        let settlement = regexMatches(text, "^.*[A-Z]{3}[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}([A-Z]{3})([0-9.,]+)$", options: .anchorsMatchLines)
        guard settlement.count == 1 else { throw PortfolioIOError.invalid("Commerzbank-Kontobetrag nicht eindeutig") }
        let currency = settlement[0][1]
        var amount = try pdfAmount(settlement[0][2]), units: [TransactionUnit] = []
        let name: String, wkn: String, isin: String?, shares: String, securityCurrency: String, date: String
        var gross: Decimal, quotedRate: Decimal? = nil, forexGross: Decimal? = nil
        if trade {
            guard let index = compact.firstIndex(where: { $0.hasPrefix("Wertpapier-BezeichnungWertpapierkennnummer") || $0.hasPrefix("WertpapierBezeichnungWertpapierkennnummer") }), index + 2 < lines.count else { throw PortfolioIOError.invalid("Commerzbank-Wertpapierblock fehlt") }
            let securityLine = try pdfMatch(lines[index + 1], "^(.+?) ((?:[A-Z0-9]\\s*){6})$", "WKN")
            name = securityLine[1] + " " + lines[index + 2]; wkn = cbCompact(securityLine[2]); isin = nil
            let position = try pdfMatch(text, "^(?:Summe)?St\\.([0-9.,]+)([A-Z]{3})([0-9.,]+)(?:([A-Z]{3})([0-9.,]+))?(?:Netto)?$", "Stückzahl")
            shares = try importNumber(position[1], locale: "de"); securityCurrency = position[2]
            let day = try pdfMatch(text, "^Gesch.ftstag:([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})", "Geschäftstag")[1]
            let time = regexFirst(text, "^([0-9]{2}:[0-9]{2})St\\.", options: .anchorsMatchLines)?[1] ?? regexFirst(text, "^Handelszeit:([0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)?[1]
            date = try importDate(day + (time.map { " " + $0 } ?? ""))
            guard securityCurrency == currency else { throw PortfolioIOError.invalid("Commerzbank-Handelswährung benötigt gesonderten FX-Nachweis") }
            if let row = regexFirst(text, "^Kurswert:([A-Z]{3})([0-9.,]+)$", options: .anchorsMatchLines) { guard row[1] == currency else { throw PortfolioIOError.invalid("Abweichende Kurswertwährung") }; gross = decimalValue(try pdfAmount(row[2])) }
            else { guard position[4] == currency, !position[5].isEmpty else { throw PortfolioIOError.invalid("Summierter Kurswert fehlt") }; gross = decimalValue(try pdfAmount(position[5])) }
        } else {
            guard let index = compact.firstIndex(where: { regexFirst($0, "^per[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}") != nil }), index + 2 < lines.count else { throw PortfolioIOError.invalid("Commerzbank-Ertragsposition fehlt") }
            let first = try pdfMatch(lines[index], "^p\\s*e\\s*r\\s+[0-9\\s]+\\.[0-9\\s]+\\.[0-9\\s]+ (.+?) ((?:[A-Z0-9]\\s*){6})$", "Ertrags-WKN")
            let second = try pdfMatch(lines[index + 1], "^S\\s*T\\s*K\\s+([0-9.,\\s]+) (.+?) ((?:[A-Z0-9]\\s*){12})$", "Ertrags-ISIN")
            name = first[1] + " " + second[2]; wkn = cbCompact(first[2]); isin = cbCompact(second[3]); shares = try importNumber(second[1], locale: "de")
            securityCurrency = try pdfMatch(text, "^([A-Z]{3})[0-9.,]+(?:Dividende|Aussch.ttung)", "Ertragswährung")[1]
            date = try importDate(pdfMatch(text, "^zahlbarab([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})", "Zahltag")[1])
            let displayed = try pdfMatch(text, "^Bruttobetrag:([A-Z]{3})([0-9.,]+)$", "Ertragsbrutto")
            guard displayed[1] == securityCurrency else { throw PortfolioIOError.invalid("Abweichende Bruttowährung") }
            forexGross = decimalValue(try pdfAmount(displayed[2]))
            if securityCurrency != currency {
                let rate = try pdfMatch(text, "^zumDevisenkurs:\(currency)/\(securityCurrency)([0-9.,]+)\(currency)[0-9.,]+$", "Devisenkurs")
                quotedRate = decimalValue(try importNumber(rate[1], locale: "de", precision: 10)); guard quotedRate! > 0 else { throw PortfolioIOError.invalid("Ungültiger Devisenkurs") }
            }
            // Original PP only adds back the explicit unspaced withholding-tax layout.
            if let withholding = regexFirst(lines.joined(separator: "\n"), "^[0-9.,]+ % Quellensteuer ([A-Z]{3}) ([0-9.,]+) -$", options: .anchorsMatchLines) {
                let withheld = decimalValue(try pdfAmount(withholding[2]))
                if withholding[1] == currency { amount = decimalString(decimalValue(amount) + withheld) }
                else { guard withholding[1] == securityCurrency, let rate = quotedRate else { throw PortfolioIOError.invalid("Quellensteuer-FX fehlt") }; amount = decimalString(decimalValue(amount) + rounded(withheld * rounded(1 / rate, scale: 10))) }
            } else if text.contains("Quellensteuer") && regexFirst(text, "^[0-9.,]+%Quellensteuer", options: .anchorsMatchLines) != nil { throw PortfolioIOError.invalid("Commerzbank-Quellensteuerlayout benötigt die gemeinsame Steuerbehandlung; kein unvollständiges Ertragsbrutto übernommen") }
            gross = quotedRate.map { rounded(forexGross! * rounded(1 / $0, scale: 10)) } ?? forexGross!
        }
        let feeLabels = "(?:FremdeSpesen|fremdeSpesen|Spesen|Provision|Gesamtprovision|Sockelbetrag|Umschreibeentgelt|Transaktionsentgelt|Xetra-Entgelt|Minimumprovision|VariableB.rsenspesen|Clearstream-Entgelt)"
        for row in regexMatches(text, "^(?:[0-9.,]+%)?\(feeLabels):?([A-Z]{3})([0-9.,]+)-?$", options: .anchorsMatchLines) {
            let fee = try pdfAmount(row[2])
            if row[1] == currency { units.append(TransactionUnit(type: "FEE", amount: fee, currency: currency)) }
            else { guard row[1] == securityCurrency, let rate = quotedRate else { throw PortfolioIOError.invalid("Gebühren-FX fehlt") }; let inverse = rounded(1 / rate, scale: 10); units.append(TransactionUnit(type: "FEE", amount: decimalString(rounded(decimalValue(fee) * inverse)), currency: currency, forexAmount: fee, forexCurrency: securityCurrency, exchangeRate: decimalString(inverse))) }
        }
        if let row = regexFirst(text, "^IndemKurswertsind([0-9.,]+)%AusgabeaufschlagderBankenthalten", options: .anchorsMatchLines) {
            let percent = decimalValue(try importNumber(row[1], locale: "de")); let fee = rounded(gross * percent / (100 + percent)); guard percent >= 0 else { throw PortfolioIOError.invalid("Negativer Ausgabeaufschlag") }
            units.append(TransactionUnit(type: "FEE", amount: decimalString(fee), currency: currency)); gross -= fee
        }
        let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        // Original fixGrossValue keeps the displayed foreign gross within PP Unit tolerance.
        // Only cent rounding is accepted here; larger unexplained adjustments are rejected.
        if quotedRate != nil, abs(gross - decimalValue(amount) - charges) <= Decimal(string: "0.01")! { gross = decimalValue(amount) + charges }
        guard gross + (type == "BUY" ? charges : -charges) == decimalValue(amount) else { throw PortfolioIOError.invalid("Commerzbank-Brutto-/Nettoabgleich fehlgeschlagen; Kosten oder Steuerbehandlung nicht vollständig aufgelöst") }
        if let rate = quotedRate, let foreign = forexGross {
            let tx = Transaction(id: "preview", ownerType: "account", ownerId: context.accountId, type: type, date: date, amount: amount, currency: currency, shares: shares, units: units)
            let unit = try buildGrossValueUnit(transaction: tx, forexAmount: decimalString(foreign), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / rate, scale: 10)))
            units.append(unit)
            // PP creates one gross unit in the FX section and another in the explicit withholding section.
            if regexFirst(lines.joined(separator: "\n"), "^[0-9.,]+ % Quellensteuer [A-Z]{3} [0-9.,]+ -$", options: .anchorsMatchLines) != nil { units.append(unit) }
        }
        let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: securityCurrency)
        // Like PP's shared SecurityCache, an already established security currency wins.
        // A tax document read first can establish account currency before the FX statement.
        if security.currency == currency {
            units.removeAll { $0.type == "GROSS_VALUE" }
            units = units.map { unit in var value = unit; value.forexAmount = nil; value.forexCurrency = nil; value.exchangeRate = nil; return value }
        } else if security.currency != securityCurrency { throw PortfolioIOError.invalid("Vorhandene Wertpapierwährung passt nicht zum belegten Commerzbank-Wechselkurs") }
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Commerzbank · Einzelabrechnung vor separater Steuerbehandlung")
        result.commerzbank = CommerzbankImportMetadata(kind: trade ? .trade : .dividend, primaryTransactionId: result.transactions[0].id)
        result.warnings.append("Commerzbank stellt die Steuerbehandlung separat bereit. Diese Einzelabrechnung enthält den Original-Vorsteuerbetrag; vor Übernahme mit der zugehörigen Steuerabrechnung und dem Konto abgleichen.")
    } catch { result.errors.append(error.localizedDescription) }
    return result
}

private func appendCommerzbankTax(_ lines: [String], compact: [String], context: ImportContext, result: inout ImportPreview) throws {
    let text = compact.joined(separator: "\n")
    let position = try pdfMatch(lines.joined(separator: "\n"), "^Stk\\. ?-?([0-9.,]+) (.+?), WKN / ISIN: ((?:[A-Z0-9]\\s*){6}) / ((?:[A-Z0-9]\\s*){12})$", "Steuer-Wertpapierposition")
    let date = try importDate(pdfMatch(text, "^SteuerlicheBehandlung:.*vom([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})", "Steuerdatum")[1])
    let before = try pdfMatch(text, "^ZuIhren(?:Gunsten|Lasten)vorSteuern:([A-Z]{3})-?([0-9.,]+)(?:([A-Z]{3})-?([0-9.,]+))?$", "Betrag vor Steuern")
    let currency = before[3].isEmpty ? before[1] : before[3]
    let beforeAmount = decimalValue(try pdfAmount(before[4].isEmpty ? before[2] : before[4]))
    let assessment = try pdfMatch(text, "^Steuerbemessungsgrundlage(vorVerlustverrechnung)?(?:\\([0-9]+\\))?([A-Z]{3})(-?)([0-9.,]+)$", "Steuerbemessungsgrundlage")
    let type: String, amount: Decimal
    var taxGrossAmount: String?
    if let refund = regexFirst(text, "^erstatteteSteuern([A-Z]{3})([0-9.,]+)$", options: .anchorsMatchLines) {
        guard refund[1] == currency else { throw PortfolioIOError.invalid("Abweichende Steuererstattungswährung") }
        type = "TAX_REFUND"; amount = decimalValue(try pdfAmount(refund[2]))
    } else {
        let tax = try pdfMatch(text, "^abgef.hrteSteuern([A-Z]{3})-?([0-9.,]+)(?:([A-Z]{3})-?([0-9.,]+))?$", "Abgeführte Steuer")
        guard (tax[3].isEmpty ? tax[1] : tax[3]) == currency else { throw PortfolioIOError.invalid("Abweichende Steuerwährung") }
        let deducted = decimalValue(try pdfAmount(tax[4].isEmpty ? tax[2] : tax[4]))
        var basis = decimalValue(try pdfAmount(assessment[4]))
        if assessment[2] != currency {
            let rate = decimalValue(try importNumber(pdfMatch(text, "^UmrechnungenzumDevisenkurs([0-9.,]+)$", "Steuerumrechnung")[1], locale: "de", precision: 10))
            guard rate > 0, assessment[2] == before[1], !before[3].isEmpty else { throw PortfolioIOError.invalid("Steuerumrechnung nicht eindeutig") }
            basis = rounded(basis * rounded(1 / rate, scale: 10))
        }
        let correction = beforeAmount > 0 && basis > beforeAmount && assessment[3] != "-" ? basis - beforeAmount : 0
        type = "TAXES"; amount = deducted + correction
        if assessment[1].isEmpty || correction > 0 { taxGrossAmount = decimalString(beforeAmount + correction) }
    }
    guard amount > 0 else { throw PortfolioIOError.invalid("Commerzbank-Steuermitteilung ohne Steuerbetrag: Original-PP benötigt keine separate Buchung") }
    let security = try importSecurity(&result, context, name: position[2], isin: cbCompact(position[4]), wkn: cbCompact(position[3]), currency: currency)
    guard security.currency == currency || before[3].isEmpty else { throw PortfolioIOError.invalid("Commerzbank-Steuerumrechnung zu vorhandener Fremdwährungskennung benötigt zusätzliche geprüfte Bruttoeinheiten") }
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount), currency: currency, shares: importNumber(position[1], locale: "de"), securityID: security.id, note: "Commerzbank · separate Steuerbehandlung")
    result.commerzbank = CommerzbankImportMetadata(kind: .tax, primaryTransactionId: result.transactions[0].id, taxGrossAmount: taxGrossAmount)
    result.warnings.append("Separate Commerzbank-Steuerbuchung: nur zusätzlich zur passenden Einzelabrechnung vor Steuern übernehmen, nicht neben einer bereits steuerbereinigten Buchung.")
}
