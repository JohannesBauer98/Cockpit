import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Native rules derived from PP0.90.0 DeutscheBankPDFExtractor; original JAR comparison in reference/deutschebank.*.
import Foundation
import PortfolioCore

func isDeutscheBankDocument(_ text: String) -> Bool {
    let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
    let issuer = "^(?:Deutsche Bank (?:AG|Privat- und Gesch.ftskunden AG)|DB Privat- und Firmenkundenbank AG)$"
    let preamble = "^(?:`{3}|`{3}PDFBox Version:.*|PDFBox Version:.*|PDF Auth?or:.*|PDF Autor:.*|Portfolio Performance Version:.*|System:.*|-{5,})$"
    let headerLine = lines.prefix(12).first { !$0.isEmpty && regexFirst($0, preamble) == nil }
    let header = headerLine.map { regexFirst($0, issuer) != nil } ?? false
    let legal = regexFirst(text, "Umsatzsteuer ID Nr\\.: Deutsche Bank (?:AG|Privat- und Gesch.ftskunden AG)") != nil
    let otherIssuer = regexFirst(text, "^\\s*(?:Postbank(?: AG| - eine Niederlassung der Deutsche Bank AG)?|N26 Bank (?:AG|SE)(?: .*?)?|Trade Republic Bank GmbH|Commerzbank AG|ING-DiBa AG|comdirect bank AG)\\s*$", options: .anchorsMatchLines) != nil
    if otherIssuer && !legal {
        let firstIssuer = lines.first { regexFirst($0, issuer) != nil || regexFirst($0, "^(?:Postbank|N26 Bank|Trade Republic Bank|Commerzbank AG|ING-DiBa AG|comdirect bank AG)") != nil }
        return firstIssuer.map { regexFirst($0, issuer) != nil } ?? false
    }
    return header || legal
}

func parseDeutscheBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let text = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    var result = ImportPreview(source: "Deutsche Bank")
    do {
        guard isDeutscheBankDocument(text) else { throw PortfolioIOError.invalid("Deutsche-Bank-Absender fehlt") }
        guard regexFirst(text, "^\\s*(?:Postbank(?: AG| - eine Niederlassung der Deutsche Bank AG)?|N26 Bank (?:AG|SE)(?: .*?)?|Trade Republic Bank GmbH|Commerzbank AG|ING-DiBa AG|comdirect bank AG)\\s*$", options: .anchorsMatchLines) == nil else { throw PortfolioIOError.invalid("Deutsche Bank: gemischte Bankabsender benötigen getrennte Belege") }
        guard regexFirst(text, "(?i)\\b(?:Storno|Stornierung|Korrekturabrechnung)\\b") == nil else { throw PortfolioIOError.invalid("Deutsche Bank: Storno/Korrektur benötigt Originalzuordnung") }
        if regexFirst(text, "^Kontoauszug(?: vom .*)?$", options: .anchorsMatchLines) != nil {
            try appendDeutscheBankStatement(text, context: context, result: &result)
        } else if regexFirst(text, "^Ihr (?:db AnsparPlan|Verm.gensSparplan) - Abrechnung", options: .anchorsMatchLines) != nil {
            throw PortfolioIOError.invalid("Deutsche Bank: Sparplan-Stückkurs, Sparrate und Original-Aufschlagsberechnung sind noch nicht widerspruchsfrei zugeordnet")
        } else if regexFirst(text, "^Vorabpauschale$", options: .anchorsMatchLines) != nil {
            try appendDeutscheBankAdvance(text, context: context, result: &result)
        } else if regexFirst(text, "^Abrechnung: (?:Kauf|Verkauf|Zeichnung) von Wertpapieren(?: / Zusammenfassung von Teilausführungen)?$", options: .anchorsMatchLines) != nil {
            try appendDeutscheBankTrade(text, context: context, result: &result)
        } else if regexFirst(text, "^(?:Dividenden|Ertrags|Kupon)gutschrift$", options: .anchorsMatchLines) != nil {
            try appendDeutscheBankIncome(text, context: context, result: &result)
        } else { throw PortfolioIOError.invalid("Deutsche Bank: Dokumenttyp nicht unterstützt") }
        let allowedCurrencies: Set<String> = ["EUR", "USD", "CAD"]
        guard result.transactions.allSatisfy({ allowedCurrencies.contains($0.currency) }) && result.securities.allSatisfy({ allowedCurrencies.contains($0.currency) }) && (result.skippedItems ?? []).allSatisfy({ allowedCurrencies.contains($0.currency) }) else { throw PortfolioIOError.invalid("Deutsche Bank: Währung außerhalb der originalgeprüften EUR/USD/CAD-Teilmenge") }
        guard !result.transactions.isEmpty || !(result.skippedItems ?? []).isEmpty else { throw PortfolioIOError.invalid("Deutsche Bank: keine Buchung oder belegte Auslassung") }
    } catch {
        result.transactions = []; result.securities = []; result.skippedItems = nil
        result.errors.append(error.localizedDescription)
    }
    return result
}

func dbOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let matches = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard matches.count == 1 else { throw PortfolioIOError.invalid("Deutsche Bank: \(label) fehlt oder ist mehrdeutig") }
    return matches[0]
}
func dbAmount(_ value: String) throws -> String { try importNumber(value, locale: "de", precision: 2) }
func dbCurrencySecurity(_ security: Security, _ currency: String) throws {
    guard security.currency == currency else { throw PortfolioIOError.invalid("Deutsche Bank: vorhandene Wertpapierwährung widerspricht dem Beleg") }
}

private func appendDeutscheBankTrade(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let headings = regexMatches(text, "^Abrechnung: (Kauf|Verkauf|Zeichnung) von Wertpapieren(?: / Zusammenfassung von Teilausführungen)?$", options: .anchorsMatchLines)
    let summary = text.contains("/ Zusammenfassung von Teilausführungen")
    guard !headings.isEmpty, Set(headings.map { $0[1] }).count == 1, summary || headings.count == 1 else { throw PortfolioIOError.invalid("Deutsche Bank: mehrere Handelsabschnitte") }
    let kind = headings[0][1]
    guard !text.contains("Ausgabeaufschlag") && !text.contains("Preisnachlass") else { throw PortfolioIOError.invalid("Deutsche Bank: Original-Fondsaufschlag berücksichtigt die Stückmenge nicht; geschützte Zuordnung") }
    let names = Set(regexMatches(text, "^[0-9]{3} [0-9]+ [0-9]{2} (.+?)(?: [0-9]/[0-9]{1,2})?$", options: .anchorsMatchLines).map { $0[1] })
    guard names.count == 1, let securityName = names.first else { throw PortfolioIOError.invalid("Deutsche Bank: widersprüchliche Wertpapiernamen auf den Belegseiten") }
    let nominal = try dbOne(text, "^WKN ([A-Z0-9]{6}) Nominal (?:(ST|[A-Z]{3}) )?([0-9.,]+)$", "Nominalposition")
    let identifier = try dbOne(text, "^ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9]) (?:Kurs ([A-Z]{3}) [0-9.,]+|Mischkurs \\(([A-Z]{3})\\) [0-9.,]+|Kurs [0-9.,]+ %)$", "ISIN/Kurs")
    let bond = !nominal[2].isEmpty && nominal[2] != "ST"
    let securityCurrency = bond ? nominal[2] : (!identifier[2].isEmpty ? identifier[2] : identifier[3])
    guard !securityCurrency.isEmpty else { throw PortfolioIOError.invalid("Deutsche Bank: Kurswährung fehlt") }
    let shares = decimalString(decimalValue(try importNumber(nominal[3], locale: "de")) / (bond ? 100 : 1))
    let grossRow = try dbOne(text, "^Kurswert ([A-Z]{3}) ([0-9.,]+)$", "Kurswert"), currency = grossRow[1]
    let amounts = regexMatches(text, "^Buchung auf Kontonummer .*?([A-Z]{3}) ([0-9.,]+)$", options: .anchorsMatchLines)
    let total = regexMatches(text, "^Gesamtbetrag\\n([A-Z]{3}) ([0-9.,]+)$", options: .anchorsMatchLines)
    guard amounts.count <= 1, total.count <= 1, let net = total.first ?? amounts.first else { throw PortfolioIOError.invalid("Deutsche Bank: Nettobetrag fehlt oder ist mehrdeutig") }
    if let other = amounts.first { guard other[1] == net[1], try dbAmount(other[2]) == dbAmount(net[2]) else { throw PortfolioIOError.invalid("Deutsche Bank: Gesamtbetrag und Kontobuchung widersprechen sich; Original lässt Kontoumrechnung aus") } }
    guard net[1] == currency, securityCurrency == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Handels-FX benötigt eigenen belegten Bruttokurs") }
    let amount = try dbAmount(net[2]), gross = try dbAmount(grossRow[2])
    if summary {
        let rows = regexMatches(text, "^([0-9]{2}:[0-9]{2}) MEZ [0-9]+ ([0-9]+) [0-9.,]+ ([0-9.,]+) ([0-9.,]+)$", options: .anchorsMatchLines)
        guard !rows.isEmpty, try rows.reduce(Decimal.zero, { $0 + decimalValue(try importNumber($1[2], locale: "de")) }) == decimalValue(shares), try rows.reduce(Decimal.zero, { $0 + decimalValue(try dbAmount($1[3])) }) == decimalValue(gross), try rows.reduce(Decimal.zero, { $0 + decimalValue(try dbAmount($1[4])) }) == decimalValue(amount) else { throw PortfolioIOError.invalid("Deutsche Bank: Teilausführungen stimmen nicht mit Zusammenfassung überein") }
    }
    var note = regexFirst(text, "^(Belegnummer [0-9]+ / [0-9]+)", options: .anchorsMatchLines)?[1]
    let execution: [String]
    if let day = regexFirst(text, "^Schlusstag (\(pdfDay)) .*$", options: .anchorsMatchLines) {
        let time = regexFirst(text, "^([0-9]{2}:[0-9]{2}) MEZ [0-9]+ [0-9]{3} [0-9.,]+ [0-9.,]+ [0-9.,]+$", options: .anchorsMatchLines)?[1] ?? "00:00"
        execution = [day[0],day[1],time]
    } else { execution = try dbOne(text, "^Belegnummer .* Schlusstag(?:/-zeit [^ ]+)? (\(pdfDay))(?: /)?(?: ([0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?$", "Handelsdatum") }
    let date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
    var coupon = Decimal.zero
    if let interest = regexFirst(text, "^(Zinsen .* [0-9]+ Zinstage?) ([A-Z]{3}) ([0-9.,]+)$", options: .anchorsMatchLines) {
        guard interest[2] == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Stückzinswährung widerspricht Handel") }
        coupon = decimalValue(try dbAmount(interest[3])); note = (note.map { $0 + " | " } ?? "") + interest[1] + ": " + interest[3] + " " + currency
    }
    var units = try deutscheBankTaxes(text, currency: currency)
    units += try deutscheBankFees(text, currency: currency)
    let costs = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }, type = kind == "Verkauf" ? "SELL" : "BUY"
    guard decimalValue(gross) + coupon + (type == "BUY" ? costs : -costs) == decimalValue(amount) else { throw PortfolioIOError.invalid("Deutsche Bank: Handelsbrutto und Kosten stimmen nicht mit Netto überein") }
    let security = try importSecurity(&result, context, name: securityName, isin: identifier[1], wkn: nominal[1], currency: securityCurrency)
    try dbCurrencySecurity(security, securityCurrency)
    try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: note)
}

private func appendDeutscheBankIncome(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    _ = try dbOne(text, "^(?:Dividenden|Ertrags|Kupon)gutschrift$", "Ertragsart")
    let p = try dbOne(text, "^([0-9.,]+) (?:([A-Z]{3}) )?([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9])\\n([^\\n]+)$", "Ertragsposition")
    let currencySecurity = p[2].isEmpty ? try dbOne(text, "^(?:Dividende|Aussch.ttung) pro St.ck [0-9.,]+ ([A-Z]{3}).*$", "Ertragswährung")[1] : p[2]
    let shares = decimalString(decimalValue(try importNumber(p[1], locale: "de")) / (p[2].isEmpty ? 1 : 100))
    let net = try dbOne(text, "^Gutschrift mit Wert (\(pdfDay)) ([0-9.,]+) ([A-Z]{3})$", "Ertragsnetto")
    let amount = try dbAmount(net[2]), currency = net[3], date = try importDate(net[1])
    try deutscheBankConfirmTransfer(text, amount: amount, currency: currency)
    let g = try dbOne(text, "^Bruttoertrag ([0-9.,]+) ([A-Z]{3})(?: ([0-9.,]+) ([A-Z]{3}))?$", "Bruttoertrag")
    let gross: String
    var units: [TransactionUnit] = []
    if g[3].isEmpty {
        guard g[2] == currency else { throw PortfolioIOError.invalid("Deutsche Bank: fehlender ausgewiesener Bruttogegenwert") }
        gross = try dbAmount(g[1])
    } else {
        guard g[2] == currencySecurity, g[4] == currency, currencySecurity != currency else { throw PortfolioIOError.invalid("Deutsche Bank: mehrdeutige Bruttowährung") }
        gross = try dbAmount(g[3])
        let rate = try dbOne(text, "^Umrechnungskurs ([A-Z]{3}) zu ([A-Z]{3}) ([0-9.,]+)$", "Umrechnungskurs")
        guard rate[1] == currencySecurity, rate[2] == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Kursrichtung widerspricht Ertrag") }
        let fx = try DeutscheBankFX(rate[3]), foreign = try dbAmount(g[1])
        guard abs(decimalValue(fx.convert(foreign)) - decimalValue(gross)) <= Decimal(string: "0.01")! else { throw PortfolioIOError.invalid("Deutsche Bank: Kurs und gedruckte Bruttobeträge widersprechen sich") }
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreign, forexCurrency: currencySecurity, exchangeRate: fx.inverse))
    }
    units += try deutscheBankTaxes(text, currency: currency)
    units += try deutscheBankFees(text, currency: currency)
    let costs = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard decimalValue(gross) - costs == decimalValue(amount) else { throw PortfolioIOError.invalid("Deutsche Bank: Original-Steuerzuordnung oder Bruttokorrektur widerspricht gedrucktem Ertrag") }
    let security = try importSecurity(&result, context, name: p[5], isin: p[4], wkn: p[3], currency: currencySecurity)
    try dbCurrencySecurity(security, currencySecurity)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units)
    if let ex = regexFirst(text, "^Ursprungsland .* Ex-Tag (\(pdfDay))", options: .anchorsMatchLines) { result.transactions[result.transactions.count - 1].exDate = try importDate(ex[1]) }
}

func deutscheBankConfirmTransfer(_ text: String, amount: String, currency: String) throws {
    for row in regexMatches(text, "^Wir (?:.berweisen|belasten) den Betrag von ([0-9.,]+) ([A-Z]{3}).*$", options: .anchorsMatchLines) {
        guard row[2] == currency, try dbAmount(row[1]) == amount else { throw PortfolioIOError.invalid("Deutsche Bank: wiederholter Auszahlungs-/Belastungsbetrag widerspricht Netto") }
    }
}

private func appendDeutscheBankAdvance(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    _ = try dbOne(text, "^Vorabpauschale$", "Vorabpauschalenabschnitt")
    let p = try dbOne(text, "^([0-9.,]+) ([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9])\\n([^\\n]+)\\nVorabpauschale Jahreswert .* [0-9.,]+ ([A-Z]{3}).*$", "Vorabpauschalenposition")
    let shares = try importNumber(p[1], locale: "de"), currency = p[5]
    let debits = regexMatches(text, "^Belastung mit Wert (\(pdfDay)) ([0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines)
    guard debits.count <= 1 else { throw PortfolioIOError.invalid("Deutsche Bank: mehrere Steuerbelastungen") }
    if let debit = debits.first {
        guard debit[3] == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Steuerwährung widerspricht Position") }
        let amount = try dbAmount(debit[2]), units = try deutscheBankTaxes(text, currency: currency)
        guard decimalValue(amount) > 0, units.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(amount) else { throw PortfolioIOError.invalid("Deutsche Bank: Steuerbelastung und Einzelsteuern widersprechen sich") }
        try deutscheBankConfirmTransfer(text, amount: amount, currency: currency)
        let security = try importSecurity(&result, context, name: p[4], isin: p[3], wkn: p[2], currency: currency)
        try dbCurrencySecurity(security, currency)
        try appendImportTransaction(&result, context, type: "TAXES", date: importDate(debit[1]), amount: amount, currency: currency, shares: shares, securityID: security.id)
    } else {
        let zeros = regexMatches(text, "^KESt-pflichtige Vorabpauschale ([0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines)
        guard !zeros.isEmpty, try zeros.allSatisfy({ try dbAmount($0[1]) == "0" && $0[2] == currency }), try deutscheBankTaxes(text, currency: currency).isEmpty else { throw PortfolioIOError.invalid("Deutsche Bank: Vorabpauschale ohne eindeutige Nullsteuer") }
        let stamp = try dbOne(text, "^([0-9]{1,2})\\. ([\\p{L}]+) ([0-9]{4})$", "Belegdatum")
        let months = ["Januar":1,"Februar":2,"März":3,"April":4,"Mai":5,"Juni":6,"Juli":7,"August":8,"September":9,"Oktober":10,"November":11,"Dezember":12]
        guard let month = months[stamp[2]] else { throw PortfolioIOError.invalid("Deutsche Bank: Monatsname nicht erkannt") }
        let date = try importDate(String(format: "%04d-%02d-%02d", Int(stamp[3])!, month, Int(stamp[1])!))
        let reason = "Original-PP überspringt diese steuerfreie Vorabpauschale; keine Nullbuchung erzeugt."
        result.skippedItems = [ImportSkippedItem(reason: reason, date: date, amount: "0", currency: currency, shares: shares, isin: p[3])]; result.warnings.append(reason)
    }
}
