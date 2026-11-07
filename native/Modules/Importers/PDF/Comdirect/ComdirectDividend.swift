import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Independent Swift port of PP 0.90.0 ComdirectPDFExtractor income sections.
import Foundation
import PortfolioCore

func appendComdirectDividend(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    guard regexMatches(text, "^(?:Dividenden|Ertrags|Zins)gutschrift(?: .*)?$", options: .anchorsMatchLines).count == 1,
          !text.contains("Steuerliche Behandlung:"), !text.contains("Ertragsthesaurierung")
    else { throw PortfolioIOError.invalid("Comdirect: genau eine Ertragsabrechnung erwartet; Thesaurierung und mehrteilige Dokumente benötigen eigene Regeln") }
    func compact(_ value: String) -> String { value.replacingOccurrences(of: "[\\s]+", with: "", options: .regularExpression) }
    let header = try pdfMatch(text, "^p *e *r +[0-9., ]+ +(.+?) +((?:[A-Z0-9] *){6})$", "Wertpapier/WKN")
    let position = try pdfMatch(text, "^((?:[A-Z] *){3}) +([0-9., ]+) +(.+?) +((?:[A-Z0-9] *){12})$", "Stückzahl/ISIN")
    let isin = compact(position[4]), wkn = compact(header[2]), notation = compact(position[1])
    let shares = decimalString(decimalValue(try importNumber(position[2], locale: "de")) / (notation == "STK" ? 1 : 100))
    let securityCurrency = notation == "STK" ? try pdfMatch(text, "^([A-Z]{3}) \(pdfNumber) (?:Dividende|Aussch.ttung) pro St.ck", "Wertpapierwährung")[1] : notation
    let net = try pdfMatch(text, "^.*(?:Verrechnung .ber Konto|Gutschrift auf Konto).*Valuta.*Zu Ihren Gunsten.*\\n.*?\\b(\(pdfDay)) ([A-Z]{3}) (\(pdfNumber))$", "Kontogutschrift")
    let date = try importDate(net[1]), code = net[2]
    var amount = decimalValue(try pdfAmount(net[3]))
    let grossRow = try pdfMatch(text, "^Bruttobetrag: \(securityCurrency) (\(pdfNumber))$", "Bruttobetrag"), foreignGross = decimalValue(try pdfAmount(grossRow[1]))
    var units: [TransactionUnit] = [], rate: Decimal?, convertedGross = foreignGross
    if code != securityCurrency {
        let quoted = decimalValue(try importNumber(pdfMatch(text, "^zum Devisenkurs: \(code)/\(securityCurrency) (\(pdfNumber))(?: \(code) \(pdfNumber))?$", "Devisenkurs")[1], locale: "de", precision: 10))
        guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
        rate = rounded(1 / quoted, scale: 10); convertedGross = rounded(foreignGross * rate!)
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(convertedGross), currency: code, forexAmount: decimalString(foreignGross), forexCurrency: securityCurrency, exchangeRate: decimalString(rate!)))
    }
    func toBase(_ value: Decimal, currency: String) throws -> Decimal {
        if currency == code { return value }
        guard currency == securityCurrency, let rate else { throw PortfolioIOError.invalid("Comdirect-Kostenwährung ohne Wechselkurs") }
        return rounded(value * rate)
    }
    func addCharge(_ value: String, currency: String, type: String) throws {
        let foreign = decimalValue(try pdfAmount(value)), base = try toBase(foreign, currency: currency)
        units.append(TransactionUnit(type: type, amount: decimalString(base), currency: code, forexAmount: currency == code ? nil : decimalString(foreign), forexCurrency: currency == code ? nil : currency, exchangeRate: currency == code ? nil : rate.map(decimalString)))
    }
    if let withholding = regexFirst(text, "^\(pdfNumber) % Quellensteuer ([A-Z]{3}) (\(pdfNumber)) -$", options: .anchorsMatchLines) {
        amount += try toBase(decimalValue(try pdfAmount(withholding[2])), currency: withholding[1])
        if let rate {
            let interim = Transaction(id: "preview", ownerType: "account", ownerId: context.accountId, type: "DIVIDENDS", date: date, amount: decimalString(amount), currency: code, shares: shares)
            // Original optional section keeps the adjusted amount when its Unit constructor
            // rejects a gross value; the valid initial gross plus later fees remains authoritative.
            if let unit = try? buildGrossValueUnit(transaction: interim, forexAmount: decimalString(foreignGross), forexCurrency: securityCurrency, exchangeRate: decimalString(rate)) { units.append(unit) }
        }
    }
    if let explicit = regexFirst(text, "^.*nicht erstattungsf.hige Quellensteuer in H.he von ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) {
        let value = decimalValue(try pdfAmount(explicit[2]))
        if let rate {
            amount -= try toBase(value, currency: explicit[1])
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: code, forexAmount: decimalString(rounded(amount / rate)), forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
        }
        try addCharge(explicit[2], currency: explicit[1], type: "TAX")
    }
    for line in text.components(separatedBy: "\n") {
        if let tax = regexFirst(line, "^.*(?:Kapitalertragsteuer|Solidarit.tszuschl\\.) auf [A-Z]{3} \(pdfNumber) ([A-Z]{3}) (\(pdfNumber)) -?$") { try addCharge(tax[2], currency: tax[1], type: "TAX") }
        if let fee = regexFirst(line, "^fremde Spesen ([A-Z]{3}) (\(pdfNumber)) -?$") { try addCharge(fee[2], currency: fee[1], type: "FEE") }
    }
    let charges = units.filter { ["FEE", "TAX"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard amount >= 0, abs(convertedGross - amount - charges) <= (rate == nil ? 0 : Decimal(string: "0.01")!) else { throw PortfolioIOError.invalid("Comdirect-Ertrag: Brutto, Kosten und Kontobetrag nicht vollständig aufgelöst") }
    let security = try importSecurity(&result, context, name: header[1] + " " + position[3], isin: isin, wkn: wkn, currency: securityCurrency)
    var preReconciliationUnits = units
    if security.currency == code {
        units.removeAll { $0.type == "GROSS_VALUE" }
        units = units.map { unit in var value = unit; value.forexAmount = nil; value.forexCurrency = nil; value.exchangeRate = nil; return value }
        preReconciliationUnits = units
    } else {
        guard security.currency == securityCurrency else { throw PortfolioIOError.invalid("Vorhandene Wertpapierwährung passt nicht zur Comdirect-Abrechnung") }
        // PP fixes only the first gross unit after all income and cost sections.
        if let first = units.firstIndex(where: { $0.type == "GROSS_VALUE" }), decimalValue(units[first].amount) != amount + charges {
            let old = units[first]
            let temporary = Transaction(id: "preview", ownerType: "account", ownerId: context.accountId, type: "DIVIDENDS", date: date, amount: decimalString(amount), currency: code, shares: shares, units: units)
            let corrected = try buildGrossValueUnit(transaction: temporary, forexAmount: old.forexAmount!, forexCurrency: old.forexCurrency!, exchangeRate: old.exchangeRate!)
            units.remove(at: first); units.append(corrected)
        }
    }
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount), currency: code, shares: shares, securityID: security.id, units: units, note: "Comdirect · Ertragsabrechnung")
    result.comdirect = BankTaxReconciliationMetadata(kind: .dividend, primaryTransactionId: result.transactions[0].id, preReconciliationUnits: preReconciliationUnits)
    if text.contains("separaten Steuermitteilung") || (units.allSatisfy { $0.type != "TAX" } && text.contains("Quellensteuer")) {
        result.warnings.append("Comdirect stellt die Steuerbehandlung separat bereit. Diese Einzelabrechnung enthält den Original-Vorsteuerbetrag; vor Übernahme mit Steuerabrechnung und Konto abgleichen.")
    }
}
