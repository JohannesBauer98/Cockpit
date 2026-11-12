import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Pre-2018 WKN-only layouts from PP 0.90.0 ConsorsbankPDFExtractor.
import Foundation
import PortfolioCore

func appendLegacyConsorsDividend(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let position = try pdfMatch(text, "^ST (\(pdfNumber)) WKN: ([A-Z0-9]{6})\\n([^\\n]+)", "WKN-Position")
    let shares = try importNumber(position[1], locale: "de"), date = try importDate(pdfMatch(text, "^WERT (\(pdfDay))", "Valuta")[1])
    let conversion = regexFirst(text, "^UMGER\\.ZUM DEV\\.-KURS (\(pdfNumber)) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    let net = regexFirst(text, "^WERT \(pdfDay) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
    guard let currency = net?[1] ?? conversion?[2], let rawAmount = net?[2] ?? conversion?[3] else { throw PortfolioIOError.invalid("Nettogutschrift fehlt") }
    let amount = try pdfAmount(rawAmount), firstGross = try pdfMatch(text, "^BRUTTO ([A-Z]{3}) (\(pdfNumber))$", "Bruttoertrag")
    let securityCurrency = firstGross[1], foreign = try pdfAmount(firstGross[2])
    var rate: Decimal?, gross = foreign, units: [TransactionUnit] = []
    if text.components(separatedBy: "\n").contains("ERTRAGSTHESAURIERUNG") {
        let liquidity = try pdfMatch(text, "^GUTSCHRIFT AUS STEUERLIQUIDITAET ([A-Z]{3}) (\(pdfNumber))$", "Steuerliquiditätsgutschrift")
        guard liquidity[1] == currency && currency == securityCurrency else { throw PortfolioIOError.invalid("Steuerliquidität mit Fremdwährung benötigt separate Zuordnung") }
        // The reinvested fund return is informational; only the explicitly credited tax liquidity is cash.
        gross = try pdfAmount(liquidity[2])
    }
    if currency != securityCurrency {
        let raw = conversion?[1] ?? regexFirst(text, "^DEVISENKURS \(securityCurrency) (\(pdfNumber))$", options: .anchorsMatchLines)?[1]
        let quoted = decimalValue(try importNumber(required(raw, "Devisenkurs"), locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Devisenkurs") }
        rate = rounded(1 / quoted, scale: 10); gross = decimalString(rounded(decimalValue(foreign) * rate!))
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate!)))
    }
    for line in text.components(separatedBy: "\n") {
        if let row = regexFirst(line, "^(?:KAPST|SOLZ|KIST)(?: .+?)? ([A-Z]{3}) (\(pdfNumber))$") {
            guard row[1] == currency else { throw PortfolioIOError.invalid("Steuer in abweichender Währung") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[2]), currency: currency))
        } else if let row = regexFirst(line, "^QUST \(pdfNumber) ?% ([A-Z]{3}) (\(pdfNumber))(?: [A-Z]{3} \(pdfNumber))?$") {
            guard row[1] == currency else { throw PortfolioIOError.invalid("Quellensteuer in abweichender Währung") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[2]), currency: currency))
        } else if let row = regexFirst(line, "^FREMDE SPESEN ([A-Z]{3}) (\(pdfNumber))$") {
            let raw = try pdfAmount(row[2])
            if row[1] == currency { units.append(TransactionUnit(type: "FEE", amount: raw, currency: currency)) }
            else if let rate, row[1] == securityCurrency { units.append(TransactionUnit(type: "FEE", amount: decimalString(rounded(decimalValue(raw) * rate)), currency: currency, forexAmount: raw, forexCurrency: securityCurrency, exchangeRate: decimalString(rate))) }
            else { throw PortfolioIOError.invalid("Spesen ohne belegten Devisenkurs") }
        }
    }
    let costs = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let difference = abs(decimalValue(gross) - costs - decimalValue(amount))
    guard difference == 0 || (rate != nil && difference <= Decimal(string: "0.01")!) else { throw PortfolioIOError.invalid("Consors-WKN-Abrechnung nicht vollständig aufgelöst") }
    if difference > 0 { result.warnings.append("Consors: Fremdwährungsrundung weicht um höchstens einen Cent ab; gedruckter Nettobetrag übernommen.") }
    if let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) { units[index] = adjustedPDFGrossUnit(units[index], gross: decimalString(decimalValue(amount) + costs)) }
    let security = try importSecurity(&result, context, name: position[3], wkn: position[2], currency: securityCurrency)
    result.warnings.append("Beleg enthält nur WKN \(position[2]); die Wertpapierzuordnung bitte anhand dieser Kennung prüfen.")
    try appendImportTransaction(&result, context, type: "DIVIDENDS", date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Consorsbank · Ertragsgutschrift")
}
