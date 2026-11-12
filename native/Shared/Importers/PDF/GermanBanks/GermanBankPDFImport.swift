import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout and business rules based on the INGDiBa, Dkb, Comdirect, and Consorsbank PDF extractors in PP 0.90.0.
// The standalone Swift parser runs directly on statement text.
import Foundation
import PortfolioCore

func additionalPDFBank(_ text: String) -> String? {
    if regexFirst(text, "ING-DiBa|INGDDEFF|www.ing.de", options: .caseInsensitive) != nil { return "ING" }
    if regexFirst(text, "BYLADEM|Deutsche Kreditbank|DE137178746", options: .caseInsensitive) != nil || regexFirst(text, "^10919 Berlin(?: Seite [0-9]+(?: von [0-9]+)?)?$", options: .anchorsMatchLines) != nil { return "DKB" }
    if regexFirst(text, "comdirect|25449\\s+Quickborn", options: .caseInsensitive) != nil { return "Comdirect" }
    if regexFirst(text, "Consorsbank|Cortal Consors|POSTFACH 17 43", options: .caseInsensitive) != nil { return "Consorsbank" }
    return nil
}

func parseAdditionalBankPDF(_ raw: String, bank: String, context: ImportContext) -> ImportPreview {
    let text = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    var result = ImportPreview(source: bank)
    do {
        guard regexFirst(text, "(?im)^(?:\\*+ )?(?:STORNO|Stornierung|Stornoabrechnung|.*Korrekturabrechnung)\\b") == nil else { throw PortfolioIOError.invalid("Storno-/Korrekturabrechnung benötigt Originalzuordnung") }
        if bank == "Comdirect", text.contains("Steuerliche Behandlung:"), regexFirst(text, "^(?:Dividenden|Ertrags|Zins)gutschrift|^(?:\\* )?Wertpapier(?:kauf|verkauf)", options: .anchorsMatchLines) == nil { try appendComdirectTax(text, context: context, result: &result); return result }
        if bank == "Comdirect", regexFirst(text, "^(?:Dividenden|Ertrags|Zins)gutschrift(?: .*)?$", options: .anchorsMatchLines) != nil { try appendComdirectDividend(text, context: context, result: &result); return result }
        if bank == "Consorsbank", regexFirst(text, "^(?:(?:Dividenden|Ertrags|Zins)gutschrift|ERTRAGSTHESAURIERUNG)(?: / Neuabrechnung)?$", options: [.anchorsMatchLines, .caseInsensitive]) != nil { try appendConsorsDividend(text, context: context, result: &result); return result }
        if bank == "ING", regexFirst(text, "^Vorabpauschale per St.ck", options: .anchorsMatchLines) != nil, regexFirst(text, "^Gesamtbetrag zu Ihren Lasten", options: .anchorsMatchLines) != nil { try appendINGAdvanceTax(text, context: context, result: &result); return result }
        if ["ING", "DKB"].contains(bank), regexFirst(text.components(separatedBy: "Nominale Wertpapierbezeichnung ISIN").first ?? text, "^(?:Dividendengutschrift|Ertragsgutschrift(?: nach . 27 KStG)?|Zinsgutschrift|Gutschrift von Investmentertr.gen|Aussch.ttung (?:Investmentfonds|aus Genussschein)|Kapitalr.ckzahlung)(?: b\\. NV-Bescheinigung.*)?$", options: .anchorsMatchLines) != nil { try appendGermanBankDividend(text, bank: bank, context: context, result: &result); return result }
        if bank == "Consorsbank", regexFirst(text, "^ST (\(pdfNumber)) WKN: [A-Z0-9]{6}$", options: .anchorsMatchLines) != nil { try appendConsorsLegacyTrade(text, context: context, result: &result); return result }
        let isin = try bank == "DKB" ? dkbPositionISIN(text) : pdfISIN(text), type: String, date: String, name: String, shares: String, currency: String, securityCurrency: String
        var gross: String
        var amount: String, refund = Decimal.zero, refundDate: String?
        var negativeSale = false
        var comdirectFXDiscount = false
        var refundUnits: [TransactionUnit] = []
        var units: [TransactionUnit] = []
        func fee(_ value: String, _ code: String, type: String = "FEE") throws { let value = try pdfAmount(value); if value != "0" { units.append(TransactionUnit(type: type, amount: value, currency: try importCurrency(code))) } }
        if bank == "ING" {
            let kind = try pdfMatch(text, "^(?:Wertpapierabrechnung )?(Kauf(?: Einmalanlage| Zeichnung| aus Sparplan| aus Wiederanlage Fondsaussch.ttung| aus Wiederanlage einer Aussch.ttung)?|Bezug|Verkauf(?: aus Kapitalma.nahme)?|Verk\\. Teil-/Bezugsr\\.|R.ckzahlung|Einl.sung)$", "Kauf/Verkauf")[1]
            type = kind.hasPrefix("Kauf") || kind == "Bezug" ? "BUY" : "SELL"
            name = try pdfMatch(text, "^Wertpapierbezeichnung (.+)$", "Wertpapiername")[1]
            shares = try ingNominalShares(text)
            let execution = try pdfMatch(text, "^(?:Ausf.hrungstag|Schlusstag|F.lligkeit)(?: / -zeit)? (\(pdfDay))(?: um ([0-9]{2}:[0-9]{2}:[0-9]{2}) Uhr)?", "Ausführung", last: true)
            date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
            let value = try pdfMatch(text, "^Kurswert ([A-Z]{3}) (\(pdfNumber))$", "Kurswert"), net = try pdfMatch(text, "^Endbetrag(?: zu Ihren (?:Lasten|Gunsten))? ([A-Z]{3}) (\(pdfNumber))$", "Endbetrag")
            securityCurrency = value[1]; currency = net[1]; amount = try pdfAmount(net[2])
            var foreignGross = decimalValue(try pdfAmount(value[2])), interest = Decimal.zero
            if let discount = regexFirst(text, "^Rabatt \(securityCurrency) - (\(pdfNumber))$", options: .anchorsMatchLines) {
                let rebate = decimalValue(try pdfAmount(discount[1])), percent = decimalValue(try importNumber(pdfMatch(text, "^Der regul.re Ausgabeaufschlag von (\(pdfNumber))%", "Ausgabeaufschlag")[1], locale: "de"))
                guard percent >= 0 && rounded(foreignGross * percent / (100 + percent)) == rebate else { throw PortfolioIOError.invalid("Nicht vollständig rabattierter Ausgabeaufschlag benötigt separate Gebührenzuordnung") }
                foreignGross -= rebate
            }
            if let coupon = regexFirst(text, "^St.ckzinsen ([A-Z]{3}) (\(pdfNumber)) \\(", options: .anchorsMatchLines) {
                guard coupon[1] == currency && currency == securityCurrency else { throw PortfolioIOError.invalid("Fremdwährungsstückzinsen benötigen eigene Umrechnung") }; interest = decimalValue(try pdfAmount(coupon[2]))
            }
            if securityCurrency != currency {
                let fx = try pdfMatch(text, "^.*Devisenkurs \(currency) (\(pdfNumber)) \\(\(securityCurrency) = (\(pdfNumber))\\)$", "Devisenkurs")
                gross = try pdfAmount(fx[1]); let quoted = decimalValue(try importNumber(fx[2], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Wechselkurs muss positiv sein") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(foreignGross), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            } else { gross = decimalString(foreignGross + interest) }
            for line in text.components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(Provision|B.rsenentgelt|Variables Transaktionsentgelt|Courtage|Handelsplatzgeb.hr|Handelsentgelt|Auslandsentgelt|Franz. Transaktionssteuer|Kapitalertragsteuer|KapSt anteilig|Solidarit.tszuschlag|Kirchensteuer)(?: [^\\n]*?)? ([A-Z]{3}) (\(pdfNumber))$") { try fee(row[3], row[2], type: regexFirst(row[1], "steuer|Solidarit|KapSt") == nil ? "FEE" : "TAX") }
            }
        } else if bank == "DKB" {
            let kind = try pdfMatch(text, "^(?:Wertpapier Abrechnung )?(Kauf(?: Direkthandel)?|Verkauf(?: Direkthandel| aus Kapitalma.nahme)?|Ausgabe Investmentfonds|R.cknahme Investmentfonds|Gesamtk.ndigung|Teilr.ckzahlung mit Nennwert.nderung|Teilliquidation mit Nennwertreduzierung|Einl.sung bei Gesamtf.lligkeit)$", "Kauf/Verkauf")[1]
            type = kind.hasPrefix("Kauf") || kind == "Ausgabe Investmentfonds" ? "BUY" : "SELL"
            let position = try dkbPosition(text, isin: isin); shares = position.shares; name = position.name
            date = try dkbTradeDate(text)
            let taxSections = text.components(separatedBy: "Steuerliche Ausgleichrechnung")
            guard taxSections.count <= 2 else { throw PortfolioIOError.invalid("Mehrere Steuer-Ausgleichrechnungen benötigen separate Zuordnung") }
            let nets = regexMatches(taxSections[0], "^Ausmachender Betrag (\(pdfNumber))[+-]? ([A-Z]{3})$", options: .anchorsMatchLines)
            guard nets.count == 1 else { throw PortfolioIOError.invalid("Mehrere Abrechnungsbeträge/Steuerausgleich benötigen getrennte Zuordnung") }
            amount = try pdfAmount(nets[0][1]); currency = nets[0][2]
            securityCurrency = try required(position.nominalCurrency ?? regexFirst(text, "^(?:Ausf.hrungskurs|Abrech\\.-Preis) \(pdfNumber) ([A-Z]{3})", options: .anchorsMatchLines)?[1] ?? regexFirst(text, "^R.ckzahlungsbetrag / St.ck \(pdfNumber) ([A-Z]{3})", options: .anchorsMatchLines)?[1], "Wertpapierwährung")
            var proceeds = decimalValue(try pdfAmount(pdfMatch(text, "^(?:Kurswert|R.ckzahlungsbetrag) (\(pdfNumber))[+-]? \(currency)$", "Kurswert/Rückzahlung")[1]))
            if let coupon = regexFirst(text, "^St.ckzinsen f.r [0-9]+ Tage per \(pdfDay) (\(pdfNumber))[+-]? ([A-Z]{3})$", options: .anchorsMatchLines) {
                guard coupon[2] == currency else { throw PortfolioIOError.invalid("Fremdwährungsstückzinsen benötigen eigene Zuordnung") }; proceeds += decimalValue(try pdfAmount(coupon[1]))
            }
            gross = decimalString(proceeds)
            if securityCurrency != currency {
                let quoted = decimalValue(try importNumber(pdfMatch(text, "^Devisenkurs \\(\(currency)/\(securityCurrency)\\) (\(pdfNumber))", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rounded(decimalValue(gross) * quoted)), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / quoted, scale: 10))))
            }
            for line in text.components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(Provision|Maklercourtage|Abwicklungskosten B.rse|Fremde Abwicklungsgeb.hr|Fremde Auslagen|Eigene Spesen|Transaktionsentgelt B.rse|.bertragungs-/Liefergeb.hr|Finanztransaktionssteuer|Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer)(?: .+?)? (\(pdfNumber))- ([A-Z]{3})$") { try fee(row[2], row[3], type: regexFirst(row[1], "steuer|Solidarit|KapSt") == nil ? "FEE" : "TAX") }
            }
            if taxSections.count == 2 {
                let refunds = regexMatches(taxSections[1], "^Ausmachender Betrag (\(pdfNumber))[+]? ([A-Z]{3})$", options: .anchorsMatchLines)
                if !refunds.isEmpty {
                    guard refunds.count == 1, refunds[0][2] == currency, !refunds[0][1].hasPrefix("-") else { throw PortfolioIOError.invalid("Steuerausgleich ist keine eindeutige Erstattung") }
                    refund = decimalValue(try pdfAmount(refunds[0][1])); refundDate = try dkbTradeDate(taxSections[1])
                    let taxRows = regexMatches(taxSections[1], "^(?:Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer).*? (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines)
                    guard taxRows.allSatisfy({ $0[2] == currency }), try taxRows.reduce(Decimal.zero, { $0 + decimalValue(try pdfAmount($1[1])) }) == refund else { throw PortfolioIOError.invalid("Steuererstattung nicht vollständig aufgelöst") }
                    if let fx = units.first(where: { $0.type == "GROSS_VALUE" }), let rate = fx.exchangeRate {
                        refundUnits = [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(refund), currency: currency, forexAmount: decimalString(rounded(refund / decimalValue(rate), mode: .bankers)), forexCurrency: securityCurrency, exchangeRate: rate)]
                    }
                }
            }
        } else if bank == "Consorsbank" {
            let execution = try pdfMatch(text, "^(KAUF(?: EUREX)?|VERKAUF(?: KAPITALMA.N\\.)?|VERK\\. TEIL-/BEZUGSR\\.) AM (\(pdfDay))(?: UM ([0-9]{2}:[0-9]{2}:[0-9]{2}))?", "Ausführung")
            type = execution[1].hasPrefix("KAUF") ? "BUY" : "SELL"; date = try importDate(execution[2] + (execution[3].isEmpty ? "" : " " + execution[3]))
            name = try pdfMatch(text, "^(.+?) [A-Z0-9]{6} \(isin)$", "Wertpapiername")[1]
            if let stock = regexFirst(text, "^ST (\(pdfNumber))(?: Letzte F.lligkeit \(pdfDay))?$", options: .anchorsMatchLines) { shares = try importNumber(stock[1], locale: "de") }
            else {
                let nominal = try pdfMatch(text, "^([A-Z]{3}) (\(pdfNumber))(?: Letzte F.lligkeit \(pdfDay))?$", "Nominalbetrag")
                guard regexFirst(text, "^Preis pro Anteil \(pdfNumber) %$", options: .anchorsMatchLines) != nil else { throw PortfolioIOError.invalid("Nominale ohne Prozentnotierung") }
                shares = decimalString(decimalValue(try importNumber(nominal[2], locale: "de")) / 100)
            }
            let value = regexFirst(text, "^(?:Kurswert|Nettoinventarwert) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) ?? regexFirst(text, "^(?:Kurswert|Nettoinventarwert) (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines).map { [$0[0], $0[2], $0[1]] }
            guard let value else { throw PortfolioIOError.invalid("Kurswert fehlt") }; securityCurrency = value[1]
            var net = regexFirst(text, "^Wert \(pdfDay) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) ?? regexFirst(text, "^zu(?:lasten|gunsten) Konto-Nr\\. .* (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines).map { [$0[0], $0[2], $0[1]] }
            if let converted = regexFirst(text, "^Wert \(pdfDay) [A-Z]{3} \(pdfNumber)\numger\\. zum Devisenkurs [A-Z]{3} \(pdfNumber) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines) { net = converted }
            guard let net else { throw PortfolioIOError.invalid("Kontobelastung/-gutschrift fehlt") }; currency = net[1]; amount = try pdfAmount(net[2])
            if currency != securityCurrency {
                let legacy = regexFirst(text, "^umger\\. zum Devisenkurs \(securityCurrency) (\(pdfNumber)) \(currency) (\(pdfNumber))$", options: .anchorsMatchLines)
                let quote = legacy?[1] ?? regexFirst(text, "^Devisenkurs (\(pdfNumber)) \(currency) / \(securityCurrency)$", options: .anchorsMatchLines)?[1]
                let quoted = decimalValue(try importNumber(required(quote, "Devisenkurs"), locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
                let rate = rounded(1 / quoted, scale: 10)
                let explicit = legacy?[2] ?? regexFirst(text, "^Kurswert in \(currency) (\(pdfNumber)) \(currency)$", options: .anchorsMatchLines)?[1]
                gross = try explicit.map(pdfAmount) ?? decimalString(rounded(decimalValue(try pdfAmount(value[2])) * rate))
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: try pdfAmount(value[2]), forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
            } else { gross = try pdfAmount(value[2]) }
            if let interest = regexFirst(text, "^St.ckzins Zinsvaluta \(pdfDay) [0-9]+ Tage (\(pdfNumber)) ([A-Z]{3})$", options: .anchorsMatchLines) {
                guard interest[2] == currency && currency == securityCurrency else { throw PortfolioIOError.invalid("Fremdwährungsstückzins benötigt eigene Zuordnung") }
                gross = decimalString(decimalValue(gross) + decimalValue(try pdfAmount(interest[1])))
            }
            for line in text.components(separatedBy: "\n") {
                let labels = "B.rsenplatzgeb.hr|Handelsplatzkosten|Handelsentgelt|Courtage|Provision|Grundgeb.hr|Eig\\. Spesen|Fremde Spesen|Transaktionsentgelt|Consorsbank Ausgabegeb.hr|Franz(?:oesische|.sische) Finanztransaktionssteuer|Spanische Finanztransaktionssteuer|KAPST|KIST|SOLZ|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer"
                let row = regexFirst(line, "^(?:abzgl\\. )?(" + labels + ")(?: .*?)? ([A-Z]{3}) (\(pdfNumber))$")
                    ?? regexFirst(line, "^(?:abzgl\\. )?(" + labels + ")(?: .*?)? (\(pdfNumber)) ([A-Z]{3})$").map { [$0[0], $0[1], $0[3], $0[2]] }
                if let row {
                    let category = regexFirst(row[1], "steuer|Solidarit|KAPST|KIST|SOLZ") == nil ? "FEE" : "TAX"
                    if row[2] == currency { try fee(row[3], currency, type: category) }
                    else if row[2] == securityCurrency, let rate = units.first(where: { $0.type == "GROSS_VALUE" })?.exchangeRate {
                        let amount = try pdfAmount(row[3]); units.append(TransactionUnit(type: category, amount: decimalString(rounded(decimalValue(amount) * decimalValue(rate))), currency: currency, forexAmount: amount, forexCurrency: securityCurrency, exchangeRate: rate))
                    } else { throw PortfolioIOError.invalid("Kostenwährung ohne belegten Wechselkurs") }
                }
            }
        } else {
            type = try pdfMatch(text, "^(?:\\* )?Wertpapier(kauf|verkauf)\\b", "Kauf/Verkauf")[1] == "kauf" ? "BUY" : "SELL"
            let day = try pdfMatch(text, "^Gesch.ftstag : (\(pdfDay))", "Geschäftstag")[1], time = regexFirst(text, "^Handelszeit : ([0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)?[1]
            date = try importDate(day + (time.map { " " + $0 } ?? ""))
            name = try pdfMatch(text, "^Wertpapier-Bezeichnung WPKNR/ISIN\\n(.+?) [A-Z0-9]{6}$", "Wertpapiername")[1]
            let position = regexFirst(text, "^(?:Summe )?St\\. (\(pdfNumber)) ([A-Z]{3}) (\(pdfNumber))", options: .anchorsMatchLines)
            let executionPrice: String
            if let position {
                shares = try importNumber(position[1], locale: "de"); securityCurrency = position[2]; executionPrice = position[3]
            } else {
                guard text.contains("Nennwert Zum Preis von") else { throw PortfolioIOError.invalid("Stückzahl oder Prozentnominale nicht erkannt") }
                let nominal = try pdfMatch(text, "^([A-Z]{3}) (\(pdfNumber)) (\(pdfNumber)) ?%$", "Nominale mit Prozentnotierung")
                shares = decimalString(decimalValue(try importNumber(nominal[2], locale: "de")) / 100)
                securityCurrency = nominal[1]; executionPrice = nominal[3]
            }
            let net = try pdfMatch(text, "^.*Zu Ihren (Lasten|Gunsten)(?: vor Steuern)?\\n.*?\\b\(pdfDay) ([A-Z]{3}) (\(pdfNumber))(-?)$", "Kontobetrag")
            currency = net[2]; amount = try pdfAmount(net[3])
            negativeSale = net[4] == "-"
            guard !negativeSale || (type == "SELL" && net[1] == "Lasten") else { throw PortfolioIOError.invalid("Negativer Kontobetrag ohne belegten Gebührenverkauf") }
            let value = regexFirst(text, "^(?:Kurswert|Gesamtkurswert) : ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
                ?? regexFirst(text, "^Summe St\\. \(pdfNumber) [A-Z]{3} \(pdfNumber) ([A-Z]{3}) (\(pdfNumber))$", options: .anchorsMatchLines)
            let rawGross: Decimal
            if let value { guard value[1] == securityCurrency else { throw PortfolioIOError.invalid("Kurswertwährung passt nicht zum Wertpapier") }; rawGross = decimalValue(try pdfAmount(value[2])) }
            else {
                guard text.contains("Festpreis pro Stück") else { throw PortfolioIOError.invalid("Kurswert fehlt") }
                rawGross = rounded(decimalValue(shares) * decimalValue(try importNumber(executionPrice, locale: "de")))
            }
            var rate = Decimal(1)
            if currency != securityCurrency {
                let quoted = decimalValue(try importNumber(pdfMatch(text, "(?:Umrechn\\. zum Dev\\. kurs|Umrechnung zum Devisenkurs) (\(pdfNumber))", "Devisenkurs")[1], locale: "de")); guard quoted > 0 else { throw PortfolioIOError.invalid("Ungültiger Devisenkurs") }
                rate = rounded(1 / quoted, scale: 10)
            }
            gross = decimalString(rounded(rawGross * rate))
            if let discount = regexFirst(text, "^\(pdfNumber)% Reduktion Kaufaufschlag : ([A-Z]{3}) (\(pdfNumber))-?$", options: .anchorsMatchLines) {
                guard type == "BUY", discount[1] == securityCurrency else { throw PortfolioIOError.invalid("Kaufaufschlag in abweichender Währung oder ohne Kauf") }
                let reduced = rawGross - decimalValue(try pdfAmount(discount[2]))
                guard reduced > 0 else { throw PortfolioIOError.invalid("Kaufaufschlagsrabatt überschreitet den Kurswert") }
                if currency == securityCurrency { gross = decimalString(reduced) }
                else {
                    let foreign = try pdfAmount(pdfMatch(text, "^Ausmachender Betrag : \(securityCurrency) (\(pdfNumber))$", "Rabattierter Fremdwährungsbetrag")[1])
                    let converted = try pdfAmount(pdfMatch(text, "^Umrechnung zum Devisenkurs \(pdfNumber) : \(currency) (\(pdfNumber))$", "Rabattierte Umrechnung")[1])
                    guard decimalValue(foreign) == reduced, converted == amount,
                        abs(rounded(reduced * rate) - decimalValue(converted)) <= Decimal(string: "0.01")! else {
                        throw PortfolioIOError.invalid("Comdirect-Fondsrabatt und Bankumrechnung stimmen nicht überein")
                    }
                    gross = converted; comdirectFXDiscount = true
                }
            }
            if currency != securityCurrency { units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: currency, forexAmount: decimalString(rawGross), forexCurrency: securityCurrency, exchangeRate: decimalString(rate))) }
            for line in (text.components(separatedBy: "Steuerliche Behandlung:").first ?? text).components(separatedBy: "\n") {
                if let row = regexFirst(line, "^(?:\(pdfNumber)% )?(Provision|Gesamtprovision|Umschreibeentgelt|Abwickl\\.entgelt Clearstream|B.rsenplatzabh.ng\\. Entgelt|Fremde Spesen|Abwicklungsentgelt|Transaktionsentgelt|Maklercourtage|Variable B.rsenspesen|Transaktionssteuer) : ([A-Z]{3}) (\(pdfNumber))-?$") {
                    let value = try pdfAmount(row[3]), category = row[1] == "Transaktionssteuer" ? "TAX" : "FEE"
                    if row[2] == currency { try fee(row[3], currency, type: category) }
                    else if row[2] == securityCurrency { units.append(TransactionUnit(type: category, amount: decimalString(rounded(decimalValue(value) * rate)), currency: currency, forexAmount: value, forexCurrency: securityCurrency, exchangeRate: decimalString(rate))) }
                    else { throw PortfolioIOError.invalid("Comdirect-Gebühr in dritter Währung") }
                }
            }
        }
        if bank == "Comdirect", text.contains("Steuerliche Behandlung:") {
            let sections = text.components(separatedBy: "Steuerliche Behandlung:"); guard sections.count == 2 else { throw PortfolioIOError.invalid("Mehrere Steuerbehandlungen benötigen separate Zuordnung") }
            let compact = sections[1].replacingOccurrences(of: "[\\s_]", with: "", options: .regularExpression)
            guard let tax = regexFirst(compact, "(abgef.hrteSteuern|erstatteteSteuern)([A-Z]{3})([+-]?[0-9.]+,[0-9]{2})(?:([A-Z]{3})([+-]?[0-9.]+,[0-9]{2}))?"),
                (tax[4].isEmpty ? tax[2] : tax[4]) == currency else { throw PortfolioIOError.invalid("Zugehörige Steuerbehandlung nicht vollständig erkannt") }
            var value = decimalValue(try pdfAmount(tax[5].isEmpty ? tax[3] : tax[5]))
            if !tax[4].isEmpty {
                guard type == "SELL", currency == securityCurrency, !negativeSale else { throw PortfolioIOError.invalid("Mehrwährungssteuer nur für belegten Fremdwährungskonto-Verkauf unterstützt") }
                try validateComdirectTradeTaxCurrencies(sections[1], tax: tax, beforeAmount: amount, currency: currency, date: date)
            }
            if let credit = regexFirst(compact, "\\(angerechneteausl.ndischeQuellensteuer:\(currency)([0-9.]+,[0-9]{2})\\)") { value += decimalValue(try pdfAmount(credit[1])) }
            guard !negativeSale || value == 0 else { throw PortfolioIOError.invalid("Negativer Verkauf mit zusätzlicher Steuer benötigt separate Zuordnung") }
            if tax[1].hasPrefix("erstattete") {
                refund = value
                if let fx = units.first(where: { $0.type == "GROSS_VALUE" }), let rate = fx.exchangeRate {
                    refundUnits = [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(refund), currency: currency, forexAmount: decimalString(rounded(refund / decimalValue(rate), mode: .bankers)), forexCurrency: securityCurrency, exchangeRate: rate)]
                }
            }
            else { try fee(decimalString(value).replacingOccurrences(of: ".", with: ","), currency, type: "TAX"); amount = decimalString(decimalValue(amount) + (type == "BUY" ? value : -value)) }
        }
        guard units.allSatisfy({ $0.currency == currency }) else { throw PortfolioIOError.invalid("Kosten in anderer Währung benötigen belegte Umrechnung") }
        let charges = units.filter { ["FEE", "TAX"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        // PP separates a sale whose charges exceed proceeds into a gross sale and FEES.
        // Require every displayed charge to reconcile to the signed bank debit first.
        if negativeSale {
            guard charges > decimalValue(gross), charges - decimalValue(gross) == decimalValue(amount),
                units.allSatisfy({ $0.type != "TAX" || decimalValue($0.amount) == 0 }) else {
                throw PortfolioIOError.invalid("Negativer Verkauf: Gebühren und Kontobelastung stimmen nicht überein")
            }
            let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
            let grossUnits = units.filter { $0.type == "GROSS_VALUE" }
            var feeUnits: [TransactionUnit] = []
            if let fx = grossUnits.first, let rate = fx.exchangeRate {
                // Original AccountTransaction FEES carries a gross unit here; the editor
                // helper deliberately does not expose this specialized import operation.
                feeUnits = [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(charges), currency: currency, forexAmount: decimalString(rounded(charges / decimalValue(rate))), forexCurrency: securityCurrency, exchangeRate: rate)]
            }
            try appendImportTransaction(&result, context, type: "SELL", date: date, amount: gross, currency: currency, shares: shares, securityID: security.id, units: grossUnits, note: bank + " · Verkauf vor Gebühren")
            try appendImportTransaction(&result, context, type: "FEES", date: date, amount: decimalString(charges), currency: currency, shares: shares, securityID: security.id, units: feeUnits, note: bank + " · Gebühren übersteigen Verkaufserlös")
            return result
        }
        if bank == "Comdirect", currency != securityCurrency,
            let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) {
            let expected = decimalValue(amount) + (type == "BUY" ? -charges : charges)
            if expected != decimalValue(gross), abs(expected - decimalValue(gross)) <= Decimal(string: "0.01")! {
                let old = units[index]
                let tx = Transaction(id: "preview", ownerType: "portfolio", ownerId: context.portfolioId ?? "", type: type, date: date, amount: amount, currency: currency, shares: shares, units: units)
                units[index] = try buildGrossValueUnit(transaction: tx, forexAmount: old.forexAmount!, forexCurrency: old.forexCurrency!, exchangeRate: old.exchangeRate!)
                gross = decimalString(expected)
            }
        }
        if comdirectFXDiscount, let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) {
            let transaction = Transaction(id: "preview", ownerType: "portfolio", ownerId: context.portfolioId ?? "", type: type, date: date, amount: amount, currency: currency, shares: shares, units: units)
            units[index] = try correctComdirectDiscountGross(transaction, original: units[index])
        }
        guard decimalValue(gross) + (type == "BUY" ? charges : -charges) == decimalValue(amount) else { throw PortfolioIOError.invalid("Brutto-/Nettoabgleich fehlgeschlagen; weitere Gebühren, Steuern oder Teilbuchungen") }
        let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
        try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: currency, shares: shares, securityID: security.id, units: units, note: bank + " · Wertpapierabrechnung")
        if refund > 0 { try appendImportTransaction(&result, context, type: "TAX_REFUND", date: refundDate ?? String(date.prefix(10)) + "T00:00:00", amount: decimalString(refund), currency: currency, shares: shares, securityID: security.id, units: refundUnits, note: bank + " · Steuererstattung") }
    } catch { result.errors.append(error.localizedDescription) }
    return result
}

// PP interprets currency nominal amounts as percentage-quoted bond quantities.
func ingNominalShares(_ text: String) throws -> String {
    if let stock = regexFirst(text, "^Nominale (?:St.ck )?(\(pdfNumber))(?: St.ck)?$", options: .anchorsMatchLines) { return try importNumber(stock[1], locale: "de") }
    let bond = regexFirst(text, "^Nominale [A-Z]{3} (\(pdfNumber))$", options: .anchorsMatchLines) ?? regexFirst(text, "^Nominale (\(pdfNumber)) [A-Z]{3}$", options: .anchorsMatchLines)
    guard let bond else { throw PortfolioIOError.invalid("Nominalstückzahl nicht erkannt") }
    return decimalString(decimalValue(try importNumber(bond[1], locale: "de")) / 100)
}
