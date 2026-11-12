import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Trade and income statements based on EasyBankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

struct EasyBankRate {
    let base: String
    let term: String
    let value: Decimal

    func unit(
        type: String, amount: Decimal, currency: String, target: String, keepForex: Bool
    ) throws -> TransactionUnit {
        guard currency != target, Set([base, term]) == Set([currency, target]) else {
            throw easyBankInvalid("Währung und Devisenkurs widersprechen einander.")
        }
        let rate = target == term ? value : 1 / value
        let converted = rounded(amount * rate)
        return TransactionUnit(
            type: type, amount: decimalString(converted), currency: target,
            forexAmount: keepForex ? decimalString(amount) : nil,
            forexCurrency: keepForex ? currency : nil,
            exchangeRate: keepForex ? decimalString(rounded(rate, scale: 10)) : nil)
    }
}

private func easyBankRate(_ text: String, base: String, term: String) throws -> EasyBankRate? {
    let rows = easyBankMatches(
        text, "^Devisenkurs: +(\(easyBankNumber)) +\\(\(easyBankDay)\\) +-?\(easyBankNumber) +([A-Z]{3})$")
    guard let row = rows.first(where: { $0[2] == base }) else { return nil }
    let value = try easyBankDecimal(row[1], precision: 10)
    guard value > 0, base != term,
        rows.allSatisfy({ row in
            [base, term].contains(row[2]) && (try? easyBankDecimal(row[1], precision: 10)) == value
        })
    else { throw easyBankInvalid("Devisenkurse sind mehrdeutig oder ungültig.") }
    return EasyBankRate(base: base, term: term, value: value)
}

private let easyBankCostLabels: [(String, String)] = [
    ("Kapitalertragsteuer", "TAX"), ("KESt aus Neubestand", "TAX"), ("Auslands-KESt neu", "TAX"),
    ("USt", "TAX"), ("Umsatzsteuer", "TAX"), ("Quellensteuer", "TAX"), ("Quellensteuer US-Emittent", "TAX"),
    ("Fremde Börsespesen", "FEE"), ("Fremde Settlementspesen", "FEE"), ("Fremde Spesen", "FEE"),
    ("Eigene Spesen", "FEE"), ("Devisenprovision", "FEE"), ("Grundgebühr", "FEE"),
    ("Inkassoprovision", "FEE"), (".*Orderspesen", "FEE"), ("Flat Fee/Provision", "FEE")
]

private func easyBankCosts(
    _ text: String, settlement: EasyBankSettlement, securityCurrency: String, rate: EasyBankRate?
) throws -> [TransactionUnit] {
    try easyBankCostLabels.compactMap { label, type in
        guard let row = try easyBankOptional(
            text, "^\(label): +(-?\(easyBankNumber)) +([A-Z]{3})$", label)
        else {
            if !easyBankMatches(text, "^\(label):").isEmpty {
                throw easyBankInvalid("\(label) hat keinen lesbaren Betrag.")
            }
            return nil
        }
        let amount = abs(try easyBankDecimal(row[1]))
        guard amount > 0 else { return nil }
        let currency = row[2]
        if currency == settlement.currency {
            return TransactionUnit(type: type, amount: decimalString(amount), currency: currency)
        }
        guard let rate else { throw easyBankInvalid("Kosten in \(currency) ohne belegten Devisenkurs.") }
        return try rate.unit(
            type: type, amount: amount, currency: currency, target: settlement.currency,
            keepForex: securityCurrency != settlement.currency)
    }
}

func parseEasyBankTrade(
    _ text: String, category: String, context: ImportContext, result: inout ImportPreview
) throws {
    let buy = category.hasPrefix("Kauf")
    let settlement = try easyBankSettlement(text)
    guard settlement.debit == buy, settlement.amount > 0 else {
        throw easyBankInvalid("Kontobewegung widerspricht der Handelsrichtung oder ist null.")
    }
    let shares = try easyBankShares(text, isIncome: false)
    let value = try easyBankOne(text, "^Kurswert: +(-?\(easyBankNumber)) +([A-Z]{3})$", "Kurswert")
    let price = try easyBankOptional(text, "^Kurs: +-?\(easyBankNumber) +([A-Z]{3})$", "Kurs")
    let security = try easyBankTitle(text, currency: price?[1] ?? value[2])
    let rate = try easyBankTradeRate(text, quoteCurrency: value[2], settlement: settlement)
    var units = try easyBankCosts(text, settlement: settlement, securityCurrency: security.currency, rate: rate)
    let amount = abs(try easyBankDecimal(value[1]))
    let interest = try easyBankOptional(
        text, "^(Stückzinsen für [0-9]+ Tage:) (-\(easyBankNumber)) ([A-Z]{3})$", "Stückzinsen")
    if let interest, interest[3] != value[2] {
        throw easyBankInvalid("Die Währung der Stückzinsen widerspricht dem Kurswert.")
    }
    let accrued = try interest.map { abs(try easyBankDecimal($0[2])) } ?? 0
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let settledGross = settlement.amount + (buy ? -expenses : expenses)
    guard settledGross > 0 else { throw easyBankInvalid("Handelsbrutto nach Kosten ist ungültig.") }
    if security.currency != settlement.currency {
        guard let rate, security.currency == value[2] else {
            throw easyBankInvalid("Abweichende Wertpapierwährung ohne belegten Wechselkurs.")
        }
        let gross = try rate.unit(type: "GROSS_VALUE", amount: amount + accrued, currency: value[2],
                                  target: settlement.currency, keepForex: true)
        guard abs(decimalValue(gross.amount) - settledGross) <= Decimal(string: "0.02")! else {
            throw easyBankInvalid("Kurswert und aus der Abrechnung ermitteltes Handelsbrutto weichen ab.")
        }
        units.insert(adjustedPDFGrossUnit(gross, gross: decimalString(settledGross)), at: 0)
    } else if value[2] != settlement.currency {
        throw easyBankInvalid("Kurswert und Wertpapier sind in unterschiedlichen Währungen.")
    } else {
        if let rate {
            try verifyEasyBankRoundTrip(text, amount: amount + accrued, settlement: settlement, rate: rate)
        }
        if abs(amount + (buy ? accrued : -accrued) - settledGross) > Decimal(string: "0.02")! {
            guard rate != nil else { throw easyBankInvalid("Kurswert, Kosten und Abrechnungsbetrag weichen ab.") }
            result.warnings.append("easybank AG: Der ausgewiesene Abrechnungsbetrag weicht nach Devisenumrechnung von Kurswert und Kosten ab.")
        }
    }

    let date = try easyBankTradeDate(text)
    let order = try easyBankOptional(text, #"^(Auftrags-Nr\.:.*)$"#, "Auftragsnummer")?[1]
        ?? regexFirst(category, #" (Auftrags-Nr\.: .+?) - .+$"#)?[1]
    let limit = try easyBankOptional(text, #"^Limit: (.+)$"#, "Limit")?[1]
    let limitNote = limit.map { $0.contains(":") ? $0 : "Limit: " + $0 }
    let interestNote = interest.map { "\($0[1]) \($0[2].dropFirst()) \($0[3])" }
    let notes = [order, limitNote, interestNote].compactMap { $0 }
    let instrument = try easyBankSecurity(security, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date,
        amount: decimalString(settlement.amount), currency: settlement.currency,
        shares: shares, securityID: instrument.id, units: units,
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
    if !buy {
        try appendEasyBankRefund(text, settlement: settlement, shares: shares,
                                 security: instrument, rate: rate, context: context, result: &result)
    }
}

private func easyBankTradeRate(
    _ text: String, quoteCurrency: String, settlement: EasyBankSettlement
) throws -> EasyBankRate? {
    if quoteCurrency != settlement.currency {
        return try easyBankRate(text, base: settlement.currency, term: quoteCurrency)
    }
    let rates = easyBankMatches(text, "^Devisenkurs: +\(easyBankNumber) +\\(\(easyBankDay)\\) +-?\(easyBankNumber) +([A-Z]{3})$")
    let foreign = Set(rates.map { $0[1] }).subtracting([settlement.currency])
    guard foreign.count <= 1 else { throw easyBankInvalid("Mehrere Devisenwährungen im Kauf- oder Verkaufsbeleg.") }
    guard let term = foreign.first else { return nil }
    // For this statement, PP 0.90.0 uses the account currency as the base currency of the fee exchange rate.
    return try easyBankRate(text, base: settlement.currency, term: term)
}

private func verifyEasyBankRoundTrip(
    _ text: String, amount: Decimal, settlement: EasyBankSettlement, rate: EasyBankRate
) throws {
    let conversion = "^Devisenkurs: +\(easyBankNumber) +\\(\(easyBankDay)\\) +(-?\(easyBankNumber)) +"
    let first = try easyBankOne(text, conversion + rate.term + "$", "Erste Devisenumrechnung")
    let second = try easyBankOne(text, conversion + rate.base + "$", "Zweite Devisenumrechnung")
    let costsInQuote = try easyBankCosts(text, settlement: settlement, securityCurrency: rate.term, rate: rate)
    let originalCosts = costsInQuote.reduce(Decimal.zero) { sum, unit in
        unit.forexCurrency == nil ? sum + decimalValue(unit.amount) : sum
    }
    let foreignCosts = costsInQuote.reduce(Decimal.zero) { sum, unit in
        sum + (unit.forexAmount.map { decimalValue($0) } ?? 0)
    }
    let intermediate = abs(try easyBankDecimal(first[1]))
    let final = abs(try easyBankDecimal(second[1]))
    let sign: Decimal = settlement.debit ? 1 : -1
    let converted = rounded((amount + sign * originalCosts) / rate.value)
    guard abs(intermediate - converted) <= Decimal(string: "0.01")!, final == settlement.amount,
          abs(rounded((intermediate + sign * foreignCosts) * rate.value) - final) <= Decimal(string: "0.01")!
    else { throw easyBankInvalid("Devisenumrechnungen widersprechen dem Abrechnungsbetrag.") }
}

private func easyBankTradeDate(_ text: String) throws -> String {
    // The main statement may list individual execution times.
    let main = text.components(separatedBy: "Der oben angeführte Kurs setzt sich").first ?? text
    let dateWithTime = "(\(easyBankDay)) "
    let time = "([0-9]{2}:[0-9]{2}:[0-9]{2})"
    let patterns = ["^Handelszeit: " + dateWithTime + "um " + time + " Uhr$",
                    "^Schlusstag/-zeit: " + dateWithTime + time + "$",
                    "^Handelszeit: (\(easyBankDay))$", "^endfällig per (\(easyBankDay))$"]
    for pattern in patterns {
        if let row = try easyBankOptional(main, pattern, "Handelszeit") {
            return try easyBankDate(row[1], time: row.count == 3 ? row[2] : nil)
        }
    }
    throw easyBankInvalid("Handelszeit fehlt.")
}

func parseEasyBankIncome(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let settlement = try easyBankSettlement(text)
    guard !settlement.debit else { throw easyBankInvalid("Ertragsabrechnung weist eine Belastung aus.") }
    let date = try easyBankValueDate(settlement)
    let shares = try easyBankShares(text, isIncome: true)
    let quote = try easyBankIncomeQuote(text)
    let security = try easyBankTitle(text, currency: quote.currency)
    if settlement.amount == 0 {
        addEasyBankSkipped(&result, reason: "easybank AG: Ertragsabrechnung ohne Zahlung.",
                           date: date, amount: 0, currency: settlement.currency, shares: shares, isin: security.isin)
        return
    }
    let rate = settlement.currency == quote.currency
        ? nil : try easyBankRate(text, base: settlement.currency, term: quote.currency)
    var units = try easyBankCosts(text, settlement: settlement, securityCurrency: security.currency, rate: rate)
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let impliedGross = settlement.amount + expenses
    if let rate {
        let gross = try rate.unit(type: "GROSS_VALUE", amount: quote.gross, currency: quote.currency,
                                  target: settlement.currency, keepForex: true)
        guard abs(decimalValue(gross.amount) - impliedGross) <= Decimal(string: "0.02")! else {
            throw easyBankInvalid("Bruttoertrag und Abrechnung weichen nach Devisenumrechnung ab.")
        }
        if decimalValue(gross.amount) == impliedGross {
            units.insert(gross, at: 0)
        } else {
            units.append(adjustedPDFGrossUnit(gross, gross: decimalString(impliedGross)))
        }
    } else if quote.currency != settlement.currency {
        throw easyBankInvalid("Devisenkurs für den Bruttoertrag fehlt.")
    } else if abs(quote.gross - impliedGross) > Decimal(string: "0.02")! {
        throw easyBankInvalid("Bruttoertrag, Kosten und Gutschrift weichen ab.")
    }
    let instrument = try easyBankSecurity(security, context: context, result: &result)
    let note = try easyBankOptional(
        text, "^Zinssatz: (.+ \(easyBankDay) .+ \(easyBankDay))$", "Zinszeitraum")?[1]
    let exDay = try easyBankOptional(text, "^Extag: (\(easyBankDay))$", "Ex-Tag")?[1]
    let exDate = try exDay.map { try easyBankDate($0) }
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(settlement.amount),
        currency: settlement.currency, shares: shares, securityID: instrument.id, units: units, note: note)
    result.transactions[result.transactions.count - 1].exDate = exDate
    try appendEasyBankRefund(text, settlement: settlement, shares: shares,
                             security: instrument, rate: rate, context: context, result: &result)
}

private func easyBankIncomeQuote(_ text: String) throws -> (currency: String, gross: Decimal) {
    if let interest = try easyBankOptional(
        text, "^Zinsertrag für [0-9]+ Tage: +(\(easyBankNumber)) +([A-Z]{3})$", "Zinsertrag")
    {
        return (interest[2], try easyBankDecimal(interest[1]))
    }
    let quotes = easyBankMatches(text, "^(Dividende|Ertrag): +(\(easyBankNumber)) +([A-Z]{3})$")
    guard let quote = quotes.first, quotes.count <= 2 else {
        throw easyBankInvalid("Ausschüttung pro Stück fehlt oder ist mehrdeutig.")
    }
    let total = try easyBankOptional(
        text, "^Bruttoertrag: +(\(easyBankNumber)) +([A-Z]{3})$", "Bruttoertrag")
    let gross = total.map { ($0[1], $0[2]) } ?? quotes.dropFirst().first.map { ($0[2], $0[3]) }
    guard let gross, gross.1 == quote[3] else { throw easyBankInvalid("Bruttoertrag und Ertragswährung sind nicht belegt.") }
    return (quote[3], try easyBankDecimal(gross.0))
}

private func appendEasyBankRefund(
    _ text: String, settlement: EasyBankSettlement, shares: String, security: Security,
    rate: EasyBankRate?, context: ImportContext, result: inout ImportPreview
) throws {
    let loss = try easyBankOptional(
        text, "^Gutschrift aus Verlustausgleich: +(\(easyBankNumber)) +([A-Z]{3})$", "Verlustausgleich")
    let tax = try easyBankTaxCredit(text)
    guard let refund = loss ?? tax else { return }
    let amount = try easyBankDecimal(refund[1])
    guard amount > 0 else { return }
    guard refund[2] == settlement.currency else {
        throw easyBankInvalid("Währung der Steuergutschrift weicht von der Abrechnung ab.")
    }
    var units: [TransactionUnit] = []
    if let rate, security.currency != settlement.currency {
        let foreign = try rate.unit(type: "GROSS_VALUE", amount: amount, currency: refund[2],
                                    target: security.currency, keepForex: false)
        let reverse = try rate.unit(type: "GROSS_VALUE", amount: decimalValue(foreign.amount),
                                    currency: security.currency, target: refund[2], keepForex: true)
        units.append(adjustedPDFGrossUnit(reverse, gross: decimalString(amount)))
    }
    try appendImportTransaction(
        &result, context, type: "TAX_REFUND", date: easyBankValueDate(settlement),
        amount: decimalString(amount), currency: refund[2], shares: shares, securityID: security.id, units: units)
}

func easyBankTaxCredit(_ text: String) throws -> [String]? {
    try easyBankOptional(text, "^KESt-Gutschrift +(\(easyBankNumber)) +([A-Z]{3})$", "KESt-Gutschrift")
}
