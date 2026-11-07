import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on BankSLMPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let slmBank = "Bank SLM AG"
private let slmDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let slmNumber = #"(?:[0-9]{1,3}(?:['’ ][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let slmISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let slmTradeHeader = #"^B[ö�]rsenabrechnung - (Kauf|Verkauf)$"#
private let slmIncomeHeader = #"^Dividende$"#
private let slmCent = Decimal(string: "0.01")!

func isBankSLMDocument(_ raw: String) -> Bool {
    let text = slmText(raw)
    let legacy = #"^Spar \+ Leihkasse M[ü�]nsingen AG$"#
    let present = #"^(?:Bank SLM AG .* Postcheck .+|Freundliche Gr[ü�]sse\nBank SLM AG)$"#
    return !slmMatches(text, legacy).isEmpty || !slmMatches(text, present).isEmpty
}

func parseBankSLMPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: slmBank)
    do {
        let text = slmText(raw)
        let trade = try slmOptional(text, slmTradeHeader, "Börsenabrechnung")
        let income = try slmOptional(text, slmIncomeHeader, "Dividendenabrechnung")
        guard (trade != nil) != (income != nil) else {
            throw slmInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        if let trade {
            try parseSLMTrade(text, buy: trade[1] == "Kauf", context: context, result: &result)
        } else {
            try parseSLMIncome(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: slmBank)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func slmText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

private func slmInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Bank SLM AG: " + message)
}

private func slmMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func slmOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = slmMatches(text, pattern)
    guard rows.count <= 1 else { throw slmInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func slmOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try slmOptional(text, pattern, label) else { throw slmInvalid("\(label) fehlt.") }
    return row
}

private func slmDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private struct SLMPosition {
    let name: String
    let valor: String
    let isin: String?
    let currency: String

    func security(
        context: ImportContext, result: inout ImportPreview, alternativeCurrency: String?
    ) throws -> Security {
        let matches = (context.existingSecurities + result.securities).filter {
            $0.wkn == valor || (isin != nil && $0.isin == isin)
        }
        let active = matches.filter { $0.retired != true }
        let candidates = active.isEmpty ? matches : active
        if let existing = candidates.first {
            guard candidates.count == 1, existing.currency == currency || existing.currency == alternativeCurrency,
                  isin == nil || existing.isin == nil || existing.isin == isin,
                  existing.wkn == nil || existing.wkn == valor else {
                throw slmInvalid("ISIN, Valor oder Wertpapierwährung widerspricht dem Bestand.")
            }
            return existing
        }
        // PP stores the Swiss Valor in the WKN field.
        let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: currency,
                                isin: isin, wkn: valor, feed: "MANUAL")
        result.securities.append(security)
        return security
    }
}

private struct SLMExchange {
    let source: String
    let target: String
    let rate: Decimal
    let printedAmount: Decimal
}

private func slmExchange(_ text: String) throws -> SLMExchange? {
    let labels = slmMatches(text, #"^Change(?: |$)"#)
    guard !labels.isEmpty else { return nil }
    let row = try slmOne(
        text, "^Change ([A-Z]{3}) */ *([A-Z]{3}) (\(slmNumber)) ([A-Z]{3}) (-?\(slmNumber))$",
        "Devisenumrechnung")
    let rate = try slmDecimal(row[3], precision: 10)
    guard labels.count == 1, rate > 0, row[1] != row[2], row[2] == row[4] else {
        throw slmInvalid("Währungen oder Kurs der Devisenumrechnung sind widersprüchlich.")
    }
    return try SLMExchange(source: row[1], target: row[2], rate: rate, printedAmount: slmDecimal(row[5]))
}

private func slmCosts(
    _ text: String, currency: String, exchange: SLMExchange?, retainForeign: Bool
) throws -> [TransactionUnit] {
    let rules = [(#"Eidg\. Umsatzabgabe"#, "TAX"), (#"[0-9]+% Verrechnungssteuer"#, "TAX"),
                 (#"[0-9]+% Quellensteuer"#, "TAX"), (#"[0-9]+% Nicht r[ü�]ckforderbare Steuern"#, "TAX"),
                 ("Eigene Courtage", "FEE"), (#"B[ö�]rsengeb[ü�]hr Inland"#, "FEE"), (#"B[ö�]rsengeb[ü�]hr(?! Inland)"#, "FEE")]
    return try rules.compactMap { label, type in
        guard !slmMatches(text, "^\(label)(?: |$)").isEmpty else { return nil }
        let row = try slmOne(text, "^\(label) ([A-Z]{3}) -(\(slmNumber))$", label)
        let amount = try slmDecimal(row[2])
        if row[1] == currency {
            return TransactionUnit(type: type, amount: decimalString(amount), currency: currency)
        }
        guard let exchange, row[1] == exchange.source, currency == exchange.target else {
            throw slmInvalid("Fremdwährung der Kosten hat keinen belegten Wechselkurs.")
        }
        return TransactionUnit(type: type, amount: decimalString(rounded(amount * exchange.rate)), currency: currency,
                               forexAmount: retainForeign ? decimalString(amount) : nil,
                               forexCurrency: retainForeign ? exchange.source : nil,
                               exchangeRate: retainForeign ? decimalString(exchange.rate) : nil)
    }
}

private func parseSLMTrade(
    _ text: String, buy: Bool, context: ImportContext, result: inout ImportPreview
) throws {
    let lead = "^Wir haben f[ü�]r Sie am (\(slmDay)) (gekauft|verkauft)\\."
    let identity = try slmOne(
        text, lead + "\\n(\(slmNumber)) ([^\\n]+)\\n([^\\n]+)\\nValor: ([A-Z0-9]{5,9})$",
        "Handelsposition und Valor")
    guard (identity[2] == "gekauft") == buy else {
        throw slmInvalid("Abrechnungskopf und Handelsrichtung widersprechen einander.")
    }
    let gross = try slmOne(text, "^Total Kurswert ([A-Z]{3}) (-?\(slmNumber))$", "Kurswert")
    let net = try slmOne(text, "^Netto ([A-Z]{3}) (-?\(slmNumber))$", "Netto")
    let signedGross = try slmDecimal(gross[2])
    let signedNet = try slmDecimal(net[2])
    guard buy ? signedGross < 0 && signedNet < 0 : signedGross > 0 && signedNet > 0 else {
        throw slmInvalid("Vorzeichen der Abrechnung widersprechen der Handelsrichtung.")
    }
    let shares = try slmDecimal(identity[3], precision: 8)
    guard shares > 0 else { throw slmInvalid("Stückzahl muss positiv sein.") }
    try slmValidateFills(text, shares: shares, gross: abs(signedGross))
    let booking = try importDate(identity[1])
    if let valuta = try slmOptional(text, "^Valuta: (\(slmDay))$", "Valuta")?[1],
       try importDate(valuta) < booking {
        throw slmInvalid("Valuta liegt vor dem Handelstag.")
    }

    // The PP trade statement lists Valor identifiers. Income statements may also contain an ISIN.
    let position = SLMPosition(name: identity[5] + " " + identity[4], valor: identity[6], isin: nil,
                               currency: gross[1])
    let exchange = try slmExchange(text)
    var localGross = abs(signedGross)
    if gross[1] != net[1] {
        guard let exchange, exchange.source == gross[1], exchange.target == net[1],
              abs(rounded(signedGross * exchange.rate) - exchange.printedAmount) <= slmCent,
              buy ? exchange.printedAmount < 0 : exchange.printedAmount > 0 else {
            throw slmInvalid("Devisenumrechnung widerspricht Handels- oder Kontowährung.")
        }
        localGross = abs(exchange.printedAmount)
    } else if exchange != nil {
        throw slmInvalid("Die Abrechnung enthält eine zusätzliche, nicht zuordenbare Devisenumrechnung.")
    }
    let security = try position.security(context: context, result: &result, alternativeCurrency: net[1])
    var units = try slmCosts(text, currency: net[1], exchange: exchange, retainForeign: security.currency != net[1])
    let expenses = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard abs(signedNet) == localGross + (buy ? expenses : -expenses) else {
        throw slmInvalid("Kurswert, Abgaben und Courtage stimmen nicht mit dem Nettobetrag überein.")
    }
    if let exchange, security.currency != net[1] {
        units.insert(TransactionUnit(
            type: "GROSS_VALUE", amount: decimalString(localGross), currency: net[1],
            forexAmount: decimalString(abs(signedGross)), forexCurrency: exchange.source,
            exchangeRate: decimalString(exchange.rate)), at: 0)
    }
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: booking, amount: decimalString(abs(signedNet)),
        currency: net[1], shares: decimalString(shares), securityID: security.id, units: units)
}

private func slmValidateFills(_ text: String, shares: Decimal, gross: Decimal) throws {
    let heading = try slmOne(text, #"^Menge/Nominal Preis$"#, "Ausführungstabelle")
    let section = text.components(separatedBy: heading[0])[1].components(separatedBy: "\nTotal Kurswert")[0]
    let lines = section.components(separatedBy: "\n").filter { !$0.isEmpty }
    var quantity: Decimal = 0
    var value: Decimal = 0
    for line in lines {
        let row = try slmOne(line, "^(\(slmNumber)) +(\(slmNumber))$", "Teilausführung")
        let shares = try slmDecimal(row[1], precision: 8)
        let price = try slmDecimal(row[2], precision: 8)
        guard shares > 0, price > 0 else { throw slmInvalid("Teilausführung hat eine leere Stückzahl oder einen leeren Kurs.") }
        quantity += shares
        value += shares * price
    }
    guard quantity == shares, abs(rounded(value) - gross) <= slmCent else {
        throw slmInvalid("Teilausführungen stimmen nicht mit Stückzahl oder Kurswert überein.")
    }
}

private func parseSLMIncome(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let position = try slmOne(
        text, "^([^\\n]+) Ex Datum: (\(slmDay))\\n([^\\n]+)\\nValor: ([A-Z0-9]{5,9})\\nISIN: (\(slmISIN))$",
        "Dividendenposition")
    let gross = try slmOne(
        text, "^Brutto \\((\(slmNumber)) \\* ([A-Z]{3}) (\(slmNumber))\\) ([A-Z]{3}) (\(slmNumber))$",
        "Bruttodividende")
    let net = try slmOne(text, "^Netto ([A-Z]{3}) (\(slmNumber))$", "Nettodividende")
    let shares = try slmDecimal(gross[1], precision: 8)
    let value = try slmDecimal(gross[5])
    let amount = try slmDecimal(net[2])
    let unitPrice = try slmDecimal(gross[3], precision: 8)
    guard shares > 0, amount > 0, gross[2] == gross[4], gross[4] == net[1], rounded(shares * unitPrice) == value else {
        throw slmInvalid("Stückdividende, Bruttowert oder Nettowährung sind widersprüchlich.")
    }
    if let holdings = try slmOptional(
        text, "^Bestand: (\(slmNumber)) zu ([A-Z]{3}) (\(slmNumber))$", "Bestand und Stückdividende")
    {
        guard holdings[2] == net[1], try slmDecimal(holdings[1], precision: 8) == shares,
              try slmDecimal(holdings[3], precision: 8) == unitPrice else {
            throw slmInvalid("Bestand und Stückdividende widersprechen der Bruttoberechnung.")
        }
    }
    let exchange = try slmExchange(text)
    if let exchange {
        guard exchange.source == net[1], abs(rounded(amount * exchange.rate) - exchange.printedAmount) <= slmCent else {
            throw slmInvalid("Ausgewiesener Devisengegenwert widerspricht der Nettodividende.")
        }
    }
    let fields = SLMPosition(name: position[3] + " " + position[1], valor: position[4], isin: position[5],
                             currency: gross[4])
    let security = try fields.security(context: context, result: &result, alternativeCurrency: exchange?.target)
    var units = try slmCosts(text, currency: net[1], exchange: nil, retainForeign: false)
    guard value - units.reduce(.zero, { $0 + decimalValue($1.amount) }) == amount else {
        throw slmInvalid("Brutto und Steuerabzug stimmen nicht mit der Nettodividende überein.")
    }
    if let exchange, security.currency == exchange.target {
        units.insert(TransactionUnit(
            type: "GROSS_VALUE", amount: decimalString(value), currency: net[1],
            forexAmount: decimalString(rounded(value * exchange.rate)), forexCurrency: exchange.target,
            exchangeRate: decimalString(rounded(1 / exchange.rate, scale: 10))), at: 0)
    }
    let day = try slmOne(
        text, "^Am (\(slmDay)) wurde folgende Dividende gutgeschrieben:$", "Gutschriftstag")[1]
    let date = try importDate(day)
    let exDate = try importDate(position[2])
    guard exDate <= date else { throw slmInvalid("Ex-Tag liegt nach der Gutschrift.") }
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount), currency: net[1],
        shares: decimalString(shares), securityID: security.id, units: units)
    result.transactions[result.transactions.count - 1].exDate = exDate
}
