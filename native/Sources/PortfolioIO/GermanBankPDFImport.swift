// SPDX-License-Identifier: EPL-1.0
// Layout-/Geschäftsregeln: PP 0.90.0 INGDiBa, Dkb, Comdirect, Consorsbank PDFExtractor.
// Eigenständiger Swift-Parser; keine Java-Laufzeit oder Fixture-Zuordnung.
import Foundation
import PortfolioCore

func additionalPDFBank(_ text: String) -> String? {
    if regexFirst(text, "ING-DiBa|INGDDEFF|www.ing.de", options: .caseInsensitive) != nil { return "ING" }
    if regexFirst(text, "BYLADEM|Deutsche Kreditbank|DE137178746", options: .caseInsensitive) != nil { return "DKB" }
    if regexFirst(text, "comdirect|25449\\s+Quickborn", options: .caseInsensitive) != nil { return "Comdirect" }
    if regexFirst(text, "Consorsbank|Cortal Consors", options: .caseInsensitive) != nil { return "Consorsbank" }
    return nil
}

func parseAdditionalBankPDF(_ raw: String, bank: String, context: ImportContext) -> ImportPreview {
    let text = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    var result = ImportPreview(source: bank)
    do {
        guard regexFirst(text, "(?im)^(?:STORNO|Stornierung|Stornoabrechnung|.*Korrekturabrechnung)\\b") == nil else { throw PortfolioIOError.invalid("Storno-/Korrekturabrechnung benötigt Originalzuordnung") }
        if ["ING", "DKB"].contains(bank), regexFirst(text, "^(?:Dividendengutschrift|Ertragsgutschrift|Zinsgutschrift|Gutschrift von Investmentertr.gen)$", options: .anchorsMatchLines) != nil { try appendGermanBankDividend(text, bank: bank, context: context, result: &result); return result }
        let isin = try pdfISIN(text), type: String, date: String, name: String, shares: String, currency: String, securityCurrency: String, gross: String
        var amount: String, refund = Decimal.zero
        var units: [TransactionUnit] = []
        func fee(_ value: String, _ code: String, type: String = "FEE") throws { let value = try pdfAmount(value); if value != "0" { units.append(TransactionUnit(type: type, amount: value, currency: try importCurrency(code))) } }
        if bank == "ING" {
            type = try pdfMatch(text, "^Wertpapierabrechnung (Kauf|Verkauf)(?: aus Sparplan)?$", "Kauf/Verkauf")[1] == "Kauf" ? "BUY" : "SELL"
            name = try pdfMatch(text, "^Wertpapierbezeichnung (.+)$", "Wertpapiername")[1]
            shares = try importNumber(pdfMatch(text, "^Nominale (?:St.ck )?(\(pdfNumber))(?: St.ck)?$", "Stückzahl")[1], locale: "de")
            let execution = try pdfMatch(text, "^(?:Ausf.hrungstag|Schlusstag) / -zeit (\(pdfDay))(?: um ([0-9]{2}:[0-9]{2}:[0-9]{2}) Uhr)?", "Ausführung")
            date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
            let value = try pdfMatch(text, "^Kurswert ([A-Z]{3}) (\(pdfNumber))$", "Kurswert"), net = try pdfMatch(text, "^Endbetrag zu Ihren (?:Lasten|Gunsten) ([A-Z]{3}) (\(pdfNumber))$", "Endbetrag")
            securityCurrency = value[1]; currency = net[1]; amount = try pdfAmount(net[2])
            if securityCurrency != currency {
                let fx = try pdfMatch(text, "^.*Devisenkurs \(currency) (\(pdfNumber)) \\(\(securityCurrency) = (\(pdfNumber))\\)$", "Devisenkurs")
                gross = try pdfAmount(fx[1]); let quoted = decimalValue(try importNumber(fx[2], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Wechselkurs muss positiv sein") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: try pdfAmount(value[2]), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            } else { gross = try pdfAmount(value[2]) }
            for line in text.components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(Provision|Handelsplatzgeb.hr|Handelsentgelt|Auslandsentgelt|Franz. Transaktionssteuer|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer)(?: [^\\n]*?)? ([A-Z]{3}) (\(pdfNumber))$") { try fee(row[3], row[2], type: regexFirst(row[1], "steuer|Solidarit") == nil ? "FEE" : "TAX") }
            }
        } else if bank == "DKB" {
            type = try pdfMatch(text, "^Wertpapier Abrechnung (Kauf|Verkauf|Ausgabe Investmentfonds|R.cknahme Investmentfonds)$", "Kauf/Verkauf")[1].hasPrefix("Verkauf") || text.contains("Abrechnung Rücknahme Investmentfonds") ? "SELL" : "BUY"
            let security = try pdfMatch(text, "^St.ck (\(pdfNumber)) (.+?) \(isin) \\([A-Z0-9]+\\)$", "Wertpapierposition")
            shares = try importNumber(security[1], locale: "de"); name = security[2]
            let execution = try pdfMatch(text, "^Schlusstag(?:/-Zeit)? (\(pdfDay))(?: ([0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?", "Schlusstag"); date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
            let nets = regexMatches(text, "^Ausmachender Betrag (\(pdfNumber))[+-]? ([A-Z]{3})$", options: .anchorsMatchLines)
            guard nets.count == 1 else { throw PortfolioIOError.invalid("Mehrere Abrechnungsbeträge/Steuerausgleich benötigen getrennte Zuordnung") }
            amount = try pdfAmount(nets[0][1]); currency = nets[0][2]
            securityCurrency = try pdfMatch(text, "^Ausf.hrungskurs \(pdfNumber) ([A-Z]{3})", "Ausführungskurs")[1]
            gross = try pdfAmount(pdfMatch(text, "^Kurswert (\(pdfNumber))[+-]? \(currency)$", "Kurswert")[1])
            if securityCurrency != currency {
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \\(\(currency)/\(securityCurrency)\\) (\(pdfNumber))", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rounded(decimalValue(gross) * quoted)), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            }
            for line in text.components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(Provision|Fremde Auslagen|Eigene Spesen|Transaktionsentgelt B.rse|.bertragungs-/Liefergeb.hr|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer)(?: .+?)? (\(pdfNumber))- ([A-Z]{3})$") { try fee(row[2], row[3], type: regexFirst(row[1], "steuer|Solidarit") == nil ? "FEE" : "TAX") }
            }
        } else if bank == "Consorsbank" {
            let execution = try pdfMatch(text, "^(KAUF|VERKAUF) AM (\(pdfDay)) UM ([0-9]{2}:[0-9]{2}:[0-9]{2})", "Ausführung")
            type = execution[1] == "KAUF" ? "BUY" : "SELL"; date = try importDate(execution[2] + " " + execution[3])
            name = try pdfMatch(text, "^(.+?) [A-Z0-9]{6} \(isin)$", "Wertpapiername")[1]
            shares = try importNumber(pdfMatch(text, "^ST (\(pdfNumber))$", "Stückzahl")[1], locale: "de")
            let value = regexFirst(text, "^Kurswert ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) ?? regexFirst(text, "^Kurswert (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines).map { [$0[0], $0[2], $0[1]] }
            guard let value else { throw PortfolioIOError.invalid("Kurswert fehlt") }; securityCurrency = value[1]
            let net = regexFirst(text, "^Wert \(pdfDay) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) ?? regexFirst(text, "^zu(?:lasten|gunsten) Konto-Nr\\. .* (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines).map { [$0[0], $0[2], $0[1]] }
            guard let net else { throw PortfolioIOError.invalid("Kontobelastung/-gutschrift fehlt") }; currency = net[1]; amount = try pdfAmount(net[2])
            if currency != securityCurrency {
                gross = try pdfAmount(pdfMatch(text, "^Kurswert in \(currency) (\(pdfNumber)) \(currency)$", "Kurswert in Kontowährung")[1])
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs (\(pdfNumber)) \(currency) / \(securityCurrency)$", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: try pdfAmount(value[2]), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            } else { gross = try pdfAmount(value[2]) }
            for line in text.components(separatedBy: "\n") {
                let pattern = "^(B.rsenplatzgeb.hr|Handelsentgelt|Provision|Grundgeb.hr|Eig. Spesen|Transaktionsentgelt|Franzoesische Finanztransaktionssteuer|KAPST|KIST|SOLZ)(?: [^\\n]*?)? ([A-Z]{3}) (\(pdfNumber))$"
                let row = regexFirst(line, pattern) ?? regexFirst(line, "^(Provision|Grundgeb.hr|B.rsenplatzgeb.hr|Handelsentgelt|Transaktionsentgelt|Eig. Spesen) (\(pdfNumber)) ([A-Z]{3})$").map { [$0[0], $0[1], $0[3], $0[2]] }
                if let row { try fee(row[3], row[2], type: (["KAPST", "KIST", "SOLZ"].contains(row[1]) || row[1].contains("steuer")) ? "TAX" : "FEE") }
            }
        } else {
            type = try pdfMatch(text, "^Wertpapier(kauf|verkauf)\\b", "Kauf/Verkauf")[1] == "kauf" ? "BUY" : "SELL"
            let day = try pdfMatch(text, "^Gesch.ftstag : (\(pdfDay))", "Geschäftstag")[1], time = regexFirst(text, "^Handelszeit : ([0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)?[1]
            date = try importDate(day + (time.map { " " + $0 } ?? ""))
            name = try pdfMatch(text, "^Wertpapier-Bezeichnung WPKNR/ISIN\\n(.+?) [A-Z0-9]{6}$", "Wertpapiername")[1]
            let position = try pdfMatch(text, "^St\\. (\(pdfNumber)) ([A-Z]{3}) \(pdfNumber)", "Stückzahl")
            shares = try importNumber(position[1], locale: "de"); securityCurrency = position[2]
            let value = try pdfMatch(text, "^Kurswert : ([A-Z]{3}) (\(pdfNumber))$", "Kurswert"); gross = try pdfAmount(value[2])
            let net = try pdfMatch(text, "^.*Zu Ihren (?:Lasten|Gunsten)(?: vor Steuern)?\\n.*?\\b\(pdfDay) ([A-Z]{3}) (\(pdfNumber))$", "Kontobetrag")
            currency = net[1]; amount = try pdfAmount(net[2]); guard currency == securityCurrency && value[1] == currency else { throw PortfolioIOError.invalid("Comdirect-Fremdwährung benötigt separate Regel") }
            for line in text.components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(Provision|B.rsenplatzabh.ng\\. Entgelt|Fremde Spesen|Abwicklungsentgelt|Transaktionsentgelt) : ([A-Z]{3}) (\(pdfNumber))$") { try fee(row[3], row[2]) }
            }
        }
        if bank == "Comdirect", text.contains("Steuerliche Behandlung:") {
            let sections = text.components(separatedBy: "Steuerliche Behandlung:"); guard sections.count == 2 else { throw PortfolioIOError.invalid("Mehrere Steuerbehandlungen benötigen separate Zuordnung") }
            let compact = sections[1].replacingOccurrences(of: "[\\s_]", with: "", options: .regularExpression)
            guard let tax = regexFirst(compact, "(abgef.hrteSteuern|erstatteteSteuern)([A-Z]{3})([+-]?[0-9.]+,[0-9]{2})"), tax[2] == currency else { throw PortfolioIOError.invalid("Zugehörige Steuerbehandlung nicht vollständig erkannt") }
            var value = decimalValue(try pdfAmount(tax[3]))
            if let credit = regexFirst(compact, "\\(angerechneteausl.ndischeQuellensteuer:\(currency)([0-9.]+,[0-9]{2})\\)") { value += decimalValue(try pdfAmount(credit[1])) }
            if tax[1].hasPrefix("erstattete") { refund = value }
            else { try fee(decimalString(value).replacingOccurrences(of: ".", with: ","), currency, type: "TAX"); amount = decimalString(decimalValue(amount) - value) }
        }
        guard units.allSatisfy({ $0.currency == currency }) else { throw PortfolioIOError.invalid("Kosten in anderer Währung benötigen belegte Umrechnung") }
        let charges = units.filter { ["FEE", "TAX"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard decimalValue(gross) + (type == "BUY" ? charges : -charges) == decimalValue(amount) else { throw PortfolioIOError.invalid("Brutto-/Nettoabgleich fehlgeschlagen; weitere Gebühren, Steuern oder Teilbuchungen") }
        let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: bank + " · Wertpapierabrechnung")
        if refund > 0 { try appendImportTransaction(&result, context, type: "TAX_REFUND", date: String(date.prefix(10)) + "T00:00:00", amount: decimalString(refund), currency: currency, shares: shares, securityID: security.id, note: bank + " · Steuererstattung") }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}
