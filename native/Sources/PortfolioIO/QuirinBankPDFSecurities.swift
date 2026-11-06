// SPDX-License-Identifier: EPL-1.0
// Handels- und Ertragsabrechnungen der Quirin Privatbank.
import Foundation
import PortfolioCore

private struct QuirinRate {
    let base: String
    let term: String
    let rate: Decimal

    func grossUnit(baseAmount: Decimal, foreignAmount: Decimal) throws -> TransactionUnit {
        guard abs(rounded(foreignAmount / rate) - baseAmount) <= Decimal(string: "0.02")! else {
            throw quirinInvalid("Devisenkurs und ausgewiesener Bruttobetrag widersprechen einander.")
        }
        return TransactionUnit(
            type: "GROSS_VALUE", amount: decimalString(baseAmount), currency: base,
            forexAmount: decimalString(foreignAmount), forexCurrency: term,
            exchangeRate: decimalString(rounded(1 / rate, scale: 10)))
    }
}

private func quirinRate(_ text: String, currency: String, foreign: String, modern: Bool) throws -> QuirinRate? {
    if currency == foreign { return nil }
    let pair = modern ? "" : "\(currency)/\(foreign) +"
    let row = try quirinOne(text, "^Devisenkurs +\(pair)(\(quirinNumber))(?: .*)?$", "Devisenkurs")
    let rate = try quirinDecimal(row[1], precision: 10)
    guard rate > 0 else { throw quirinInvalid("Devisenkurs muss positiv sein.") }
    return QuirinRate(base: currency, term: foreign, rate: rate)
}

private let quirinSeparateTaxes = [#"Ausl\. Quellensteuer"#, "Kapitalertragss?teuer", "Solidaritätszuschlag", "Kirchensteuer"]
private let quirinSeparateFees = [#"Abwicklungsgebühren \*"#, #"Courtage \*"#, #"Spesen \*"#, "Bank-Provision"]
private let quirinCombinedFees = [#"Abwickl\.Gebühr \*"#, #"Courtage \*"#, #"Spesen \*"#, "Bank-Provision"]

private func quirinSeparateCosts(
    _ text: String, type: String, labels: [String], currency: String, rate: QuirinRate?
) throws -> [TransactionUnit] {
    try labels.compactMap { label in
        guard let row = try quirinOptional(text, "^\(label) ([A-Z]{3}(?: .*)?)$", label) else { return nil }
        let amounts = try quirinMatchedMoney(row[1], firstCurrency: true)
        guard amounts.count == 1, let amount = amounts.first else {
            throw quirinInvalid("Währung oder Betrag für \(label) fehlt.")
        }
        return try quirinCostUnit(amounts: [amount], type: type, currency: currency, rate: rate)
    }
}

private func quirinCombinedCost(
    _ text: String, label: String, type: String, currency: String, rate: QuirinRate?
) throws -> TransactionUnit? {
    guard let row = try quirinOptional(text, "^(?:.* )?\(label) +(-? *[0-9].*)$", label) else { return nil }
    let amounts = try quirinMatchedMoney(row[1], firstCurrency: false)
    guard !amounts.isEmpty else { throw quirinInvalid("Währung oder Betrag für \(label) fehlt.") }
    return try quirinCostUnit(amounts: amounts, type: type, currency: currency, rate: rate)
}

private func quirinCostUnit(
    amounts: [QuirinMoney], type: String, currency: String, rate: QuirinRate?
) throws -> TransactionUnit? {
    guard amounts.count <= 2 else { throw quirinInvalid("Kostenzeile enthält mehrdeutige Beträge.") }
    if amounts.allSatisfy({ $0.amount == 0 }) { return nil }
    guard amounts.allSatisfy({ $0.amount < 0 }) else {
        // Positive Beträge im Verrechnungstopf werden als eigene Erstattung behandelt.
        if type == "TAX" && amounts.allSatisfy({ $0.amount >= 0 }) { return nil }
        throw quirinInvalid("Vorzeichen der Kostenzeile ist uneindeutig.")
    }
    let local = amounts.first(where: { $0.currency == currency })
    let foreign = amounts.first(where: { $0.currency != currency })
    if let foreign, let rate, foreign.currency == rate.term {
        let converted = rounded(abs(foreign.amount) / rate.rate)
        if let local, abs(abs(local.amount) - converted) > Decimal(string: "0.02")! {
            throw quirinInvalid("Ausgewiesene Fremdwährungsumrechnung der Kosten ist widersprüchlich.")
        }
        // PP übernimmt den ausgewiesenen EUR-Betrag direkt für in beiden Währungen gedruckte Steuern.
        if let local, type == "TAX" {
            return TransactionUnit(type: type, amount: decimalString(abs(local.amount)), currency: currency)
        }
        return TransactionUnit(
            type: type, amount: decimalString(converted), currency: currency,
            forexAmount: decimalString(abs(foreign.amount)), forexCurrency: foreign.currency,
            exchangeRate: decimalString(rounded(1 / rate.rate, scale: 10)))
    }
    guard let local, foreign == nil, amounts.count == 1 else {
        throw quirinInvalid("Kostenwährung ohne passenden Devisenkurs.")
    }
    return TransactionUnit(type: type, amount: decimalString(abs(local.amount)), currency: currency)
}

func parseQuirinTrade(
    _ text: String, modern: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let buy = try quirinOne(text, #"^(Kauf|Verkauf)$"#, "Handelsrichtung")[1] == "Kauf"
    let quoteCurrency = try quirinOne(
        text, modern ? "^Kurs +\(quirinNumber) ([A-Z]{3}) .*" : "^Kurs ([A-Z]{3}) +\(quirinNumber)$",
        "Kurswährung")[1]
    let quote = try quirinQuote(text, currency: quoteCurrency, modern: modern)
    let grossRows = try quirinOne(text, modern ? "^Kurs .* Kurswert +(.+)$" : "^Kurswert +(.+)$", "Kurswert")
    let gross = try quirinMatchedMoney(grossRows[1], firstCurrency: !modern)
    let settlements = try quirinMatches(text, "^.*Ausmachender Betrag +(.+)$").flatMap { row in
        try quirinMatchedMoney(row[1], firstCurrency: !modern)
    }
    guard let settlement = settlements.first, settlements.count <= 2, !gross.isEmpty, gross.count <= 2,
          settlements.allSatisfy({ buy ? $0.amount < 0 : $0.amount > 0 })
    else { throw quirinInvalid("Kurswert oder Abrechnungsbetrag fehlt oder ist widersprüchlich.") }
    let currency = settlement.currency
    guard let grossLocal = gross.first(where: { $0.currency == currency }),
          gross.allSatisfy({ buy ? $0.amount < 0 : $0.amount > 0 }),
          Set(settlements.map(\.currency)).count == settlements.count
    else { throw quirinInvalid("Kurswert und Abrechnung verwenden unterschiedliche Währungen oder Vorzeichen.") }
    let rate = try quirinRate(text, currency: currency, foreign: quoteCurrency, modern: modern)
    var units: [TransactionUnit] = []
    if let rate {
        guard let foreign = gross.first(where: { $0.currency == quoteCurrency }), gross.count == 2 else {
            throw quirinInvalid("Fremdwährungskurswert fehlt.")
        }
        units.append(try rate.grossUnit(baseAmount: abs(grossLocal.amount), foreignAmount: abs(foreign.amount)))
        if let alternate = settlements.dropFirst().first {
            guard alternate.currency == quoteCurrency,
                  abs(rounded(alternate.amount / rate.rate) - settlement.amount) <= Decimal(string: "0.02")! else {
                throw quirinInvalid("Abrechnungsbeträge in beiden Währungen widersprechen einander.")
            }
        }
    } else if settlements.count != 1 || gross.count != 1 {
        throw quirinInvalid("Unerwartete Währungen in der Abrechnung.")
    }
    let taxes: [TransactionUnit]
    let fees: [TransactionUnit]
    if modern {
        let tax = try quirinCombinedCost(text, label: "Steuerbetrag", type: "TAX", currency: currency, rate: rate)
        taxes = tax.map { [$0] } ?? []
        fees = try quirinCombinedFees.compactMap {
            try quirinCombinedCost(text, label: $0, type: "FEE", currency: currency, rate: rate)
        }
    } else {
        taxes = try quirinSeparateCosts(text, type: "TAX", labels: quirinSeparateTaxes, currency: currency, rate: rate)
        fees = try quirinSeparateCosts(text, type: "FEE", labels: quirinSeparateFees, currency: currency, rate: rate)
    }
    units += taxes + fees
    let taxAmount = quirinTotal(taxes)
    let amount = abs(settlement.amount) - (modern ? taxAmount : 0)
    let feeAmount = quirinTotal(fees)
    let vat = try quirinCombinedCost(text, label: #"Mehrwertsteuer \([0-9]+%\)"#, type: "FEE", currency: currency, rate: rate)
    let vatAmount = vat.map { decimalValue($0.amount) } ?? 0
    let expected = abs(grossLocal.amount) + (buy ? feeAmount + vatAmount : -(feeAmount + vatAmount + taxAmount))
    guard amount > 0 else { throw quirinInvalid("Abrechnungsbetrag muss positiv sein.") }
    if abs(amount - expected) > Decimal(string: "0.02")! {
        // Bei historischen Kaufabrechnungen kann der ausgewiesene Betrag nur einen Teil der
        // einzeln aufgeführten Fremdkosten enthalten. PP übernimmt sämtliche ausgewiesenen Einheiten.
        let charged = amount - abs(grossLocal.amount)
        guard modern, buy, rate == nil, vatAmount == 0, taxAmount == 0,
              fees.count > 1, fees.contains(where: { decimalValue($0.amount) == charged })
        else { throw quirinInvalid("Kurswert, Kosten, Steuern und Abrechnungsbetrag stimmen nicht überein.") }
        result.warnings.append("Quirin Privatbank AG: Ausgewiesene Gebühren und Abrechnungsbetrag weichen rechnerisch ab.")
    }
    if vatAmount > 0 {
        result.warnings.append("Quirin Privatbank AG: Mehrwertsteuer ist im Abrechnungsbetrag enthalten und wird wie in PP ohne eigene Kosteneinheit übernommen.")
    }
    let date = try quirinTradeDate(text, modern: modern)
    let reference = try quirinReference(text)
    let security = try quote.security(context, result: &result)
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(amount),
        currency: currency, shares: quote.shares, securityID: security.id, units: units,
        note: reference.map { "Ref.-Nr.: " + $0 })
    if modern {
        try appendQuirinTradeRefund(text, currency: currency, quote: quote, security: security,
                                   reference: reference, context: context, result: &result)
    }
}

private func quirinTradeDate(_ text: String, modern: Bool) throws -> String {
    let time = "([0-9]{2}:[0-9]{2}:[0-9]{2})"
    let prefix = modern ? "^Handelstag/-zeit" : "^Handelstag / Zeit"
    let row = try quirinOne(text, "\(prefix) +(\(quirinDay))(?: +\(time))?(?: .*)?$", "Handelstag")
    if let original = try quirinOptional(
        text, "^Ursprüngl\\. Handelstag +(\(quirinDay))(?: +\(time))?(?: .*)?$", "Ursprünglicher Handelstag"),
       original[1] != row[1] || original[2] != row[2] {
        throw quirinInvalid("Handelszeiten widersprechen einander.")
    }
    return try importDate(row[1] + (row[2].isEmpty ? "" : " " + row[2]))
}

private func appendQuirinTradeRefund(
    _ text: String, currency: String, quote: QuirinQuote, security: Security, reference: String?,
    context: ImportContext, result: inout ImportPreview
) throws {
    guard let row = try quirinOptional(text, "^Verrechnungstopf Sonstige .* Steuerbetrag +(.+)$", "Steuererstattung")
    else { return }
    let amounts = try quirinMatchedMoney(row[1], firstCurrency: false)
    guard let refund = amounts.first(where: { $0.currency == currency }), refund.amount > 0 else { return }
    guard amounts.count == 1 else { throw quirinInvalid("Fremdwährungssteuererstattung ist nicht eindeutig.") }
    let date = try quirinOne(text, "^Bemessungsgrundlage KESt .* Valuta (\(quirinDay))(?: .*)?$", "Valuta der Steuererstattung")[1]
    let interest = try quirinOptional(text, "^.* (Zwischengewinn +\(quirinNumber) [A-Z]{3})$", "Zwischengewinn")?[1]
    let note = [interest?.replacingOccurrences(of: " +", with: " ", options: .regularExpression),
                reference.map { "Ref.-Nr.: " + $0 }].compactMap { $0 }.joined(separator: " | ")
    try appendImportTransaction(
        &result, context, type: "TAX_REFUND", date: importDate(date), amount: decimalString(refund.amount),
        currency: currency, shares: quote.shares, securityID: security.id, note: note.isEmpty ? nil : note)
}

func parseQuirinIncome(
    _ text: String, modern: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let advance = !quirinMatches(text, "^Vorabpauschale [A-Z]{3} \(quirinNumber) .+$").isEmpty
    let currencyPattern = modern
        ? "^(?:Dividenden|Ausschüttung) pro Stück +\(quirinNumber) ([A-Z]{3})$"
        : "^\(advance ? "Vorabpauschale" : "Ausschüttung") ([A-Z]{3}) +\(quirinNumber).*$"
    let quoteCurrency = try quirinOne(text, currencyPattern, "Ertragswährung")[1]
    let quote = try quirinQuote(text, currency: quoteCurrency, modern: modern)
    let paymentDay = try quirinOne(text, "^Zahlungstag (\(quirinDay))(?: .*)?$", "Zahlungstag")[1]
    let date = try importDate(paymentDay)
    let note = try quirinReference(text).map { "Ref.-Nr.: " + $0 }
    let grossLine = modern ? "^.* Bruttobetrag +(.+)$" : "^Betrag +(.+)$"
    let gross: [QuirinMoney]
    if advance {
        gross = []
    } else {
        gross = try quirinMatchedMoney(quirinOne(text, grossLine, "Bruttobetrag")[1], firstCurrency: !modern)
        guard (1...2).contains(gross.count), gross.allSatisfy({ $0.amount >= 0 }),
              Set(gross.map(\.currency)).count == gross.count
        else { throw quirinInvalid("Bruttobetrag ist widersprüchlich.") }
    }
    let settlements = try quirinMatches(text, modern ? #"^.*Ausmachender Betrag +(.+)$"# : #"^Ausmachender Betrag +(.+)$"#)
        .flatMap { try quirinMatchedMoney($0[1], firstCurrency: !modern) }
    guard (1...2).contains(settlements.count), Set(settlements.map(\.currency)).count == settlements.count,
          let settlement = modern ? settlements.first : settlements.last
    else { throw quirinInvalid("Ausmachender Betrag fehlt oder ist mehrdeutig.") }
    let currency = settlement.currency
    if !modern {
        let booking = try quirinOne(
            text, "^Der Abrechnungsbetrag wird mit Valuta (\(quirinDay)) .* ([A-Z]{3}) gebucht\\.$", "Valuta")
        guard booking[1] == paymentDay, booking[2] == currency else {
            throw quirinInvalid("Valuta oder Kontowährung widerspricht der Ertragsabrechnung.")
        }
    }
    let rate = try quirinRate(text, currency: currency, foreign: quoteCurrency, modern: modern)
    var units: [TransactionUnit] = []
    let local = gross.first(where: { $0.currency == currency })?.amount
    if let rate, !advance {
        guard let foreign = gross.first(where: { $0.currency == quoteCurrency })?.amount else {
            throw quirinInvalid("Fremdwährungsbrutto fehlt.")
        }
        units.append(try rate.grossUnit(baseAmount: local ?? rounded(foreign / rate.rate), foreignAmount: foreign))
    }
    let costs: [TransactionUnit]
    if modern {
        costs = try [#"Ausl\. Quellensteuer"#, "Steuerbetrag"].compactMap {
            try quirinCombinedCost(text, label: $0, type: "TAX", currency: currency, rate: rate)
        }
    } else {
        costs = try quirinSeparateCosts(text, type: "TAX", labels: quirinSeparateTaxes, currency: currency, rate: rate)
    }
    if advance {
        guard settlement.amount < 0, costs.allSatisfy({ $0.forexCurrency == nil }), -settlement.amount == quirinTotal(costs)
        else { throw quirinInvalid("Vorabpauschale stimmt nicht mit den abgeführten Steuern überein.") }
        let security = try quote.security(context, result: &result)
        try appendImportTransaction(
            &result, context, type: "TAXES", date: date, amount: decimalString(-settlement.amount),
            currency: currency, shares: quote.shares, securityID: security.id, note: note)
        return
    }
    let grossLocal = local ?? units.first.map { decimalValue($0.amount) }
    guard let grossLocal, settlement.amount >= 0 else { throw quirinInvalid("Ertragsbetrag ist ungültig.") }
    let amount = grossLocal - quirinTotal(costs)
    let withholding = modern && costs.count > 0
        && !quirinMatches(text, #"^Ausl\. Quellensteuer -"#).isEmpty ? decimalValue(costs[0].amount) : 0
    let printed = modern ? grossLocal - withholding : amount
    guard amount >= 0, abs(settlement.amount - printed) <= Decimal(string: "0.02")! else {
        throw quirinInvalid("Bruttobetrag, Steuern und Ertragsgutschrift stimmen nicht überein.")
    }
    let security = try quote.security(context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount),
        currency: currency, shares: quote.shares, securityID: security.id, units: units + costs, note: note)
    let exDay = try quirinOptional(text, "^Ex-?[Tt]ag (\(quirinDay))(?: .*)?$", "Ex-Tag")?[1]
    result.transactions[result.transactions.count - 1].exDate = try exDay.map { try importDate($0) }
}

private func quirinTotal(_ units: [TransactionUnit]) -> Decimal {
    units.reduce(.zero) { $0 + decimalValue($1.amount) }
}
