import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Native grammar derived from PP 0.90.0 ConsorsbankPDFExtractor dividend layouts.
import Foundation
import PortfolioCore

func appendConsorsDividend(_ source: String, context: ImportContext, result: inout ImportPreview) throws {
    if regexFirst(source, "^ST \(pdfNumber) WKN:", options: .anchorsMatchLines) != nil { try appendLegacyConsorsDividend(source, context: context, result: &result); return }
    var text = source
    // New PDFBox order: numeric cell immediately before its known label.
    let label = "(?:Brutto in [A-Z]{3}|Quellensteuer in [A-Z]{3}|Netto(?: in [A-Z]{3})?(?: zugunsten IBAN [^\\n]+)?)"
    if let regex = try? NSRegularExpression(pattern: "^(\(pdfNumber)) ([A-Z]{3})\\n(\(label))$", options: .anchorsMatchLines) {
        text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$3 $1 $2")
    }
    // Security rows carry a WKN immediately before the ISIN; unrelated document UUIDs do not.
    let identifiers = Set(regexMatches(text, "^.+? [A-Z0-9]{6} ([A-Z]{2}[A-Z0-9]{9}[0-9])$", options: .anchorsMatchLines).map { $0[1] })
    guard identifiers.count == 1, let isin = identifiers.first else { throw PortfolioIOError.invalid("Genau eine Consors-Wertpapierposition erwartet") }
    let securityLine = try pdfMatch(text, "^(.+?) ([A-Z0-9]{6}) \(isin)$", "Wertpapiername")
    let shares = try importNumber(pdfMatch(text, "^Bestand(?: Kupontag)?\\n(\(pdfNumber)) St.ck(?: \(pdfDay))?$", "Bestand")[1], locale: "de")
    let date = try importDate(pdfMatch(text, "^Valuta (\(pdfDay))", "Valuta")[1])
    let net = try pdfMatch(text, "^Netto (?:in [A-Z]{3} )?zugunsten IBAN .+? (\(pdfNumber)) ([A-Z]{3})$", "Nettogutschrift")
    let amount = try pdfAmount(net[1]), currency = try importCurrency(net[2])
    let firstGross = try pdfMatch(text, "^Brutto(?: in [A-Z]{3})? (\(pdfNumber)) ([A-Z]{3})$", "Bruttoertrag")
    let securityCurrency = try importCurrency(firstGross[2]), foreignGross = try pdfAmount(firstGross[1])
    let fx = regexFirst(text, "^Devisenkurs (\(pdfNumber)) ([A-Z]{3}) / ([A-Z]{3})$", options: .anchorsMatchLines)
    func exchange(_ sourceCurrency: String) throws -> Decimal {
        if sourceCurrency == currency { return 1 }
        guard let fx else { throw PortfolioIOError.invalid("Consors-Devisenkurs fehlt") }
        let value = decimalValue(try importNumber(fx[1], locale: "de")); guard value > 0 else { throw PortfolioIOError.invalid("Ungültiger Devisenkurs") }
        if sourceCurrency == fx[2] && currency == fx[3] { return rounded(1 / value, scale: 10) }
        if sourceCurrency == fx[3] && currency == fx[2] { return value }
        throw PortfolioIOError.invalid("Devisenkurs passt nicht zu den Buchungswährungen")
    }
    var units: [TransactionUnit] = []
    let gross = try pdfAmount(pdfMatch(text, "^Brutto(?: in \(currency))? (\(pdfNumber)) \(currency)$", "Brutto in Kontowährung")[1])
    if securityCurrency != currency {
        let rate = try exchange(securityCurrency)
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreignGross, forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
    }
    for line in text.components(separatedBy: "\n") {
        guard let row = regexFirst(line, "^abzgl\\. (Quellensteuer|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer|Fremde Spesen)(?: .+?)? (\(pdfNumber)) ([A-Z]{3})$") else { continue }
        let foreign = try pdfAmount(row[2]), sourceCurrency = row[3], rate = try exchange(sourceCurrency)
        let value = decimalString(rounded(decimalValue(foreign) * rate))
        units.append(TransactionUnit(type: row[1] == "Fremde Spesen" ? "FEE" : "TAX", amount: value, currency: currency, forexAmount: sourceCurrency == securityCurrency && sourceCurrency != currency ? foreign : nil, forexCurrency: sourceCurrency == securityCurrency && sourceCurrency != currency ? sourceCurrency : nil, exchangeRate: sourceCurrency == securityCurrency && sourceCurrency != currency ? decimalString(rate) : nil))
    }
    let costs = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let difference = abs(decimalValue(gross) - costs - decimalValue(amount))
    guard difference == 0 || (fx != nil && difference <= Decimal(string: "0.01")!) else { throw PortfolioIOError.invalid("Consors-Ertragsabrechnung nicht vollständig aufgelöst") }
    if difference > 0 { result.warnings.append("Consors: Fremdwährungsrundung weicht um höchstens einen Cent ab; gedruckter Nettobetrag übernommen.") }
    let security = try importSecurity(&result, context, name: securityLine[1], isin: isin, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Consorsbank · Ertragsgutschrift")
}
