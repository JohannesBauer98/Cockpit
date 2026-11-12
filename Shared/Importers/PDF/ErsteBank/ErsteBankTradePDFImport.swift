import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Buy, sell, and fund savings plan transactions based on ErsteBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

func parseErsteLegacyTrade(_ lines: [String], buy: Bool, context: ImportContext, result: inout ImportPreview) throws {
    let chargeLabels = ["Tradinggebühren", "WP-Kommission", "FX-Kommission", "Devisenprovision"]
    let priceField = "^Preis: ([A-Z]{3}) (\(ersteNumber))$"
    let gross = try ersteField(lines, "(?:^| )Kurswert: ([A-Z]{3}) (\(ersteNumber))$", "Kurswert").fields
    let price = try ersteField(lines, priceField, "Ausführungskurs").fields
    let shares = try ersteDecimal(ersteField(lines, "^Stück: (\(ersteNumber))(?: .*)?$", "Stückzahl").fields[1])
    let grossAmount = try ersteDecimal(gross[2])
    let currency = gross[1]
    guard shares > 0, grossAmount > 0, price[1] == currency else {
        throw ersteError("Kurswert, Stückzahl und Ausführungskurs sind widersprüchlich.")
    }

    let net = try ersteField(lines, "(?:^| )Gesamtbetrag *: EUR (\(ersteNumber))$", "EUR-Gesamtbetrag").fields
    let amount = rounded(try ersteDecimal(net[1]))
    guard amount > 0, !lines.contains(where: { regexFirst($0, #" KESt(?: [A-Z]{1,3})? [A-Z]{3} [0-9.,]+-?$"#) != nil }) else {
        throw ersteError("Ein separater KESt-Ausgleich lässt sich nicht sicher mit dem belasteten Kaufbetrag abstimmen.")
    }
    let date = try ersteField(lines, "^Ausführungsdatum: (\(ersteDay)|\(ersteLongDay)) Ausführungszeit: ([0-9:]+)$",
        "Ausführungsdatum und -zeit").fields
    let execution = try ersteDate(date[1], time: date[2])
    let security = try ersteField(lines, "^Wertpapier: (.+)$", "Wertpapier")
    let isin = try ersteField(lines, "^WP-Kenn-Nr\\.? *: (\(ersteISIN))(?: .*)?$", "ISIN")
    guard (1...3).contains(isin.index - security.index) else { throw ersteError("Die Wertpapierbezeichnung ist mehrdeutig.") }
    let suffixes = "(?:\(chargeLabels.joined(separator: "|"))|Gesamtbetrag) *:"
    func stripSuffix(_ value: String) -> String {
        regexFirst(value, "^(.+?) \(suffixes)")?[1] ?? value
    }
    var name = stripSuffix(security.fields[1])
    let continuation = lines[(security.index + 1)..<isin.index].filter {
        regexFirst($0, "^\(suffixes)") == nil
    }
    guard continuation.count <= 1 else { throw ersteError("Die Wertpapierbezeichnung ist mehrdeutig.") }
    if let next = continuation.first { name += " " + stripSuffix(next) }

    let charges = try chargeLabels.compactMap { label -> (currency: String, value: Decimal)? in
        guard let fields = try ersteOptional(lines, "(?:^| )\(label): ([A-Z]{3}) (\(ersteNumber))-?$", label)
        else { return nil }
        return (fields[1], try ersteDecimal(fields[2]))
    }
    let nav = try ersteOptional(lines, "^NAV: ([A-Z]{3}) (\(ersteNumber))$", "Nettoinventarwert")
    var units: [TransactionUnit] = []
    if currency == "EUR" {
        guard charges.allSatisfy({ $0.currency == "EUR" }),
            !lines.contains(where: { $0.contains("Devisenkurs:") })
        else { throw ersteError("EUR-Kauf oder -Verkauf enthält nicht zugeordnete Fremdwährungskosten.") }
        units = charges.map { ersteUnit("FEE", rounded($0.value)) }
        let costs = charges.reduce(Decimal.zero) { $0 + $1.value }
        guard rounded(grossAmount + (buy ? costs : -costs)) == amount else {
            throw ersteError("Kurswert, Kosten und Gesamtbetrag stimmen nicht überein.")
        }
        if charges.isEmpty, let nav {
            let issuePrice = try ersteDecimal(price[2])
            let navValue = try ersteDecimal(nav[2])
            let load = rounded(shares * (rounded(issuePrice) - rounded(navValue)))
            guard buy, nav[1] == "EUR", navValue > 0, load >= 0, load < amount,
                abs(rounded(shares * issuePrice) - grossAmount) <= Decimal(string: "0.02")!
            else { throw ersteError("Der Ausgabeaufschlag lässt sich nicht aus den Fondspreisen ableiten.") }
            if load > 0 { units.append(ersteUnit("FEE", load)) }
        }
    } else {
        let foreignNet = try ersteDecimal(ersteField(lines,
            "(?:^| )Gesamtbetrag *: \(currency) (\(ersteNumber))$", "Fremdwährungs-Gesamtbetrag").fields[1])
        let quote = try ersteDecimal(ersteField(lines,
            "(?:^| )Devisenkurs: (\(ersteNumber))$", "Devisenkurs").fields[1], precision: 10)
        let costs = charges.reduce(Decimal.zero) { $0 + $1.value }
        guard nav == nil, charges.allSatisfy({ $0.currency == currency }) else {
            throw ersteError("Beim Fremdwährungsfonds sind Gebühren und Nettoinventarwert nicht einheitlich abgerechnet.")
        }
        let rate = try ersteRate(quote, inverse: false)
        guard grossAmount + (buy ? costs : -costs) == foreignNet, rounded(foreignNet * rate) == amount else {
            throw ersteError("Devisenkurs, Kurswert, Kosten und Kontobelastung stimmen nicht überein.")
        }
        units = charges.map {
            ersteUnit("FEE", rounded($0.value * rate), foreign: rounded($0.value), currency: currency, rate: rate)
        }
        let costsInEUR = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let cashGross = amount + (buy ? -costsInEUR : costsInEUR)
        guard !buy || rounded(cashGross / rate) == rounded(grossAmount) else {
            throw ersteError("Der ausgewiesene Fremdwährungs-Kurswert weicht vom aus der Kontobelastung berechneten Wert ab.")
        }
        let converted = ersteUnit("GROSS_VALUE", cashGross, foreign: rounded(grossAmount), currency: currency, rate: rate)
        units.insert(converted, at: buy ? units.count : 0)
    }

    try ersteAppend(&result, context, type: buy ? "BUY" : "SELL", date: execution, amount: amount, shares: shares,
        name: name, isin: isin.fields[1], securityCurrency: currency, units: units, note: ersteReference(lines))
}

func parseErsteModernTrade(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let order = try ersteField(Array(lines.prefix(5)), "^(Kauf|Verkauf) .+$", "Auftragsart").fields[1]
    let buy = order == "Kauf"
    let compact = lines.map { $0.replacingOccurrences(of: " ", with: "") }
    let settlement = try ersteField(compact,
        "^Zu(Lasten|Gunsten).+?(\(ersteDay))(\(ersteCents))EUR$", "Verrechnungskonto")
    guard (buy ? settlement.fields[1] == "Lasten" : settlement.fields[1] == "Gunsten") else {
        throw ersteError("Belastung bzw. Gutschrift widerspricht der Auftragsart.")
    }
    let statement = Array(lines.prefix(settlement.index + 1))
    let amount = try ersteDecimal(settlement.fields[3])
    let security = try ersteField(statement, "^(\(ersteISIN)) (.+?)(?: Kupon: .*)?$", "Wertpapier")
    let execution = try ersteField(statement,
        "^(?:.* )?Ausführungszeit:? ([0-9:]+) Schlusstag:? (\(ersteDay))(?: .*)?$", "Ausführungsdatum und -zeit")
    guard security.index + 2 <= execution.index else { throw ersteError("Die Wertpapierbezeichnung ist mehrdeutig.") }
    let name = security.fields[2] + " " + statement[security.index + 1]
    let compactTrade = "^STK (\(ersteNumber)) ([A-Z]{3}) (\(ersteNumber))(?: NETTO Inland)? (\(ersteCents)) ([A-Z]{3})$"
    let expandedTrade = "^(\(ersteNumber)) STK (\(ersteNumber)) ([A-Z]{3}) (\(ersteCents)) ([A-Z]{3})$"
    let tradeRow = try ersteOptional(statement, compactTrade, "Kurswert")
    let expanded = try ersteOptional(statement, expandedTrade, "Kurswert")
    guard let fields = tradeRow ?? expanded, tradeRow == nil || expanded == nil else {
        throw ersteError("Kurs und Stückzahl sind mehrdeutig.")
    }
    let currency = tradeRow == nil ? fields[3] : fields[2]
    let price = try ersteDecimal(tradeRow == nil ? fields[2] : fields[3])
    let foreignGross = try ersteDecimal(fields[4])
    let shares = try ersteDecimal(fields[1])
    guard currency == fields[5], price > 0, shares > 0, amount > 0,
        abs(rounded(price * shares) - foreignGross) <= Decimal(string: "0.01")!
    else { throw ersteError("Kurswert und Stückzahl stimmen nicht überein.") }
    let tax = try ersteOptional(statement, "^KESt auf Kursgewinne -?(\(ersteCents))-? EUR$", "Kursgewinnsteuer")
    let costs = ["Fremde Spesen", "Mindestspesen", "Inl. WP - Spesen", "Gesamtkosten und -gebühren"]
    var charges: [TransactionUnit] = []
    if let tax { charges.append(ersteUnit("TAX", try ersteDecimal(tax[1]))) }
    for label in costs {
        if let fee = try ersteOptional(statement,
            "^\(NSRegularExpression.escapedPattern(for: label)) (\(ersteCents))[-+] EUR$", label) {
            charges.append(ersteUnit("FEE", try ersteDecimal(fee[1])))
        }
    }
    let oneTime = try ersteOptional(statement, "^Einmalige Kosten (\(ersteCents)) EUR$", "Einmalige Kosten")
    let appendix = try ersteOptional(lines, "^Summe der Dienstleistungskosten EUR (\(ersteCents))(?: .*)?$",
        "Dienstleistungskosten")
    if let listed = oneTime ?? appendix {
        let fee = try ersteDecimal(listed[1])
        if let oneTime, let appendix, try ersteDecimal(oneTime[1]) != ersteDecimal(appendix[1]) {
            throw ersteError("Die einmaligen Kosten widersprechen dem Kostenausweis.")
        }
        let itemized = charges.filter { $0.type == "FEE" }
        if itemized.isEmpty {
            charges.append(ersteUnit("FEE", fee))
        } else if itemized.reduce(0, { $0 + decimalValue($1.amount) }) != fee {
            throw ersteError("Die Einzelgebühren stimmen nicht mit der Kostensumme überein.")
        }
    }
    let costsAmount = charges.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let baseGross: Decimal
    var units = charges
    if currency != "EUR" {
        let fx = try ersteField(statement,
            "^\(currency) Devisenkurs Mitte (\(ersteNumber)) Umgerechneter Kurswert (\(ersteCents)) EUR$", "Devisenkurs").fields
        let rate = try ersteRate(ersteDecimal(fx[1]), inverse: true)
        baseGross = try ersteDecimal(fx[2])
        guard rounded(foreignGross * rate) == baseGross else {
            throw ersteError("Devisenkurs und umgerechneter Kurswert stimmen nicht überein.")
        }
        units.insert(ersteUnit("GROSS_VALUE", baseGross, foreign: foreignGross, currency: currency, rate: rate), at: 0)
    } else { baseGross = foreignGross }
    guard baseGross + (buy ? costsAmount : -costsAmount) == amount else {
        throw ersteError("Kurswert, Kosten, Steuern und Kontobetrag stimmen nicht überein.")
    }
    let reference = try ersteReference(statement, pattern: #"^.* Auftragsnummer ([A-Za-z0-9/-]+)$"#)
    let limit = try ersteOptional(statement, "^Limit: (Bestens|[A-Z]{3} \(ersteNumber))(?: .*)?$", "Limit")
    let note = limit.map { reference + " | Limit: " + $0[1] } ?? reference
    try ersteAppend(&result, context, type: buy ? "BUY" : "SELL",
        date: ersteDate(execution.fields[2], time: execution.fields[1]), amount: amount, shares: shares,
        name: name, isin: security.fields[1], securityCurrency: currency, units: units, note: note)
}

func parseErstePlan(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    guard lines.contains(where: { $0.hasPrefix("Die ausgewiesenen Kosten und Gebühren") && $0.hasSuffix(" EUR.") }) else {
        throw ersteError("Die EUR-Kostensumme im Fondsplan fehlt.")
    }
    let securities = ersteMatches(lines, "^(.+) ISIN (\(ersteISIN))$")
    let tradeRows = ersteMatches(lines, "^(\(ersteDay)) (Kauf|Verkauf) (\(ersteNumber)) -(\(ersteCents)) 0,00$")
    guard !securities.isEmpty, securities.count == tradeRows.count else {
        throw ersteError("Der Fondsplan enthält eine nicht zugeordnete Abrechnung.")
    }
    for (security, trade) in zip(securities, tradeRows) {
        guard trade.index == security.index + 1, trade.fields[2] == "Kauf", trade.index + 3 < lines.count,
            lines[trade.index + 3].hasPrefix("Summe ")
        else { throw ersteError("Nur eindeutige Fondskäufe mit Kostenausweis werden unterstützt.") }
        let rows = [lines[trade.index + 1], lines[trade.index + 2]]
        let fee = try ersteDecimal(ersteField(rows, "^\(ersteNumber) -(\(ersteCents)) 0,00$", "Kaufkosten").fields[1])
        let gross = try ersteDecimal(ersteField(rows, "^\(ersteNumber) (\(ersteCents)) 0,00$", "Kurswert").fields[1])
        let amount = try ersteDecimal(trade.fields[4])
        let shares = try ersteDecimal(trade.fields[3])
        guard amount > 0, shares > 0, abs(gross + fee - amount) <= Decimal(string: "0.01")! else {
            throw ersteError("Kurswert und Kaufkosten stimmen nicht mit der Fondsplanbuchung überein.")
        }
        try ersteAppend(&result, context, type: "BUY", date: ersteDate(trade.fields[1]), amount: amount,
            shares: shares, name: security.fields[1], isin: security.fields[2], securityCurrency: "EUR",
            units: [ersteUnit("FEE", fee)])
    }
}
