import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and booking semantics: PP 0.90.0 SBrokerPDFExtractor; independent Swift implementation.
import Foundation
import PortfolioCore

func isSBrokerDocument(_ text: String) -> Bool {
    // Require an issuer line and a known statement heading, never a bare bank mention.
    let issuer = regexFirst(text, "^\\s*(?:S Broker AG & Co\\. KG|(?:Die )?(?:Kreis|Stadt)?[Ss]parkasse\\b)[^\\n]*$", options: .anchorsMatchLines) != nil
    let heading = regexFirst(text, "^(?:Wertpapier ?[Aa]brechnung|Ertr.gnisgutschrift aus Wertpapieren|Dividendengutschrift|Aussch.ttung Investmentfonds|Zinsgutschrift)\\b", options: .anchorsMatchLines) != nil
    let additional = regexFirst(text, "^Gutschrift\\s*\\nKapitalr.ckzahlung$|^Ertragsthesaurierung$", options: .anchorsMatchLines) != nil
    return issuer && (heading || additional)
}

func parseSBrokerPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let text = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    var result = ImportPreview(source: "S Broker / Sparkasse")
    do {
        guard regexFirst(text, "Storno|Kontoauszug", options: .caseInsensitive) == nil else {
            throw PortfolioIOError.invalid("S Broker: a reversal or cash statement needs a separately verified booking rule.")
        }
        if regexFirst(text, "^Ertragsthesaurierung$", options: .anchorsMatchLines) != nil {
            try appendSBrokerAccumulation(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "Steuerausgleich", options: .caseInsensitive) != nil {
            return try parseSBrokerSaleTaxAdjustment(text, context: context)
        }
        let capitalRepayment = text.contains("Gutschrift\nKapitalrückzahlung")
        let trade = regexFirst(text, "^Wertpapier ?[Aa]brechnung\\b", options: .anchorsMatchLines) != nil
        let positions = regexMatches(text, "^(?:St.ck \(pdfNumber) .+|(?<=Gattungsbezeichnung ISIN\\n).+) ([A-Z]{2}[A-Z0-9]{9}[0-9])(?: \\([A-Z0-9]{6}\\))?$", options: .anchorsMatchLines)
        guard positions.count == 1 else { throw PortfolioIOError.invalid("Sparkassen-Wertpapierposition nicht eindeutig") }
        let isin = positions[0][1], name: String, shares: String, securityCurrency: String
        if let position = regexFirst(text, "^Gattungsbezeichnung ISIN\\n(.+) \(isin)$", options: .anchorsMatchLines) {
            name = position[1]
            let nominal = try pdfMatch(text, "^STK (\(pdfNumber)) .*?([A-Z]{3}) \(pdfNumber)$", "Stückzahl und Kurswährung")
            shares = try importNumber(nominal[1], locale: "de"); securityCurrency = nominal[2]
        } else {
            let position = try pdfMatch(text, "^St.ck (\(pdfNumber)) (.+) \(isin) \\([A-Z0-9]{6}\\)\\n([^\\n]+)", "Wertpapierposition")
            shares = try importNumber(position[1], locale: "de")
            name = position[2] + (position[3].hasPrefix("Handels-/Ausführungsplatz") || position[3].hasPrefix("Zahlbarkeitstag") ? "" : " " + position[3])
            securityCurrency = try pdfMatch(text, trade ? "^Ausf.hrungskurs \(pdfNumber) ([A-Z]{3})" : "^Zahlbarkeitstag \(pdfDay) (?:Aussch.ttung|Dividende|Auszahlung|Ertrag|Zinsen) pro (?:St\\.|St.ck) \(pdfNumber) ([A-Z]{3})", "Wertpapierwährung")[1]
        }
        let net: [String]
        let nets = regexMatches(text, "^Ausmachender Betrag (\(pdfNumber))[-+]? ([A-Z]{3})$", options: .anchorsMatchLines)
        if !nets.isEmpty { guard nets.count == 1 else { throw PortfolioIOError.invalid("Mehrere Sparkassen-Abrechnungen") }; net = nets[0] }
        else {
            let rows = regexMatches(text, "^Wert(?: Konto-Nr\\.)?(?: Devisenkurs)? Betrag zu Ihren (?:Lasten|Gunsten)\\n\(pdfDay)(?: [0-9/]+)?(?: [A-Z]{3}/[A-Z]{3} \(pdfNumber))? ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
            guard rows.count == 1 else { throw PortfolioIOError.invalid("Sparkassen-Abrechnungsbetrag nicht eindeutig") }; net = [rows[0][0], rows[0][2], rows[0][1]]
        }
        let currency = net[2], amount = try pdfAmount(net[1]), type: String, date: String
        if trade {
            let kind = try pdfMatch(text, "^(?:Wertpapier Abrechnung )?(Kauf|Verkauf|Ausgabe Investmentfonds)\\b", "Kauf/Verkauf")[1]
            type = kind == "Verkauf" ? "SELL" : "BUY"
            if let day = regexFirst(text, "^Handelstag (\(pdfDay))", options: .anchorsMatchLines) {
                let time = try pdfMatch(text, "^Handelszeit ([0-9]{2}:[0-9]{2})", "Handelszeit")[1]; date = try importDate(day[1] + " " + time)
            } else if let day = regexFirst(text, "^Schlusstag (\(pdfDay))", options: .anchorsMatchLines) { date = try importDate(day[1]) }
            else { let row = try regexFirst(text, "^Schlusstag/-Zeit (\(pdfDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})", options: .anchorsMatchLines) ?? pdfMatch(text, "^Auftrag vom (\(pdfDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})", "Handelsdatum"); date = try importDate(row[1] + " " + row[2]) }
        } else {
            type = "DIVIDENDS" // Original PP also books security coupon statements as dividends.
            if let day = regexFirst(text, "^Zahlbarkeitstag (\(pdfDay))", options: .anchorsMatchLines) { date = try importDate(day[1]) }
            else { date = try importDate(pdfMatch(text, "^STK \(pdfNumber) \(pdfDay) (\(pdfDay))", "Zahltag")[1]) }
        }
        let exchange = regexFirst(text, "^Devisenkurs \\(([A-Z]{3})/([A-Z]{3})\\) (\(pdfNumber))", options: .anchorsMatchLines)
            ?? regexFirst(text, "^\(pdfDay)(?: [0-9/]+)? ([A-Z]{3})/([A-Z]{3}) (\(pdfNumber)) [A-Z]{3} \(pdfNumber)$", options: .anchorsMatchLines)
        var quotedRate: Decimal?
        if let exchange {
            guard exchange[1] == currency && exchange[2] == securityCurrency else { throw PortfolioIOError.invalid("Sparkassen-Devisenpaar passt nicht zu Konto und Wertpapier") }
            let rate = decimalValue(try importNumber(exchange[3], locale: "de"))
            guard rate > 0 else { throw PortfolioIOError.invalid("Sparkassen-Devisenkurs muss positiv sein") }
            quotedRate = rate
        }
        var units: [TransactionUnit] = []
        if trade {
            for row in regexMatches(text, "^(?:Kurswert|Orderentgelt)\\n([A-Z]{3}) (\(pdfNumber)) ?-$", options: .anchorsMatchLines) {
                guard row[1] == currency else { throw PortfolioIOError.invalid("Sparkassen-Gebührenwährung abweichend") }
                units.append(TransactionUnit(type: "FEE", amount: try pdfAmount(row[2]), currency: currency))
            }
        }
        for row in regexMatches(text, "^einbehalten[er]+ (?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) {
            guard row[1] == currency else { throw PortfolioIOError.invalid("Sparkassen-Steuerwährung abweichend") }
            units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(row[2]), currency: currency))
        }
        if !trade {
            for row in regexMatches(text, "^davon anrechenbare US-Quellensteuer \(pdfNumber) ?% ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) {
                let foreign = try pdfAmount(row[2])
                if row[1] == currency { units.append(TransactionUnit(type: "TAX", amount: foreign, currency: currency)) }
                else if row[1] == securityCurrency, let quotedRate {
                    let rate = rounded(1 / quotedRate, scale: 10)
                    units.append(TransactionUnit(type: "TAX", amount: decimalString(rounded(decimalValue(foreign) * rate)), currency: currency, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
                } else { throw PortfolioIOError.invalid("Sparkassen-Quellensteuer ohne belegte Umrechnung") }
            }
        }
        let feeLabels = "Orderentgelt|B.rsengeb.hr|Provision|Transaktionsentgelt|Abwicklungskosten|Eigene Spesen|Fremde Spesen|Fremde Auslagen|.bertragungs-/Liefergeb.hr|Maklercourtage"
        let taxLabels = "Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer|Einbehaltene Quellensteuer"
        for line in text.components(separatedBy: "\n") {
            if let fee = regexFirst(line, "(?:^| )(\(feeLabels)) ([A-Z]{3}) (\(pdfNumber)) ?-$") {
                guard fee[2] == currency else { throw PortfolioIOError.invalid("Gebühr in anderer Währung") }; units.append(TransactionUnit(type: "FEE", amount: try pdfAmount(fee[3]), currency: currency))
            } else if let row = regexFirst(line, "^(\(feeLabels)|\(taxLabels))(?: .*?)? (\(pdfNumber))- ([A-Z]{3})$") {
                guard row[3] == currency else { throw PortfolioIOError.invalid("Kosten in anderer Währung") }; units.append(TransactionUnit(type: regexFirst(row[1], taxLabels) != nil ? "TAX" : "FEE", amount: try pdfAmount(row[2]), currency: currency))
            } else if let tax = regexFirst(line, "^(\(taxLabels)) ([A-Z]{3}) (\(pdfNumber)) ?-$") {
                guard tax[2] == currency else { throw PortfolioIOError.invalid("Steuer in anderer Währung") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(tax[3]), currency: currency))
            }
        }
        var gross: String
        if trade {
            guard securityCurrency == currency || quotedRate != nil else { throw PortfolioIOError.invalid("Sparkassen-Fremdwährungskauf ohne belegten Devisenkurs") }
            if let row = regexFirst(text, "(?:^| )Kurswert ([A-Z]{3}) (\(pdfNumber)) ?-?$", options: .anchorsMatchLines) { guard row[1] == currency else { throw PortfolioIOError.invalid("Kurswertwährung abweichend") }; gross = try pdfAmount(row[2]) }
            else if let row = regexFirst(text, "^Handelstag \(pdfDay) \(currency) (\(pdfNumber)) ?-?$", options: .anchorsMatchLines) { gross = try pdfAmount(row[1]) }
            else { gross = try pdfAmount(pdfMatch(text, "^Kurswert (\(pdfNumber))-? \(currency)$", "Kurswert")[1]) }
        } else if let row = regexFirst(text, "^ausl.ndische Dividende ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines), let quotedRate {
            guard row[1] == currency else { throw PortfolioIOError.invalid("Sparkassen-Ertragsbrutto in anderer Währung") }
            gross = try pdfAmount(row[2])
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rounded(decimalValue(gross) * quotedRate)), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quotedRate, scale: 10))))
        } else if let row = regexFirst(text, "^(?:Dividendengutschrift|Aussch.ttung|Zinsertrag|Kurswert) (\(pdfNumber))[+]? \(securityCurrency)(?: (\(pdfNumber))\\+ \(currency))?$", options: .anchorsMatchLines) {
            if securityCurrency == currency { gross = try pdfAmount(row[1]) }
            else {
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \(currency) / \(securityCurrency) (\(pdfNumber))$", "Devisenkurs")[1], locale: "de"))
                guard quoted > 0, !row[2].isEmpty else { throw PortfolioIOError.invalid("Fremdwährungsbrutto fehlt") }
                gross = try pdfAmount(row[2]); units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: try pdfAmount(row[1]), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            }
        } else {
            guard securityCurrency == currency else { throw PortfolioIOError.invalid("Fremdwährungsertrag benötigt eigene Regel") }
            gross = try pdfAmount(pdfMatch(text, "^Ertrag(?: f.r [0-9/]+)? \(currency) (\(pdfNumber))$", "Bruttoertrag")[1])
        }
        if trade, let rebate = regexFirst(text, "^Kundenbonifikation \(pdfNumber) % vom (?:Ausgabeaufschlag|Kurswert) (\(pdfNumber)) \(currency)$", options: .anchorsMatchLines) {
            let discount = decimalValue(try pdfAmount(rebate[1]))
            let percent = decimalValue(try importNumber(pdfMatch(text, "^Ausgabeaufschlag pro Anteil (\(pdfNumber)) %$", "Ausgabeaufschlag")[1], locale: "de"))
            guard percent > 0, decimalValue(gross) - discount == decimalValue(amount), units.isEmpty else { throw PortfolioIOError.invalid("Fondsrabatt nicht vollständig aufgelöst") }
            let fee = rounded(decimalValue(gross) * percent / (100 + percent)) - discount
            guard fee >= 0 else { throw PortfolioIOError.invalid("Fondsrabatt überschreitet Ausgabeaufschlag") }
            units.append(TransactionUnit(type: "FEE", amount: decimalString(fee), currency: currency))
            gross = decimalString(decimalValue(amount) - fee)
        }
        if trade, securityCurrency != currency, let quotedRate {
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rounded(decimalValue(gross) * quotedRate)), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quotedRate, scale: 10))))
        }
        if capitalRepayment {
            let price = try pdfMatch(text, "^Zahlbarkeitstag \(pdfDay) Auszahlung pro Stück (\(pdfNumber)) \(securityCurrency)$", "Capital repayment per unit")[1]
            let foreign = units.first { $0.type == "GROSS_VALUE" }?.forexAmount ?? gross
            let total = rounded(decimalValue(shares) * decimalValue(try importNumber(price, locale: "de")))
            guard total == decimalValue(foreign),
                  regexFirst(text, "^Ausmachender Betrag \(pdfNumber)\\+ \(currency)$", options: .anchorsMatchLines) != nil else {
                throw PortfolioIOError.invalid("S Broker: the capital repayment does not reconcile with the printed quantity and unit amount.")
            }
            if let conversion = units.first(where: { $0.type == "GROSS_VALUE" }), let rate = conversion.exchangeRate {
                guard rounded(decimalValue(foreign) * decimalValue(rate)) == decimalValue(gross) else {
                    throw PortfolioIOError.invalid("S Broker: the capital repayment currency conversion contradicts the printed cash amount.")
                }
            }
        }
        let charges = units.filter { ["FEE", "TAX"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard decimalValue(gross) + (type == "BUY" ? charges : -charges) == decimalValue(amount) else { throw PortfolioIOError.invalid("Sparkassen-Brutto-/Nettoabgleich fehlgeschlagen; nicht alle Buchungen aufgelöst") }
        let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: capitalRepayment ? nil : "S Broker / Sparkasse · Abrechnung")
    } catch {
        result.errors.append(error.localizedDescription)
        result.transactions = []; result.securities = []; result.atomicBookingGroups = nil
    }
    return result
}
