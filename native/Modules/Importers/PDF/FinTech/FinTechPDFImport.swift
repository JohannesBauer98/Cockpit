import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Independent Swift port of bounded FinTechGroupBankPDFExtractor PP0.90.0 layouts.
// Original parser units (including explicit zeros) and financial semantics are retained.
import Foundation
import PortfolioCore

func isFinTechDocument(_ text: String) -> Bool {
    regexFirst(text, "^(?:biw AG|FinTech Group Bank AG|flatex Bank AG|flatexDEGIRO Bank (?:AG|SE)|ﬂatexDEGIRO Bank AG)(?: - .*)?$", options: .anchorsMatchLines) != nil
}

struct FinTechAmount {
    let amount: String
    let currency: String
}

func finTechMoney(_ body: String, label: String, required: Bool = true) throws -> FinTechAmount? {
    let before = regexMatches(body, "(?:^| )\(label)[: ]+([A-Z]{3}) +(-?\(pdfNumber))$", options: .anchorsMatchLines)
    let after = regexMatches(body, "(?:^| )\(label)[: ]+(-?\(pdfNumber)) +([A-Z]{3})$", options: .anchorsMatchLines)
    let values = try before.map { FinTechAmount(amount: try importNumber($0[2], locale: "de", precision: 2), currency: try importCurrency($0[1])) } + after.map { FinTechAmount(amount: try importNumber($0[1], locale: "de", precision: 2), currency: try importCurrency($0[2])) }
    guard values.count <= 1, !required || values.count == 1 else { throw PortfolioIOError.invalid("Flatex: Betrag fehlt oder ist mehrdeutig (Brutto/Netto/Kosten prüfen)") }
    return values.first
}

func finTechBody(_ text: String) -> String {
    var lines: [String] = []
    for line in text.components(separatedBy: "\n") {
        if regexFirst(line, "^(?:\\*+ (?:Enthalten|Einbehaltene|Einbehalten)\\b|Enthalten sind folgende Steuern \\()") != nil { break }
        lines.append(line)
    }
    return lines.joined(separator: "\n")
}

func finTechNote(_ text: String) throws -> String? {
    let direct = regexMatches(text, "((?:Transaktion-Nr\\.|Transaktionsnummer)[: ]+)([0-9]+)")
    let next = regexMatches(text, "((?:Transaktion-Nr\\.|Transaktionsnummer)[: ]*)\\n([0-9]+)")
    let notes = Set((direct + next).map { $0[1].trimmingCharacters(in: .whitespaces) + " " + $0[2] })
    guard notes.count <= 1 else { throw PortfolioIOError.invalid("Flatex: mehrere Transaktionsnummern in Einzelabrechnung") }
    return notes.first
}

func finTechUnits(_ body: String, currency: String, fx: FinTechFX?, omitsForeignFee: Bool, refund: String?) throws -> [TransactionUnit] {
    var units: [TransactionUnit] = []
    // PP processes withholding first, then aggregate withholding/KESt, then the three fees.
    for (label, type) in [("Gez\\. (?:Quellenst\\.|Quellensteuer)", "TAX"), ("\\*+ *Einbeh\\. (?:Steuer|KESt)", "TAX"), ("\\*+ *Einbeh\\. SichSt", "TAX"), ("Provision", "FEE"), ("Eigene Spesen", "FEE"), ("\\* *Fremde Spesen", "FEE"), ("Gesamtgeb.hr", "FEE")] {
        if let value = try finTechMoney(body, label: label, required: false) {
            // Original recognizes a leading "* Fremde Spesen", but not "*Fremde Spesen".
            // Preserve that zero-unit omission; a nonzero omitted fee is a material contradiction.
            if label == "\\* *Fremde Spesen", omitsForeignFee {
                guard decimalValue(value.amount) == 0 else { throw PortfolioIOError.invalid("Flatex: Originalparser lässt diese nichtnullige Fremdspesen-Zeile aus") }
                continue
            }
            if decimalValue(value.amount) < 0 {
                if label == "\\*+ *Einbeh\\. (?:Steuer|KESt)", value.amount == refund { continue }
                throw PortfolioIOError.invalid("Flatex: Steuererstattung benötigt eigene Regeln")
            }
            if value.currency == currency {
                units.append(TransactionUnit(type: type, amount: value.amount, currency: currency))
            } else if value.currency == "USD", let fx {
                units.append(TransactionUnit(type: type, amount: try fx.euro(value.amount), currency: currency, forexAmount: value.amount, forexCurrency: "USD", exchangeRate: fx.inverse))
            } else if currency == "USD", value.currency == "EUR", type == "TAX", value.amount == "0", fx != nil {
                // The summary shows a zero withholding amount in the tax currency.
                units.append(TransactionUnit(type: type, amount: "0", currency: currency))
            } else { throw PortfolioIOError.invalid("Flatex: nicht belegte Fremdwährungskosten") }
        }
    }
    // Named top-level amounts may be blank, but cannot silently contain malformed/nonstandard money.
    for line in body.components(separatedBy: "\n") {
        if let label = regexFirst(line, "(?:\\*+ *Einbeh\\. (?:Steuer|KESt|SichSt)|Provision|Eigene Spesen|\\* *Fremde Spesen|Gesamtgeb.hr|Gez\\. (?:Quellenst\\.|Quellensteuer))[: ]+(.*)$"),
           !label[1].trimmingCharacters(in: .whitespaces).isEmpty,
           regexFirst(label[1], "^(?:[A-Z]{3} +-?\(pdfNumber)|-?\(pdfNumber) +[A-Z]{3})$") == nil {
            throw PortfolioIOError.invalid("Flatex: Kosten-/Steuerzeile nicht vollständig erkannt")
        }
    }
    return units
}

func finTechPurchaseRefund(_ text: String, body: String) throws -> String? {
    guard let tax = try finTechMoney(body, label: "\\*\\*Einbeh\\. Steuer", required: false),
          decimalValue(tax.amount) < 0 else { return nil }
    guard tax.currency == "EUR", text.contains("negative Werte bedeuten Steuererstattung") else {
        throw PortfolioIOError.invalid("Flatex: the purchase tax refund has no verified EUR breakdown.")
    }
    let components = ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"]
    let amounts = try components.map { try finTechMoney(text, label: $0)! }
    guard amounts.allSatisfy({ $0.currency == "EUR" && decimalValue($0.amount) <= 0 }),
          amounts.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount) else {
        throw PortfolioIOError.invalid("Flatex: the purchase tax refund does not match its components.")
    }
    return tax.amount
}

private func finTechSaleRefund(_ text: String, body: String) throws -> String? {
    guard let tax = try finTechMoney(body, label: "\\*+ *Einbeh\\. (?:Steuer|KESt)", required: false),
          decimalValue(tax.amount) < 0 else { return nil }
    let breakdown = try ["Kapitalertragsteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try finTechMoney(text, label: $0, required: false)
    }
    let reconciles = breakdown.count == 3
        && breakdown.allSatisfy { $0.currency == tax.currency && decimalValue($0.amount) <= 0 }
        && breakdown.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == decimalValue(tax.amount)
    let referencesTaxReport = breakdown.isEmpty
        && regexFirst(text, "^\\*+ Einbehaltene Kapitaler(?:tr|str)agsteuer\\. Details dazu finden Sie im Steuerreport$", options: .anchorsMatchLines) != nil
    guard tax.currency == "EUR", reconciles || referencesTaxReport else {
        throw PortfolioIOError.invalid("Flatex: the sale tax refund has no verified EUR breakdown or tax report reference.")
    }
    return tax.amount
}

func parseFinTechPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let text = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression) }.joined(separator: "\n")
    var result = ImportPreview(source: "Flatex / FinTech Group Bank")
    do {
        guard regexFirst(text, "(?i)Storno|Stornierung|Reklassifiz") == nil else { throw PortfolioIOError.invalid("Flatex-Storno benötigt die ursprüngliche Buchung") }
        if regexFirst(text, "^Stamp Duty aus Dividenden-Reinvestment$", options: .anchorsMatchLines) != nil {
            try appendFinTechReinvestmentFee(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Stockdividende$", options: .anchorsMatchLines) != nil {
            try appendFinTechStockDividend(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Rechnungsabschluss: \(pdfDay) - \(pdfDay)$", options: .anchorsMatchLines) != nil {
            try appendFinTechInterestClosing(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Kontoauszug Nr", options: .anchorsMatchLines) != nil {
            if regexFirst(text, "^Kontoauszug Nr\\.: [0-9]+/[0-9]{4}$", options: .anchorsMatchLines) != nil {
                try appendFinTechWrappedCashStatement(text, context: context, result: &result)
            } else {
                try appendFinTechCashStatement(text, context: context, result: &result)
            }
            return result
        }
        if text.components(separatedBy: "\n").contains("Sammelabrechnung (Kauf/-verkauf Kryptowerte)") {
            try appendFinTechCrypto(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Sammelabrechnung \\(Wertpapierkauf/-verkauf\\)$", options: .anchorsMatchLines) != nil {
            try appendFinTechTradeSummary(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Gutschrifts- */ *Belastungsanzeige$", options: .anchorsMatchLines) != nil {
            if regexFirst(text, "^Depoteingang ", options: .anchorsMatchLines) != nil {
                try appendFinTechIncomingLots(text, context: context, result: &result)
            } else {
                try appendFinTechRedemptions(text, context: context, result: &result)
            }
            return result
        }
        if regexFirst(text, "^Ertragsmitteilung - thesaurierender (?:transparenter|intransparenter) Fonds$", options: .anchorsMatchLines) != nil {
            try appendFinTechAccumulationTax(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Ertragsmitteilung - aussch.ttender/teilthesaurierender Fonds$", options: .anchorsMatchLines) != nil,
           let net = try finTechMoney(text, label: "Endbetrag"), decimalValue(net.amount) < 0 {
            try appendFinTechNegativeDistribution(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Wertpapierabrechnung Vorabpauschale gem\\. § 18 InvStG$", options: .anchorsMatchLines) != nil {
            try appendFinTechAdvanceTax(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Spitzenregulierung in ", options: .anchorsMatchLines) != nil {
            try appendFinTechFractionalSale(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^Wertpapierabrechnung Kauf$", options: .anchorsMatchLines) != nil,
           regexFirst(text, "^Ausgef.hrt[: ]+\(pdfNumber) (?:EUR|USD)(?: |$)", options: .anchorsMatchLines) != nil {
            try appendFinTechNominalPurchase(text, context: context, result: &result)
            return result
        }
        if regexFirst(text, "^(?:Dividendengutschrift(?: f.r .*Wertpapiere)?|Ertragsmitteilung - aussch.ttender/teilthesaurierender Fonds)$", options: .anchorsMatchLines) != nil,
           let net = try finTechMoney(finTechBody(text), label: "Endbetrag"), ["USD", "CHF"].contains(net.currency) {
            try appendFinTechForeignCashIncome(text, context: context, result: &result)
            return result
        }
        guard regexFirst(text, "^(?:Sammelabrechnung|Kontoauszug|Depotauszug|Vorabpauschale(?:$| zum )|.*Crypto|.*Krypto|Best.tigung Dividendenaussch.ttung mit Neuanlage)", options: [.anchorsMatchLines, .caseInsensitive]) == nil else { throw PortfolioIOError.invalid("Flatex: Sammel-/Konto-/Steuer-/Krypto- oder Neuanlagebeleg benötigt eigene Regeln") }
        let trades = regexMatches(text, "^Wertpapierabrechnung (Kauf|Verkauf)(?: Fonds/Zertifikate)?$", options: .anchorsMatchLines)
        let incomes = regexMatches(text, "^(Dividendengutschrift(?: f.r .*Wertpapiere)?|Ertragsmitteilung - aussch.ttender/teilthesaurierender Fonds|Zinsgutschrift(?: für Wertpapiere)?)$", options: .anchorsMatchLines)
        guard trades.count + incomes.count == 1 else { throw PortfolioIOError.invalid("Flatex: genau eine unterstützte Einzelabrechnung erwartet") }
        let body = finTechBody(text)
        let positions = regexMatches(body, "^Nr\\. *[0-9]+(?:/[0-9]+)? +(.+?) +\\(([A-Z]{2}[A-Z0-9]{9}[0-9])/([A-Z0-9]{6})\\) *$", options: .anchorsMatchLines)
        guard positions.count == 1 else { throw PortfolioIOError.invalid("Flatex: genau eine Wertpapierposition mit ISIN/WKN erwartet") }
        let position = positions[0], net = try finTechMoney(text, label: "Endbetrag")!
        guard net.currency == "EUR" else { throw PortfolioIOError.invalid("Flatex: derzeit nur belegte EUR-Einzelabrechnungen") }
        for line in body.components(separatedBy: "\n") {
            let money = "(?:[A-Z]{3} +-?\(pdfNumber)|-?\(pdfNumber) +[A-Z]{3})"
            if regexFirst(line, "\(money)$") != nil {
                let labels = "Kurswert|Kurs|pro St.ck|St\\./Nominale|Bruttodividende|Bruttoaussch.ttung|Zinsbetrag|Endbetrag|Provision|Eigene Spesen|\\* *Fremde Spesen|Gesamtgeb.hr|\\*+ *Einbeh\\. (?:Steuer|KESt|SichSt)|Gez\\. (?:Quellenst\\.|Quellensteuer)|grundlage|Bemessungsgrundlage|stellung|Teilfreistellung|Ver.u.erung"
                guard regexFirst(line, "(?:^| )(?:\(labels))[: ]+\(money)$") != nil else { throw PortfolioIOError.invalid("Flatex: Geldzeile ohne bekannte Brutto-/Kosten-/Informationszuordnung") }
            }
        }
        let declaredRates = regexMatches(body, "^Devisenkurs[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
        guard declaredRates.count <= 1, regexMatches(body, "Devisenkurs[: ]").count == declaredRates.count + regexMatches(body, "^Devisenkurs[: ]*(?:Provision|Eigene Spesen|$)", options: .anchorsMatchLines).count else { throw PortfolioIOError.invalid("Flatex: mehrere Devisenkurse im Einzelbeleg") }
        let quotedRate = try declaredRates.first.map { try importNumber($0[1], locale: "de", precision: 10) }
        let fx = try declaredRates.first.map { try FinTechFX($0[1]) }
        let omitsForeignFee = regexFirst(raw, "^\\*Fremde Spesen[: ]", options: .anchorsMatchLines) != nil
        let purchaseRefund = trades.first?[1] == "Kauf" && fx == nil ? try finTechPurchaseRefund(text, body: body) : nil
        let saleRefund = trades.first?[1] == "Verkauf" && (quotedRate == nil || quotedRate == "1")
            ? try finTechSaleRefund(text, body: body) : nil
        let refund = purchaseRefund ?? saleRefund
        var units = try finTechUnits(body, currency: net.currency, fx: fx, omitsForeignFee: omitsForeignFee, refund: refund)
        if omitsForeignFee {
            result.warnings.append("Die separat beginnende Nullzeile *Fremde Spesen wird wie im Original ohne zusätzliche Gebühren-Unit übernommen.")
        }
        let type: String, date: String, shares: String, name: String, gross: FinTechAmount
        var exDate: String?
        let securityCurrency: String
        if let trade = trades.first {
            type = trade[1] == "Kauf" ? "BUY" : "SELL"
            guard position[1].hasPrefix(trade[1] + " ") else { throw PortfolioIOError.invalid("Flatex: Positionsart widerspricht Dokumenttitel") }
            name = String(position[1].dropFirst(trade[1].count + 1))
            let rows = regexMatches(body, "^Ausgef.hrt[: ]+(\(pdfNumber)) +(St\\.|Stk)(?: |$)", options: .anchorsMatchLines)
            guard rows.count == 1, regexMatches(body, "^Ausgef.hrt", options: .anchorsMatchLines).count == 1 else { throw PortfolioIOError.invalid("Flatex: genau eine Stückausführung erwartet; Nominalabrechnung bleibt geschützt") }
            shares = try importNumber(rows[0][1], locale: "de")
            let prices = regexMatches(body, "^Kurs[: ]+(\(pdfNumber)) +([A-Z]{3})(?: |$)", options: .anchorsMatchLines)
            guard prices.count == 1 else { throw PortfolioIOError.invalid("Flatex: Kurs oder Prozentnotierung benötigt eigene Regeln") }
            securityCurrency = prices[0][2]
            guard securityCurrency == "EUR" || (type == "SELL" && securityCurrency == "USD" && fx != nil) else { throw PortfolioIOError.invalid("Flatex: Fremdwährungskauf oder unbelegter Währungspfad") }
            let dates = regexMatches(body, "(?:Handelstag|Schlusstag) +(\(pdfDay))"), times = regexMatches(body, "Ausf.hrungszeit +([0-9]{2}:[0-9]{2})")
            guard dates.count == 1, times.count <= 1 else { throw PortfolioIOError.invalid("Flatex: Handelstag oder Uhrzeit nicht eindeutig") }
            date = try importDate(dates[0][1] + (times.first.map { " " + $0[1] } ?? ""))
            gross = try finTechMoney(body, label: "Kurswert")!
            guard regexFirst(body, "Zinsbetrag|Ausgabeaufschlag") == nil else { throw PortfolioIOError.invalid("Flatex: Stückzinsen/Ausgabeaufschlag benötigen eigene Bruttozuordnung") }
            let signedNet = decimalValue(net.amount)
            guard type == "BUY" ? signedNet < 0 : signedNet != 0 else {
                throw PortfolioIOError.invalid("Flatex: the purchase debit or nonzero sale settlement has an invalid direction.")
            }
            if saleRefund != nil || (type == "SELL" && signedNet < 0) {
                let price = decimalValue(try importNumber(prices[0][1], locale: "de"))
                guard securityCurrency == "EUR", price > 0,
                      rounded(price * decimalValue(shares)) == decimalValue(gross.amount) else {
                    throw PortfolioIOError.invalid("Flatex: the price and quantity do not reconcile with the EUR sale gross.")
                }
            }
        } else {
            type = "DIVIDENDS"; name = position[1]
            let rows = regexMatches(body, "^St\\.[: ]+(\(pdfNumber))(?: |$)", options: .anchorsMatchLines)
            let nominal = regexMatches(body, "^St\\./Nominale[: ]+(\(pdfNumber)) +(EUR|USD)$", options: .anchorsMatchLines)
            guard rows.count + nominal.count == 1, nominal.isEmpty || incomes[0][1].hasPrefix("Zinsgutschrift") else { throw PortfolioIOError.invalid("Flatex: exactly one income position and a verified bond denomination are required.") }
            shares = try rows.first.map { try importNumber($0[1], locale: "de") } ?? decimalString(decimalValue(try importNumber(nominal[0][1], locale: "de")) / 100)
            let dates = regexMatches(body, "^Valuta[: ]+(\(pdfDay))", options: .anchorsMatchLines)
            guard dates.count == 1 else { throw PortfolioIOError.invalid("Flatex: Ertragsvaluta nicht eindeutig") }
            date = try importDate(dates[0][1])
            let exDates = regexMatches(body, "^Extag[: ]+(\(pdfDay))", options: .anchorsMatchLines)
            guard exDates.count <= 1 else { throw PortfolioIOError.invalid("Flatex: Ex-Datum mehrdeutig") }
            exDate = try exDates.first.map { try importDate($0[1]) }
            gross = try finTechMoney(body, label: "(?:Bruttodividende|Bruttoaussch.ttung|Zinsbetrag)")!
            securityCurrency = gross.currency
            guard securityCurrency == "EUR" || (securityCurrency == "USD" && fx != nil) else { throw PortfolioIOError.invalid("Flatex: unbelegter Fremdwährungsertrag") }
            if nominal.first?[2] == "USD" {
                let yields = regexMatches(body, "(?:^| )Ertrag[: ]+(\(pdfNumber)) %$", options: .anchorsMatchLines)
                guard securityCurrency == "USD", yields.count == 1,
                      rounded(decimalValue(shares) * decimalValue(try importNumber(yields[0][1], locale: "de", precision: 10))) == decimalValue(gross.amount) else {
                    throw PortfolioIOError.invalid("Flatex: the foreign bond nominal and coupon rate contradict its interest amount.")
                }
            }
            guard decimalValue(net.amount) > 0 else { throw PortfolioIOError.invalid("Flatex: negative/steuerfreie Erträge oder Thesaurierung benötigen eigene Regeln") }
        }
        guard decimalValue(shares) > 0, decimalValue(gross.amount) >= 0 else { throw PortfolioIOError.invalid("Flatex: Stückzahl oder Bruttowährung ungültig") }
        let grossEuro: String
        if securityCurrency == "USD", let fx {
            guard gross.currency == (type == "DIVIDENDS" ? "USD" : "EUR") else { throw PortfolioIOError.invalid("Flatex: Brutto-/Kurswährungen widersprüchlich") }
            grossEuro = type == "DIVIDENDS" ? try fx.euro(gross.amount) : gross.amount
            let dollars = type == "DIVIDENDS" ? gross.amount : try fx.dollars(gross.amount)
            units.insert(TransactionUnit(type: "GROSS_VALUE", amount: grossEuro, currency: "EUR", forexAmount: dollars, forexCurrency: "USD", exchangeRate: fx.inverse), at: 0)
        } else {
            guard gross.currency == net.currency, quotedRate == nil || decimalValue(quotedRate!) == 1,
                  units.allSatisfy({ $0.forexCurrency == nil }) else { throw PortfolioIOError.invalid("Flatex: Fremdwährung passt nicht zur EUR-Abrechnung") }
            grossEuro = gross.amount
        }
        let charges = units.filter { $0.type != "GROSS_VALUE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let expected = decimalValue(grossEuro) + (type == "BUY" ? charges : -charges)
        let signedNet = decimalValue(net.amount)
        let fees = units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let saleProceeds = decimalValue(grossEuro) - (charges - fees)
        let separateFees = type == "SELL" && securityCurrency == "EUR" && expected < 0 && signedNet < 0
            && fees > 0 && saleProceeds > 0 && units.allSatisfy { $0.type == "FEE" || $0.type == "TAX" }
        guard (expected >= 0 || separateFees),
              (type == "BUY" ? -expected : expected) - (refund.map(decimalValue) ?? 0) == signedNet else {
            throw PortfolioIOError.invalid("Flatex: Brutto, Kosten/Steuern und Nettobetrag stimmen nicht überein")
        }
        let security = try importSecurity(&result, context, name: name, isin: position[2], wkn: position[3], currency: securityCurrency)
        guard security.currency == securityCurrency else { throw PortfolioIOError.invalid("Flatex: abweichende vorhandene Wertpapierwährung benötigt Original-FX-Nachweis") }
        let note = try finTechNote(text)
        let tradeAmount = separateFees ? saleProceeds : expected
        let tradeUnits = separateFees ? units.filter { $0.type == "TAX" && decimalValue($0.amount) > 0 } : units
        try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(tradeAmount),
                                    currency: net.currency, shares: shares, securityID: security.id, units: tradeUnits, note: note)
        if let refund {
            guard type != "BUY" || note != nil else { throw PortfolioIOError.invalid("Flatex: the tax refund must identify the purchase.") }
            try appendImportTransaction(&result, context, type: "TAX_REFUND", date: date, amount: absolute(refund), currency: net.currency, shares: shares, securityID: security.id, note: note)
        }
        if separateFees {
            try appendImportTransaction(&result, context, type: "FEES", date: date, amount: decimalString(fees), currency: net.currency, shares: shares, securityID: security.id, note: note)
            result.warnings.append("The Flatex sale and its cash adjustments are imported together. Their net cash movement is "
                                   + net.amount + " " + net.currency + ".")
        }
        if refund != nil || separateFees {
            result.atomicBookingGroups = [result.transactions.map(\.id)]
        }
        if type == "DIVIDENDS" { result.transactions[result.transactions.count - 1].exDate = exDate }
    } catch {
        result.errors.append(error.localizedDescription)
        result.transactions = []; result.securities = []; result.atomicBookingGroups = nil
    }
    return result
}
