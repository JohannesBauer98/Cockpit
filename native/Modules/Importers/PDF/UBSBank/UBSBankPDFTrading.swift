import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Swiss trade statements, trading costs, and foreign currency units.
import Foundation
import PortfolioCore

let ubsCent = Decimal(string: "0.01")!

struct UBSBankRate {
    let currency: String
    let foreignCurrency: String
    let displayedRate: Decimal
    let originalRate: Decimal

    func unit(type: String, foreignAmount: Decimal, amount: Decimal? = nil) -> TransactionUnit {
        TransactionUnit(
            type: type, amount: decimalString(amount ?? rounded(foreignAmount * displayedRate)), currency: currency,
            forexAmount: decimalString(foreignAmount), forexCurrency: foreignCurrency,
            exchangeRate: decimalString(originalRate))
    }
}

private struct UBSBankCharge {
    let amount: Decimal
    let currency: String
}

func ubsCharges(
    _ text: String, currency: String, foreign: UBSBankRate?, negative: Bool
) throws -> [TransactionUnit] {
    let amountPattern = " ([A-Z]{3}) (-?\(ubsNumber))$"
    func read(_ label: String, inverted: Bool = false) throws -> UBSBankCharge? {
        let candidates = ubsMatches(text, "^\(label)(?: |$)")
        guard !candidates.isEmpty else { return nil }
        let row = try ubsOne(text, "^\(label)" + amountPattern, label)
        let amount = try ubsDecimal(row[2])
        let expectedNegative = inverted ? !negative : negative
        guard candidates.count == 1, amount == 0 || (amount < 0) == expectedNegative else {
            throw ubsInvalid("Vorzeichen oder Anzahl für \(label) ist ungültig.")
        }
        return UBSBankCharge(amount: abs(amount), currency: row[1])
    }
    func unit(_ charge: UBSBankCharge, type: String) throws -> TransactionUnit {
        if charge.currency == currency {
            return TransactionUnit(type: type, amount: decimalString(charge.amount), currency: currency)
        }
        guard let foreign, foreign.foreignCurrency == charge.currency else {
            throw ubsInvalid("Fremdwährung der Kosten hat keinen belegten Umrechnungskurs.")
        }
        return foreign.unit(type: type, foreignAmount: charge.amount)
    }
    let tax = try ["STEUERABZUG \(ubsNumber)%", "Eidgenössische Stempelabgabe"].compactMap { label in
        try read(label).map { try unit($0, type: "TAX") }
    }
    var fees: [TransactionUnit] = []
    let commission = try read("Courtage")
    if let discount = try read("Rabatt e-banking", inverted: true) {
        guard let commission, discount.currency == commission.currency, discount.amount <= commission.amount else {
            throw ubsInvalid("Rabatt und Courtage widersprechen einander.")
        }
        if discount.amount < commission.amount {
            let charge = UBSBankCharge(amount: commission.amount - discount.amount, currency: commission.currency)
            fees.append(try unit(charge, type: "FEE"))
        }
    } else if let commission {
        fees.append(try unit(commission, type: "FEE"))
    }
    fees += try ["Diverse", "Externe Gebühren"].compactMap { label in
        try read(label).map { try unit($0, type: "FEE") }
    }
    return tax + fees
}

func ubsChargesTotal(_ units: [TransactionUnit]) -> Decimal {
    units.reduce(.zero) { $0 + decimalValue($1.amount) }
}

private let ubsTicker = #"[A-Z0-9]{1,6}(?:\.[A-Z]{1,4})?"#

private func ubsPosition(
    _ text: String, exchangeTrade: Bool
) throws -> (position: UBSBankPosition, price: Decimal) {
    let title = try ubsOne(
        text, "^Stück\(exchangeTrade ? "zahl" : "") Valor ([A-Z0-9]{5,9}) ISIN (\(ubsISIN)) (?:Kurs|Preis)$",
        "Valor und ISIN")
    let lines = text.components(separatedBy: "\n")
    guard let index = lines.firstIndex(of: title[0]), lines.count > index + 2 else {
        throw ubsInvalid("Wertpapierposition ist unvollständig.")
    }
    let row = try ubsOne(lines[index + 1], "^(\(ubsNumber)) (.+) ([A-Z]{3}) (\(ubsNumber))$", "Stückzahl und Kurs")
    let tail = lines[index + 2]
    let suffix = regexFirst(tail, "^(?:(.+) )?\\((\(ubsTicker))\\)$")
    var name = row[2]
    if let suffix, !suffix[1].isEmpty {
        name += " " + suffix[1]
    } else if suffix == nil, !tail.hasPrefix("Kurswert "), !tail.hasPrefix("Zum Preis ") {
        guard !tail.isEmpty, !tail.contains(":") else { throw ubsInvalid("Wertpapiername ist unvollständig.") }
        name += " " + tail
    }
    let position = try UBSBankPosition(
        name: name, isin: title[2], valor: title[1], currency: row[3],
        ticker: suffix?[2], shares: ubsPositiveShares(row[1]))
    return (position, try ubsDecimal(row[4], precision: 8))
}

func parseUBSExchangeTrade(
    _ text: String, buy: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let (position, price) = try ubsPosition(text, exchangeTrade: true)
    let settlement = try ubsSettlement(text, buy: buy)
    let rawGross = try ubsOne(text, "^Kurswert in Handelswährung ([A-Z]{3}) (\(ubsNumber))$", "Kurswert")
    let gross = try ubsDecimal(rawGross[2])
    guard rawGross[1] == position.currency,
          abs(rounded(decimalValue(position.shares) * price) - gross) <= ubsCent else {
        throw ubsInvalid("Stückzahl, Kurs und Kurswert widersprechen einander.")
    }
    let date = try ubsOne(text, "^Abschlussdatum: (\(ubsDay))(?: .*)?$", "Abschlussdatum")[1]
    guard try importDate(settlement.day) >= importDate(date) else {
        throw ubsInvalid("Handelsabschluss liegt nach der Valuta.")
    }
    let units: [TransactionUnit]
    var invertedRate = false
    if settlement.currency == position.currency {
        guard ubsMatches(text, #"^[A-Z]{3} / [A-Z]{3} zu "#).isEmpty else {
            throw ubsInvalid("Wechselkurs ist der Kontowährung nicht eindeutig zugeordnet.")
        }
        units = try ubsCharges(text, currency: settlement.currency, foreign: nil, negative: !buy)
        guard settlement.amount == gross + (buy ? ubsChargesTotal(units) : -ubsChargesTotal(units)) else {
            throw ubsInvalid("Kurswert und Kosten stimmen nicht mit der Kontobuchung überein.")
        }
    } else {
        (units, invertedRate) = try ubsExchangeUnits(
            text, settlement: settlement, position: position, gross: gross, buy: buy)
    }
    try appendUBSTrade(&result, context: context, position: position, buy: buy, date: importDate(date),
                       currency: settlement.currency, amount: settlement.amount, units: units, note: ubsOrderNote(text))
    if invertedRate && result.transactions.contains(where: { $0.units.contains(where: { $0.type == "GROSS_VALUE" }) }) {
        // For this historical UBS layout, PP stores the reciprocal even though the printed rate runs in the opposite direction.
        result.warnings.append("UBS Switzerland AG: Der Wechselkurs wird wie in PP als Kehrwert des im Beleg ausgewiesenen Kurses gespeichert.")
    }
}

private func ubsExchangeUnits(
    _ text: String, settlement: UBSBankSettlement, position: UBSBankPosition, gross: Decimal, buy: Bool
) throws -> ([TransactionUnit], Bool) {
    let pair = "\(position.currency) / \(settlement.currency)"
    let detail = try ubsOne(text, "^\(pair) zu (\(ubsNumber))(?: \(position.currency) (\(ubsNumber)))?$", "Wechselkurs")
    let exchange = try ubsDecimal(detail[1], precision: 10)
    guard exchange > 0 else { throw ubsInvalid("Wechselkurs muss positiv sein.") }
    let separate = detail[2].isEmpty
    let printed = try ubsOne(text, "^\(settlement.currency) (\(ubsNumber))$", "Umgerechneter Kurswert")[1]
    let local = try ubsDecimal(printed)
    let rate = UBSBankRate(
        currency: settlement.currency, foreignCurrency: position.currency, displayedRate: exchange,
        originalRate: separate ? rounded(1 / exchange, scale: 10) : exchange)
    var units = try ubsCharges(text, currency: settlement.currency, foreign: rate, negative: !buy)
    let foreignCosts = units.compactMap(\.forexAmount).reduce(Decimal.zero) { $0 + decimalValue($1) }
    let foreignSubtotal: Decimal
    if separate {
        let original = try ubsOne(text, "^\(position.currency) (\(ubsNumber))$", "Kurswert vor Devisenumrechnung")[1]
        foreignSubtotal = try ubsDecimal(original)
    } else {
        foreignSubtotal = try ubsDecimal(detail[2])
    }
    guard foreignSubtotal == gross + (buy ? foreignCosts : -foreignCosts),
          abs(rounded(foreignSubtotal * exchange) - local) <= ubsCent else {
        throw ubsInvalid("Ausgewiesene Devisenumrechnung widerspricht Kurswert oder Kosten.")
    }
    let allCosts = ubsChargesTotal(units)
    let impliedGross = settlement.amount + (buy ? -allCosts : allCosts)
    let expectedNet = local + (buy ? 1 : -1) * (allCosts - rounded(foreignCosts * exchange))
    guard abs(expectedNet - settlement.amount) <= ubsCent,
          abs(rounded(gross * exchange) - impliedGross) <= ubsCent else {
        throw ubsInvalid("Devisenumrechnung und Kontobetrag widersprechen einander.")
    }
    let grossUnit = rate.unit(type: "GROSS_VALUE", foreignAmount: gross, amount: impliedGross)
    if impliedGross == local { units.insert(grossUnit, at: 0) } else { units.append(grossUnit) }
    return (units, separate)
}

func parseUBSCorporateTrade(
    _ text: String, kind: String, context: ImportContext, result: inout ImportPreview
) throws {
    let capital = kind.hasPrefix("RÜCKZAHLUNG")
    let settlement = try ubsSettlement(text, buy: false, uppercase: capital)
    let position: UBSBankPosition
    let gross: Decimal
    let bookingDate: String
    if capital {
        let id = try ubsOne(text, "^STUECKZAHL VALOR ([A-Z0-9]{5,9}) ISIN (\(ubsISIN)) ANSATZ$", "Valor und ISIN")
        let row = try ubsOne(
            text, "^(\(ubsNumber)) (.+) BRUTTO\\n(.+)\\n(.+) \\((\(ubsTicker))\\) ([A-Z]{3}) (\(ubsNumber))$",
            "Kapitalrückzahlung")
        let total = try ubsOne(text, "^BRUTTO ([A-Z]{3}) (\(ubsNumber))$", "Bruttobetrag")
        gross = try ubsDecimal(total[2])
        let shares = try ubsPositiveShares(row[1])
        guard total[1] == row[6], gross == rounded(decimalValue(shares) * (try ubsDecimal(row[7], precision: 8))) else {
            throw ubsInvalid("Stückzahl und Preis der Kapitalrückzahlung widersprechen dem Bruttobetrag.")
        }
        position = UBSBankPosition(
            name: [row[3], row[4], row[2]].joined(separator: " "), isin: id[2], valor: id[1],
            currency: row[6], ticker: row[5], shares: shares)
        bookingDate = try ubsOne(text, "^VERFALL (\(ubsDay))(?: .*)?$", "Verfall")[1]
        result.warnings.append("UBS Switzerland AG: Die Kapitalrückzahlung erzeugt wie in PP einen Verkauf mit Stückzahl. Bitte prüfen, ob eine Ausbuchung beabsichtigt ist.")
    } else {
        let (item, price) = try ubsPosition(text, exchangeTrade: false)
        position = item
        let total = try ubsOne(text, "^Zum Preis von ([A-Z]{3}) (\(ubsNumber))$", "Bruttobetrag")
        gross = try ubsDecimal(total[2])
        guard total[1] == position.currency,
              abs(rounded(decimalValue(position.shares) * price) - gross) <= ubsCent else {
            throw ubsInvalid("Stückzahl oder Kurs der Kapitalmaßnahme widerspricht dem Bruttobetrag.")
        }
        bookingDate = settlement.day
    }
    let date = try importDate(bookingDate)
    let units: [TransactionUnit]
    if settlement.currency == position.currency {
        guard settlement.amount == gross, bookingDate == settlement.day else {
            throw ubsInvalid("Kapitalmaßnahme und Gutschrift widersprechen einander.")
        }
        units = []
    } else {
        let pair = try ubsOne(
            text, "^\(position.currency)/\(settlement.currency) (\(ubsNumber)) \(settlement.currency) (\(ubsNumber))$",
            "Wechselkurs der Kapitalmaßnahme")
        let rate = try ubsDecimal(pair[1], precision: 10)
        guard rate > 0, try ubsDecimal(pair[2]) == settlement.amount,
              abs(rounded(rate * gross) - settlement.amount) <= ubsCent else {
            throw ubsInvalid("Devisenumrechnung widerspricht der Gutschrift.")
        }
        let fx = UBSBankRate(currency: settlement.currency, foreignCurrency: position.currency,
                             displayedRate: rate, originalRate: rate)
        units = [fx.unit(type: "GROSS_VALUE", foreignAmount: gross, amount: settlement.amount)]
    }
    if kind == "FRAKTIONS-ABRECHNUNG",
       let year = try ubsOptional(text, #"^Anzeige / Abrechnung Erstellt am .+ ([0-9]{4})$"#, "Belegjahr")?[1],
       date.prefix(4) != year {
        result.warnings.append("UBS Switzerland AG: Die Valuta der Fraktionsabrechnung liegt in einem anderen Jahr als das Belegdatum.")
    }
    try appendUBSTrade(&result, context: context, position: position, buy: false, date: date,
                       currency: settlement.currency, amount: settlement.amount, units: units, note: ubsOrderNote(text))
}
