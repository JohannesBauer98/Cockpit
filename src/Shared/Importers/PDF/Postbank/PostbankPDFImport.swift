import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layouts and financial semantics: Portfolio Performance0.90.0 PostbankPDFExtractor.
// Independent native parser, no fixture dispatch or Java runtime dependency.
import Foundation
import PortfolioCore

func isPostbankDocument(_ text: String) -> Bool {
    regexFirst(text, "^\\s*Postbank(?:\\s|$)", options: .anchorsMatchLines) != nil
}

func parsePostbankSinglePDF(_ source: String, context: ImportContext) -> ImportPreview {
    let text = source.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    var result = ImportPreview(source: "Postbank")
    do {
        guard regexFirst(text, "(?im)^.*(?:Storno|Korrekturabrechnung)") == nil else { throw PortfolioIOError.invalid("Postbank-Storno benötigt Originalzuordnung") }
        if regexFirst(text, "^Vorabpauschale$", options: .anchorsMatchLines) != nil { try appendPostbankAdvanceTax(text, context: context, result: &result); return result }
        if regexFirst(text, "^Kontoauszug", options: .anchorsMatchLines) != nil { try appendPostbankCashStatement(text, context: context, result: &result); return result }
        let joint = regexFirst(text, "^Anteilige Berechnungsgrundlage", options: .anchorsMatchLines) != nil
        if joint { try validatePostbankJointIncome(text) }
        if regexFirst(text, "^Kupongutschrift$", options: .anchorsMatchLines) != nil { try appendPostbankCoupon(text, context: context, result: &result); return result }
        if regexFirst(text, "^Abrechnung:", options: .anchorsMatchLines) != nil { try appendPostbankModernTrade(text, context: context, result: &result); return result }
        for (pattern, reason) in [
            ("^Kontoauszug", "Postbank-Kontoauszug benötigt eigene Buchungs-/Jahreszuordnung"),
            ("^Vorabpauschale$", "Postbank-Vorabpauschale benötigt eigene Steuer-/Nullbetragsregeln"),
            ("^Gutschrift von Investmentertr.gen$", "Postbank-Investmentertrag mit anrechenbarer Quellensteuer benötigt eigene Bruttozuordnung")
        ] { if regexFirst(text, pattern, options: .anchorsMatchLines) != nil { throw PortfolioIOError.invalid(reason) } }
        let tradeHeadings = regexMatches(text, "^Wertpapier Abrechnung (Kauf|Verkauf(?:-Festpreisgesch.ft)?|Ausgabe Investmentfonds|R.cknahme Investmentfonds)$", options: .anchorsMatchLines)
        let dividendHeadings = regexMatches(text, "^(Dividendengutschrift|Ertragsgutschrift(?: nach . 27 KStG)?|Aussch.ttung Investmentfonds|Zinsgutschrift)$", options: .anchorsMatchLines)
        guard tradeHeadings.count + dividendHeadings.count == 1 else { throw PortfolioIOError.invalid("Postbank: genau eine unterstützte Einzelabrechnung erwartet; Sammel-/Kupon-/Steuer-/Kontoauszugsformat noch offen") }
        let positions = regexMatches(text, "^(St.ck|[A-Z]{3}) (\(pdfNumber)) (.+?) ([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$", options: .anchorsMatchLines)
        guard positions.count == 1 else { throw PortfolioIOError.invalid("Postbank: genau eine Stückposition mit ISIN/WKN erwartet") }
        let position = positions[0], bond = !position[1].hasPrefix("St")
        guard !bond || (joint && dividendHeadings.first?[1] == "Zinsgutschrift") else { throw PortfolioIOError.invalid("Postbank: Nominalposition außerhalb der geprüften Zinsabrechnung") }
        let p = [position[0], position[2], position[3], position[4], position[5]]
        let shares = decimalString(decimalValue(try importNumber(p[1], locale: "de")) / (bond ? 100 : 1))
        let nets = regexMatches(text, "^Ausmachender Betrag (\(pdfNumber))([+-]?) ([A-Z]{3})$", options: .anchorsMatchLines)
        guard nets.count == 1 else { throw PortfolioIOError.invalid("Postbank: Nettobetrag nicht eindeutig") }
        let currency = try importCurrency(nets[0][3]), amount = try pdfAmount(nets[0][1])
        let type: String, date: String, securityCurrency: String, gross: String
        var units: [TransactionUnit] = []
        if let heading = tradeHeadings.first {
            type = heading[1] == "Kauf" || heading[1] == "Ausgabe Investmentfonds" ? "BUY" : "SELL"
            guard nets[0][2] == (type == "BUY" ? "-" : "") else { throw PortfolioIOError.invalid("Postbank: Kauf-/Verkaufsrichtung widerspricht Nettobetrag") }
            securityCurrency = try importCurrency(pdfMatch(text, "^(?:Ausf.hrungskurs|Abrech\\.-Preis) \(pdfNumber) ([A-Z]{3})$", "Postbank-Ausführungskurs")[1])
            let execution = regexFirst(text, "^Schlusstag/-Zeit (\(pdfDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)
                ?? regexFirst(text, "^.*Schlusstag (\(pdfDay))$", options: .anchorsMatchLines).map { [$0[0], $0[1], ""] }
            date = try execution.map { try importDate($0[1] + ($0[2].isEmpty ? "" : " " + $0[2])) } ?? importDate(pdfMatch(text, "^Den Gegenwert buchen wir mit Valuta (\(pdfDay))", "Postbank-Valuta")[1])
            gross = try pdfAmount(pdfMatch(text, "^Kurswert (\(pdfNumber))-? \(currency)$", "Postbank-Kurswert")[1])
            if securityCurrency != currency {
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \\(\(currency)/\(securityCurrency)\\) (\(pdfNumber))", "Postbank-Devisenkurs")[1], locale: "de"))
                guard quoted > 0 else { throw PortfolioIOError.invalid("Postbank-Devisenkurs muss positiv sein") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rounded(decimalValue(gross) * quoted)), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            }
        } else {
            type = "DIVIDENDS"
            guard nets[0][2] == "+" else { throw PortfolioIOError.invalid("Postbank-Ertrag ist keine eindeutige Gutschrift") }
            if bond {
                let payment = try pdfMatch(text, "^Zahlbarkeitstag (\(pdfDay)) Zinssatz p\\. a\\. \(pdfNumber) %$", "Postbank-Zinszahlbarkeit")
                date = try importDate(payment[1]); securityCurrency = try importCurrency(position[1])
            } else {
                let payment = try pdfMatch(text, "^Zahlbarkeitstag (\(pdfDay)) .+? \(pdfNumber) ([A-Z]{3})$", "Postbank-Zahlbarkeit")
                date = try importDate(payment[1]); securityCurrency = try importCurrency(payment[2])
            }
            let label = "(?:Dividendengutschrift(?: nach . 27 KStG)?|Aussch.ttung|Zinsertrag)"
            if securityCurrency == currency {
                gross = try pdfAmount(pdfMatch(text, "^\(label) (\(pdfNumber))\\+ \(currency)$", "Postbank-Bruttoertrag")[1])
            } else {
                let values = try pdfMatch(text, "^\(label) (\(pdfNumber)) \(securityCurrency) (\(pdfNumber))\\+ \(currency)$", "Postbank-Fremdwährungsertrag")
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \(currency) / \(securityCurrency) (\(pdfNumber))$", "Postbank-Devisenkurs")[1], locale: "de"))
                guard quoted > 0 else { throw PortfolioIOError.invalid("Postbank-Devisenkurs muss positiv sein") }
                gross = try pdfAmount(values[2])
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: try pdfAmount(values[1]), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            }
        }
        if !joint {
            for label in ["Kapitalertrags?steuer", "Solidarit.tszuschlag", "Kirchensteuer"] {
                guard regexMatches(text, "^\(label) .+", options: .anchorsMatchLines).count <= 1 else { throw PortfolioIOError.invalid("Postbank: mehrere Steuerzeilen ohne ausgewiesene Halterzuordnung") }
            }
        }
        for line in text.components(separatedBy: "\n") {
            let labels = "Provision|Abwicklungskosten B.rse|Transaktionsentgelt B.rse|.bertragungs-/Liefergeb.hr|Fremde Auslagen|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|Einbehaltene Quellensteuer"
            if let row = regexFirst(line, "^(\(labels))(?: .+?)? (\(pdfNumber))- ([A-Z]{3})$") {
                guard row[3] == currency else { throw PortfolioIOError.invalid("Postbank-Kosten in Fremdwährung benötigen eigene Zuordnung") }
                let value = try pdfAmount(row[2])
                if value != "0" { units.append(TransactionUnit(type: regexFirst(row[1], "steuer|Solidarit") == nil ? "FEE" : "TAX", amount: value, currency: currency)) }
            }
        }
        let costs = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard decimalValue(gross) + (type == "BUY" ? costs : -costs) == decimalValue(amount) else { throw PortfolioIOError.invalid("Postbank-Brutto-/Nettoabgleich fehlgeschlagen; weitere Kosten/Steuern benötigen Zuordnung") }
        let security = try importSecurity(&result, context, name: p[2], isin: p[3], wkn: p[4], currency: securityCurrency)
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: "Postbank · Einzelabrechnung")
    } catch { result.errors.append(error.localizedDescription); result.transactions = []; result.securities = [] }
    return result
}
