import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Standalone Swift implementation of documented INGDiBa and Dkb income rules from PP 0.90.0.
import Foundation
import PortfolioCore

func appendGermanBankDividend(_ text: String, bank: String, context: ImportContext, result: inout ImportPreview) throws {
    let isin = try pdfISIN(text), name: String, shares: String, date: String, currency: String, securityCurrency: String, amount: String
    var gross: String, units: [TransactionUnit] = [], rate: Decimal?
    if bank == "ING" {
        name = try pdfMatch(text, "^Wertpapierbezeichnung (.+)$", "Wertpapiername")[1]
        shares = try ingNominalShares(text)
        date = try importDate(pdfMatch(text, "^Valuta (\(pdfDay))$", "Valuta")[1])
        let value = try pdfMatch(text, "^Brutto ([A-Z]{3}) (\(pdfNumber))$", "Bruttoertrag"), net = try pdfMatch(text, "^Gesamtbetrag zu Ihren Gunsten ([A-Z]{3}) (\(pdfNumber))$", "Nettoertrag")
        securityCurrency = value[1]; currency = net[1]; amount = try pdfAmount(net[2]); gross = try pdfAmount(value[2])
        if securityCurrency != currency {
            let quoted = decimalValue(try importNumber(pdfMatch(text, "^Umg\\. z\\. Dev\\.-Kurs \\((\(pdfNumber))\\) \(currency) ", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
            rate = rounded(1 / quoted, scale: 10); let foreign = gross; gross = decimalString(rounded(decimalValue(gross) * rate!))
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate!)))
        }
        for line in text.components(separatedBy: "\n") {
            if let row = regexFirst(line, "^(Kapitalertragsteuer|KapSt anteilig|Solidarit.tszuschlag|Kirchensteuer).*? ([A-Z]{3}) (\(pdfNumber))$") {
                guard row[2] == currency else { throw PortfolioIOError.invalid("Steuerwährung abweichend") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[3]), currency: currency))
            } else if let row = regexFirst(line, "^QuSt \(pdfNumber) ?% \(currency) (\(pdfNumber))$") { units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[1]), currency: currency))
            } else if let row = regexFirst(line, "^QuSt .*?\\(\(currency) (\(pdfNumber))\\) [A-Z]{3} ") { units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[1]), currency: currency)) }
        }
    } else {
        let position = try dkbPosition(text, isin: isin); name = position.name; shares = position.shares
        date = try importDate(pdfMatch(text, "Den Betrag buchen wir mit (?:Wertstellung|Valuta) (\(pdfDay))", "Wertstellung")[1])
        let nets = regexMatches(text, "^Ausmachender Betrag (\(pdfNumber))[+-]? ([A-Z]{3})$", options: .anchorsMatchLines)
        guard nets.count == 1 else { throw PortfolioIOError.invalid("Mehrere Ertragsabrechnungen benötigen eigene Zuordnung") }
        amount = try pdfAmount(nets[0][1]); currency = nets[0][2]
        let value = try pdfMatch(text, "^(?:Dividendengutschrift(?: nach . 27 KStG)?|Aussch.ttung|Zinsertrag|Kurswert) (\(pdfNumber))[+-]? ([A-Z]{3})(?: (\(pdfNumber))[+-]? ([A-Z]{3}))?$", "Bruttoertrag")
        securityCurrency = value[2]; let foreign = try pdfAmount(value[1]); gross = foreign
        if securityCurrency != currency {
            let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \(currency) / \(securityCurrency) (\(pdfNumber))", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
            rate = rounded(1 / quoted, scale: 10); gross = try value[3].isEmpty ? decimalString(rounded(decimalValue(foreign) * rate!)) : pdfAmount(value[3])
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate!)))
        }
        for line in text.components(separatedBy: "\n") {
            if let row = regexFirst(line, "^(Kapitalertragsteuer|KapSt anteilig|Solidarit.tszuschlag|Kirchensteuer).*? (\(pdfNumber))- ([A-Z]{3})$") {
                guard row[3] == currency else { throw PortfolioIOError.invalid("Steuerwährung abweichend") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[2]), currency: currency))
            } else if let row = regexFirst(line, "^(?:Einbehaltene|Anrechenbare) Quellensteuer .* (\(pdfNumber))-? ([A-Z]{3})$") {
                if line.hasPrefix("Anrechenbare") && regexFirst(text, "^Einbehaltene Quellensteuer", options: .anchorsMatchLines) != nil { continue }
                let tax = try pdfAmount(row[1])
                if row[2] == currency { units.append(TransactionUnit(type: "TAX", amount: tax, currency: currency)) }
                else if let rate, row[2] == securityCurrency { units.append(TransactionUnit(type: "TAX", amount: decimalString(rounded(decimalValue(tax) * rate)), currency: currency, forexAmount: tax, forexCurrency: securityCurrency, exchangeRate: decimalString(rate))) }
                else { throw PortfolioIOError.invalid("Quellensteuerumrechnung fehlt") }
            }
        }
    }
    let taxes = units.filter { $0.type == "TAX" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    if let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) { gross = decimalString(decimalValue(amount) + taxes); units[index] = adjustedPDFGrossUnit(units[index], gross: gross) }
    guard decimalValue(gross) - taxes == decimalValue(amount) else { throw PortfolioIOError.invalid("Ertragsabrechnung nicht vollständig aufgelöst") }
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: bank + " · Ertragsgutschrift")
}

// Negative ING fund advance-tax statement: tax payment, not dividend with tax units.
func appendINGAdvanceTax(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let isin = try pdfISIN(text), name = try pdfMatch(text, "^Wertpapierbezeichnung (.+)$", "Wertpapiername")[1]
    let shares = try ingNominalShares(text), date = try importDate(pdfMatch(text, "^Valuta (\(pdfDay))$", "Valuta")[1])
    let net = try pdfMatch(text, "^Gesamtbetrag zu Ihren Lasten ([A-Z]{3}) - (\(pdfNumber))$", "Steuerbelastung")
    let amount = try pdfAmount(net[2]), currency = try importCurrency(net[1])
    let securityCurrency = try pdfMatch(text, "^Vorabpauschale per St.ck \(pdfNumber) ([A-Z]{3})$", "Fondswährung")[1]
    guard currency == securityCurrency else { throw PortfolioIOError.invalid("Fremdwährungs-Vorabpauschale benötigt eigene Regel") }
    let taxRows = regexMatches(text, "^(?:Kapitalertragsteuer|Kirchensteuer|Solidarit.tszuschlag).*? ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard taxRows.allSatisfy({ $0[1] == currency }) else { throw PortfolioIOError.invalid("Abweichende Steuerwährung") }
    let total = try taxRows.reduce(Decimal.zero) { $0 + decimalValue(try pdfAmount($1[2])) }
    guard total == decimalValue(amount), total > 0 else { throw PortfolioIOError.invalid("Vorabpauschale nicht vollständig aufgelöst") }
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: "TAXES", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, note: "ING · Vorabpauschale")
}
