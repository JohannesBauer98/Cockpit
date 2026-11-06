// SPDX-License-Identifier: EPL-1.0
// Handelsabrechnungen und steuerliche Ausgleichsrechnungen der Weberbank.
import Foundation
import PortfolioCore

private let weberTaxLabels = ["Kapitalertragss?teuer", "Solidaritätszuschlag", "Kirchensteuer"]
private let weberTaxBasis = " +(\(weberNumber)) *% auf (\(weberNumber)) ([A-Z]{3}) "

func weberTaxes(
    _ text: String, currency: String, exchange: WeberExchange?, securityCurrency: String
) throws -> [TransactionUnit] {
    func tax(_ label: String, debit: Bool) throws -> TransactionUnit? {
        let markers = weberMatches(text, "^\(label) ")
        guard !markers.isEmpty else { return nil }
        let row = try weberOne(
            text, "^\(label)\(weberTaxBasis)(\(weberNumber))\(debit ? "-" : "") ([A-Z]{3})$", label)
        let rate = try weberDecimal(row[1], precision: 8)
        let basis = try weberDecimal(row[2])
        let amount = try weberDecimal(row[4])
        guard markers.count == 1, rate <= 100 else { throw weberInvalid("Steuerposition ist mehrdeutig oder ungültig.") }
        let expected = basis * rate / 100
        let adjusted: Decimal
        if row[3] == row[5] {
            adjusted = expected
        } else if let exchange, row[3] == exchange.foreign && row[5] == exchange.currency {
            adjusted = expected / exchange.rate
        } else {
            throw weberInvalid("Steuerbemessungsgrundlage verwendet eine nicht belegte Währung.")
        }
        guard abs(rounded(adjusted) - amount) <= weberCent else {
            throw weberInvalid("Steuersatz und Steuerbetrag widersprechen einander.")
        }
        if row[5] == currency {
            return TransactionUnit(type: "TAX", amount: decimalString(amount), currency: currency)
        }
        guard let exchange, row[5] == exchange.foreign else {
            throw weberInvalid("Fremdwährungssteuer hat keinen belegten Wechselkurs.")
        }
        let converted = rounded(amount / exchange.rate)
        if securityCurrency == currency {
            return TransactionUnit(type: "TAX", amount: decimalString(converted), currency: currency)
        }
        return exchange.unit(type: "TAX", amount: converted, foreignAmount: amount)
    }

    var units = try weberTaxLabels.compactMap { try tax($0, debit: true) }
    let withheld = try tax("Einbehaltene Quellensteuer", debit: true)
    let creditable = try tax("Anrechenbare Quellensteuer", debit: false)
    if let withholding = withheld ?? creditable { units.append(withholding) }
    return units
}

private struct WeberAccruedInterest {
    let amount: Decimal
    let note: String
}

private func weberInterest(
    _ text: String, currency: String, nominal: Bool, buy: Bool
) throws -> WeberAccruedInterest? {
    let labels = weberMatches(text, #"^Stückzinsen "#)
    guard !labels.isEmpty else { return nil }
    let matches = weberMatches(
        text, "^(Stückzinsen für [0-9]+ Tage) per (\(weberDay)) (\(weberNumber))(-?) ([A-Z]{3})$")
    let values = Set(matches.map { $0[0] })
    guard values.count == 1, labels.count == matches.count, let row = matches.first,
          nominal, (row[4] == "-") == buy, row[5] == currency else {
        throw weberInvalid("Stückzinszeilen sind uneindeutig oder widersprechen der Handelsrichtung.")
    }
    _ = try importDate(row[2])
    return try WeberAccruedInterest(amount: weberDecimal(row[3]), note: "\(row[1]): \(row[3]) \(row[5])")
}

func parseWeberTrade(
    _ text: String, fullText: String, refund: String?, buy: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let position = try WeberPosition(text)
    let net = try weberAmount(text)
    let gross = try weberOne(text, "^Kurswert (\(weberNumber))(-?) ([A-Z]{3})$", "Kurswert")
    let value = try weberDecimal(gross[1])
    guard gross[3] == net.currency, (gross[2] == "-") == buy, (net.sign == "-") == buy, net.sign != "+" else {
        throw weberInvalid("Kurswert oder Nettobetrag widerspricht Währung oder Buchungsrichtung.")
    }
    let closing = try weberOne(
        text, "^Schlusstag/-Zeit (\(weberDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: .*)?$", "Handelstag und -zeit")
    let date = try importDate(closing[1] + " " + closing[2])
    let settlement = try weberOne(
        text, "^Den Gegenwert buchen wir mit Valuta (\(weberDay)) zu (Lasten|Gunsten) .+$", "Valuta und Richtung")
    guard (settlement[2] == "Lasten") == buy, try importDate(settlement[1]) >= importDate(closing[1]) else {
        throw weberInvalid("Kontobuchung widerspricht dem Handelstag oder der Handelsrichtung.")
    }
    let currency = position.nominalCurrency ?? gross[3]
    let fx = try weberOptional(
        text, "^Devisenkurs \\(([A-Z]{3})/([A-Z]{3})\\) (\(weberNumber))(?: .*)?$", "Devisenkurs")
    let exchange: WeberExchange?
    if currency == net.currency {
        guard fx == nil else { throw weberInvalid("Handelswährung und Devisenkurs sind nicht eindeutig zugeordnet.") }
        exchange = nil
    } else {
        guard let fx else { throw weberInvalid("Fremdwährungshandel ohne Devisenkurs.") }
        exchange = try WeberExchange(fx, currency: net.currency, foreign: currency)
    }
    let price: Decimal
    if position.nominalCurrency != nil {
        let quote = try weberOne(text, "^Ausführungskurs (\(weberNumber)) %(?: .*)?$", "Prozentkurs")
        price = try weberDecimal(quote[1], precision: 8) / 100
    } else {
        let quote = try weberOne(text, "^Ausführungskurs (\(weberNumber)) ([A-Z]{3})(?: .*)?$", "Ausführungskurs")
        guard quote[2] == currency else { throw weberInvalid("Ausführungskurs hat eine abweichende Währung.") }
        price = try weberDecimal(quote[1], precision: 8)
    }
    let expected = rounded(position.quantity * price / (exchange?.rate ?? 1))
    guard abs(expected - value) <= weberCent else {
        throw weberInvalid("Stückzahl oder Nominalbetrag, Kurs und Kurswert stimmen nicht überein.")
    }
    let interest = try weberInterest(text, currency: net.currency, nominal: position.nominalCurrency != nil, buy: buy)
    let security = try position.security(&result, context: context, currency: currency, accountCurrency: net.currency)
    var units = try weberTaxes(text, currency: net.currency, exchange: exchange, securityCurrency: security.currency)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let economicGross = value + (interest?.amount ?? 0)
    guard net.amount == economicGross + (buy ? charges : -charges) else {
        throw weberInvalid("Kurswert, Stückzinsen und Steuern widersprechen dem Nettobetrag.")
    }
    if let exchange, security.currency != net.currency {
        let original = exchange.unit(
            type: "GROSS_VALUE", amount: net.amount, foreignAmount: rounded(net.amount * exchange.rate))
        if net.amount == economicGross {
            units.insert(original, at: 0)
        } else {
            units.append(adjustedPDFGrossUnit(original, gross: decimalString(economicGross)))
        }
    }
    let order = try weberRepeatedReference(fullText, #"^(Auftragsnummer \S+)$"#, "Auftragsnummer")
    let limit = try weberOptional(text, #"^(Limit .+)$"#, "Limit")?[1]
    let notes = [order, limit, buy ? interest?.note : nil].compactMap { $0 }
    let note = notes.isEmpty ? nil : notes.joined(separator: " | ")
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(net.amount),
        currency: net.currency, shares: position.shares, securityID: security.id, units: units, note: note)
    if let refund {
        try parseWeberRefund(refund, tradeDate: date, security: security, shares: position.shares, note: note,
                             currency: net.currency, exchange: exchange, context: context, result: &result)
    }
}

private func parseWeberRefund(
    _ text: String, tradeDate: String, security: Security, shares: String, note: String?,
    currency: String, exchange: WeberExchange?, context: ImportContext, result: inout ImportPreview
) throws {
    let total = try weberAmount(text)
    let settlement = try weberOne(
        text, "^Den Gegenwert buchen wir mit Valuta (\(weberDay)) zu (Gunsten|Lasten) .+$",
        "Valuta der steuerlichen Ausgleichrechnung")
    guard total.currency == currency else { throw weberInvalid("Steuerausgleich verwendet eine abweichende Währung.") }
    let valueDate = try importDate(settlement[1])
    guard valueDate.prefix(10) >= tradeDate.prefix(10) else {
        throw weberInvalid("Valuta der Steuergutschrift liegt vor dem Handelstag.")
    }
    guard settlement[2] == "Gunsten" else {
        result.warnings.append("Weberbank: Die Belastung aus der steuerlichen Ausgleichrechnung muss separat erfasst werden.")
        return
    }
    guard total.sign.isEmpty else { throw weberInvalid("Steuergutschrift hat ein unerwartetes Vorzeichen.") }
    let components: [Decimal] = try weberTaxLabels.compactMap { label in
        guard !weberMatches(text, "^\(label) ").isEmpty else { return nil }
        let row = try weberOne(text, "^\(label)\(weberTaxBasis)(\(weberNumber)) ([A-Z]{3})$", label)
        let rate = try weberDecimal(row[1], precision: 8)
        let basis = try weberDecimal(row[2])
        let amount = try weberDecimal(row[4])
        guard row[3] == currency, row[5] == currency, rate <= 100,
              abs(rounded(basis * rate / 100) - amount) <= weberCent else {
            throw weberInvalid("Steuerposition der Ausgleichrechnung ist widersprüchlich.")
        }
        return amount
    }
    guard components.reduce(.zero, +) == total.amount else {
        throw weberInvalid("Einzelsteuern widersprechen der ausgewiesenen Erstattung.")
    }
    var units: [TransactionUnit] = []
    if let exchange, security.currency != currency {
        units = [exchange.unit(type: "GROSS_VALUE", amount: total.amount, foreignAmount: rounded(total.amount * exchange.rate))]
    }
    try appendImportTransaction(
        &result, context, type: "TAX_REFUND", date: tradeDate, amount: decimalString(total.amount), currency: currency,
        shares: shares, securityID: security.id, units: units, note: note)
}
