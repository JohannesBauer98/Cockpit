import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on CreditSuisseAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let creditSuisseSource = "Credit Suisse AG"
private let creditSuisseDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let creditSuisseNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let creditSuisseISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let creditSuisseTradeHeader = #"^Ihr (Kauf|Verkauf)(?: .*)?$"#
private let creditSuisseIncomeHeader = #"^Ertragsabrechnung(?: .*)?$"#

func isCreditSuisseDocument(_ raw: String) -> Bool {
    !creditSuisseMatches(
        creditSuisseText(raw), #"^CREDIT SUISSE(?: \(Schweiz\))? AG(?: |$)"#).isEmpty
}

func parseCreditSuissePDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: creditSuisseSource)
    do {
        let text = creditSuisseText(raw)
        let trade = try creditSuisseOptional(text, creditSuisseTradeHeader, "Wertschriftenabrechnung")
        let income = try creditSuisseOptional(text, creditSuisseIncomeHeader, "Ertragsabrechnung")
        guard (trade != nil) != (income != nil) else {
            throw creditSuisseInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        if let trade {
            try parseCreditSuisseTrade(text, buy: trade[1] == "Kauf", context: context, result: &result)
        } else {
            try parseCreditSuisseIncome(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: creditSuisseSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func creditSuisseText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

private func creditSuisseInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Credit Suisse AG: " + message)
}

private func creditSuisseMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func creditSuisseOptional(_ text: String, _ pattern: String, _ field: String) throws -> [String]? {
    let rows = creditSuisseMatches(text, pattern)
    guard rows.count <= 1 else { throw creditSuisseInvalid("\(field) ist mehrdeutig.") }
    return rows.first
}

private func creditSuisseOne(_ text: String, _ pattern: String, _ field: String) throws -> [String] {
    guard let row = try creditSuisseOptional(text, pattern, field) else {
        throw creditSuisseInvalid("\(field) fehlt.")
    }
    return row
}

private func creditSuisseDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "en", precision: precision))
}

private struct CreditSuissePosition {
    let name: String
    let isin: String
    let valor: String
    let currency: String
    let nominal: Decimal
    let bond: Bool

    var shares: String { decimalString(bond ? rounded(nominal / 100, scale: 8) : nominal) }

    func security(context: ImportContext, result: inout ImportPreview) throws -> Security {
        let matches = (context.existingSecurities + result.securities).filter { $0.isin == isin || $0.wkn == valor }
        let active = matches.filter { $0.retired != true }
        let candidates = active.isEmpty ? matches : active
        if let existing = candidates.first {
            guard candidates.count == 1, existing.currency == currency,
                  existing.isin == nil || existing.isin == isin, existing.wkn == nil || existing.wkn == valor else {
                throw creditSuisseInvalid("ISIN, Valor oder Wertpapierwährung widerspricht dem Bestand.")
            }
            return existing
        }
        // PP stores Swiss Valor identifiers in the WKN field, including those longer than six characters.
        let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: currency,
                                isin: isin, wkn: valor, feed: "MANUAL")
        result.securities.append(security)
        return security
    }
}

private func creditSuissePosition(
    _ text: String, currency: String, income: Bool
) throws -> CreditSuissePosition {
    let identity = try creditSuisseOne(
        text, "^Valor ([A-Z0-9]{5,9}),.* ISIN (\(creditSuisseISIN))$", "Valor und ISIN")
    let before = text.components(separatedBy: identity[0])[0]
    let heading = try creditSuisseOne(
        before, income ? creditSuisseIncomeHeader : creditSuisseTradeHeader, "Abrechnungskopf")
    let positionText = before.components(separatedBy: heading[0]).last ?? before
    let bond = try creditSuisseOptional(
        positionText, "^([A-Z]{3}) (\(creditSuisseNumber)) (\(creditSuisseNumber) % .+)$", "Anleihennominal")
    let name: String
    let quantity: String
    if let bond {
        guard bond[1] == currency else { throw creditSuisseInvalid("Nominalwährung widerspricht der Abrechnung.") }
        name = bond[3]
        quantity = bond[2]
    } else {
        let suffix = income ? "$" : " ([A-Z]{3}) \(creditSuisseNumber)$"
        let equity = try creditSuisseOne(
            positionText, "^(\(creditSuisseNumber)) (.+?)" + suffix, "Wertpapier und Stückzahl")
        guard income || equity[3] == currency else {
            throw creditSuisseInvalid("Titelwährung widerspricht der Abrechnung.")
        }
        name = equity[2]
        quantity = equity[1]
    }
    let nominal = try creditSuisseDecimal(quantity, precision: 8)
    guard nominal > 0 else { throw creditSuisseInvalid("Stückzahl oder Nominalbetrag muss positiv sein.") }
    return CreditSuissePosition(
        name: name, isin: identity[2], valor: identity[1], currency: currency, nominal: nominal, bond: bond != nil)
}

private func creditSuisseMoney(
    _ text: String, label: String, currency: String, negative: Bool
) throws -> Decimal? {
    let candidates = creditSuisseMatches(text, "^\(label)(?: |$)")
    guard !candidates.isEmpty else { return nil }
    let row = try creditSuisseOne(text, "^\(label) ([A-Z]{3}) (-? *\(creditSuisseNumber))$", label)
    let amount = try creditSuisseDecimal(row[2])
    guard row[1] == currency, (amount == 0 || (amount < 0) == negative), candidates.count == 1 else {
        throw creditSuisseInvalid("Währung, Vorzeichen oder Anzahl für \(label) ist widersprüchlich.")
    }
    return abs(amount)
}

private func creditSuisseCharges(
    _ text: String, currency: String, negative: Bool
) throws -> (units: [TransactionUnit], unallocated: Decimal) {
    let rules = [("Eidgenössische Umsatzabgabe", "TAX"), ("Quellensteuer", "TAX"),
                 ("Kommission [^\\n]+", "FEE"), ("Kosten und Abgaben(?! Ausland)", "FEE")]
    var units: [TransactionUnit] = []
    for (label, type) in rules {
        if let amount = try creditSuisseMoney(text, label: label, currency: currency, negative: negative) {
            units.append(TransactionUnit(type: type, amount: decimalString(amount), currency: currency))
        }
    }
    let other = try creditSuisseMoney(
        text, label: "Kosten und Abgaben Ausland", currency: currency, negative: negative) ?? 0
    return (units, other)
}

private func creditSuisseNet(
    _ text: String, credit: Bool
) throws -> (currency: String, amount: Decimal) {
    let row = try creditSuisseOne(text, "^(Gutschrift|Belastung) ([A-Z]{3}) (\(creditSuisseNumber))$", "Kontobuchung")
    let amount = try creditSuisseDecimal(row[3])
    guard (row[1] == "Gutschrift") == credit, amount > 0 else {
        throw creditSuisseInvalid("Buchungsrichtung oder Kontobetrag ist widersprüchlich.")
    }
    return (row[2], amount)
}

private func parseCreditSuisseTrade(
    _ text: String, buy: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let net = try creditSuisseNet(text, credit: !buy)
    let grossRow = try creditSuisseOne(text, "^Kurswert ([A-Z]{3}) (\(creditSuisseNumber))$", "Kurswert")
    guard grossRow[1] == net.currency else { throw creditSuisseInvalid("Kurswert und Konto verwenden verschiedene Währungen.") }
    let position = try creditSuissePosition(text, currency: grossRow[1], income: false)
    let pricePattern = position.bond
        ? "^zum Kurs von (\(creditSuisseNumber)) %$"
        : "^zum Kurs von \(position.currency) (\(creditSuisseNumber))$"
    let price = try creditSuisseOne(text, pricePattern, "Ausführungskurs")[1]
    let gross = try creditSuisseDecimal(grossRow[2])
    let rate = try creditSuisseDecimal(price, precision: 8)
    let expectedGross = rounded(position.nominal * rate / (position.bond ? 100 : 1))
    guard abs(gross - expectedGross) <= Decimal(string: "0.01")! else {
        throw creditSuisseInvalid("Stückzahl, Ausführungskurs und Kurswert widersprechen einander.")
    }
    let interest = try creditSuisseMoney(
        text, label: "Zins [0-9]+ Tage", currency: net.currency, negative: false) ?? 0
    if interest > 0 {
        let subtotal = try creditSuisseOne(text, "^\(net.currency) (\(creditSuisseNumber))$", "Zwischensumme mit Stückzins")[1]
        guard position.bond, try creditSuisseDecimal(subtotal) == gross + interest else {
            throw creditSuisseInvalid("Stückzins und Zwischensumme widersprechen einander.")
        }
    }
    let charges = try creditSuisseCharges(text, currency: net.currency, negative: !buy)
    let expenses = charges.units.reduce(charges.unallocated) { $0 + decimalValue($1.amount) }
    let refund = try creditSuisseMoney(text, label: "Internet-Vergünstigung", currency: net.currency, negative: buy) ?? 0
    let unrebated = gross + interest + (buy ? expenses : -expenses)
    guard net.amount == unrebated + (buy ? -refund : refund) else {
        throw creditSuisseInvalid("Kurswert, Stückzinsen, Kosten und Vergünstigung passen nicht zur Kontobuchung.")
    }
    if !buy, refund > 0 {
        let expected = decimalString(net.amount)
        let original = decimalString(net.amount + refund * 2)
        throw creditSuisseInvalid("Die Verkaufsgutschrift von \(expected) \(net.currency) enthält die Internet-Vergünstigung bereits. Der Originalimport würde mit separater Vergünstigung \(original) \(net.currency) gutschreiben. Bitte den Beleg manuell erfassen.")
    }
    let day = try creditSuisseOne(text, "^Datum (\(creditSuisseDay))$", "Handelstag")[1]
    let dayValue = try importDate(day)
    let valueDate = try creditSuisseOne(text, "^Valuta (\(creditSuisseDay))$", "Valuta")[1]
    guard try importDate(valueDate) >= dayValue else { throw creditSuisseInvalid("Valuta liegt vor dem Handelstag.") }
    let time = try creditSuisseTradeTime(text, quantity: position.nominal)
    let date = try time.map { try importDate(day + " " + $0) } ?? dayValue
    let security = try position.security(context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date,
        amount: decimalString(unrebated), currency: net.currency,
        shares: position.shares, securityID: security.id, units: charges.units)
    if refund > 0 {
        try appendImportTransaction(
            &result, context, type: "FEES_REFUND", date: dayValue, amount: decimalString(refund),
            currency: net.currency, shares: position.shares, securityID: security.id)
    }
    if charges.unallocated > 0 {
        result.warnings.append("Credit Suisse AG: Die ausgewiesenen Auslandskosten sind im Kontobetrag enthalten und werden wie in PP ohne eigene Kosteneinheit übernommen.")
    }
}

private func creditSuisseTradeTime(_ text: String, quantity: Decimal) throws -> String? {
    let marker = try creditSuisseOptional(text, #"^Ausführungszeit$"#, "Ausführungsdetails")
    guard let marker else { return nil }
    let after = text.components(separatedBy: marker[0])[1]
    let row = "^(\(creditSuisseNumber)) +\\S+ +([0-9]{2}:[0-9]{2}:[0-9]{2}) +[A-Z0-9]{3,4} +.+$"
    let fills = creditSuisseMatches(after, row)
    guard let first = fills.first else { throw creditSuisseInvalid("Ausführungsdetails enthalten keine lesbare Zeit.") }
    let total = try fills.reduce(Decimal.zero) { $0 + (try creditSuisseDecimal($1[1], precision: 8)) }
    guard total == quantity else { throw creditSuisseInvalid("Teilausführungen stimmen nicht mit der gehandelten Stückzahl überein.") }
    return first[2]
}

private func parseCreditSuisseIncome(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let net = try creditSuisseNet(text, credit: true)
    let row = try creditSuisseOne(text, "^Bruttoertrag ([A-Z]{3}) (\(creditSuisseNumber))$", "Bruttoertrag")
    guard row[1] == net.currency else { throw creditSuisseInvalid("Bruttoertrag und Konto verwenden verschiedene Währungen.") }
    let gross = try creditSuisseDecimal(row[2])
    let position = try creditSuissePosition(text, currency: row[1], income: true)
    if !position.bond {
        let unit = try creditSuisseOne(text, "^Dividende \(position.currency) (\(creditSuisseNumber))$", "Dividende je Stück")[1]
        let expected = try rounded(position.nominal * creditSuisseDecimal(unit, precision: 8))
        guard abs(gross - expected) <= Decimal(string: "0.01")! else {
            throw creditSuisseInvalid("Stückzahl, Dividende je Stück und Bruttoertrag widersprechen einander.")
        }
    }
    let charges = try creditSuisseCharges(text, currency: net.currency, negative: true)
    let expenses = charges.units.reduce(charges.unallocated) { $0 + decimalValue($1.amount) }
    guard net.amount == gross - expenses else {
        throw creditSuisseInvalid("Bruttoertrag, Steuerabzug und Gutschrift widersprechen einander.")
    }
    let value = try creditSuisseOne(text, "^Valuta (\(creditSuisseDay))$", "Valuta")[1]
    let date = try importDate(value)
    let rawExDate = try creditSuisseOptional(text, "^Ex-Datum (\(creditSuisseDay))$", "Ex-Tag")?[1]
    let exDate = try rawExDate.map { try importDate($0) }
    if let exDate, exDate > date { throw creditSuisseInvalid("Ex-Tag liegt nach der Gutschrift.") }
    let note = try creditSuisseOptional(text, #"^(Semesterzinsen|Quartalsdividende)$"#, "Ertragsart")?[1]
    let security = try position.security(context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(net.amount),
        currency: net.currency, shares: position.shares, securityID: security.id, units: charges.units, note: note)
    result.transactions[result.transactions.count - 1].exDate = exDate
}
