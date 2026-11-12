import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on KeytradeBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let keytradeDay = #"[0-9]{2}/[0-9]{2}/[0-9]{4}"#
let keytradeNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
let keytradeMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
let keytradeISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let keytradeIssuer = #"(?m)^ *Keytrade Bank(?: Luxembourg S\.A\.|, (?:succursale belge|Belgisch bijkantoor))(?:[ \t]|$)"#
private let keytradeTradeTitle = #"^(?:Numéro de réf\. *: [A-Z0-9]+/[0-9]{2}A)?(Kauf|Verkauf|Achat|Vente|Aankoop|Verkoop) "#
private let keytradeDividendTitle = #"^(?:(?:Betrag|Montant): |Coupon(?: A)?$)"#

func isKeytradeBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(12_288)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, keytradeIssuer) != nil
}

func parseKeytradeBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Keytrade Bank")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw keytradeError("Die Belegzeilen sind nicht zuverlässig abgegrenzt.")
        }
        let trades = keytradeMatches(lines, keytradeTradeTitle)
        let dividends = keytradeMatches(lines, keytradeDividendTitle)
        guard trades.count + dividends.count == 1 else {
            throw keytradeError("Die Abrechnung ist unbekannt oder mehrfach vorhanden.")
        }
        if !trades.isEmpty {
            try parseKeytradeTrade(lines, context: context, result: &result)
        } else {
            try parseKeytradeDividend(lines, context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseKeytradeTrade(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let trade = try keytradeField(lines,
        "\(keytradeTradeTitle)(\(keytradeNumber)) (.+?) \\((\(keytradeISIN))\\) (?:für|à|aan) ([0-9.,I]+) ([A-Z]{3})(?:Type d' instrument: Actions)?$",
        "Wertpapier, Stückzahl und Ausführungskurs").fields
    let buy = ["Kauf", "Achat", "Aankoop"].contains(trade[1])
    let shares = try keytradeDecimal(trade[2], precision: 8)
    let currency = trade[6]
    let extractedPrice = trade[5].replacingOccurrences(of: #"(?<=[0-9])I(?=[0-9])"#, with: "", options: .regularExpression)
    guard regexFirst(extractedPrice, "^\(keytradeNumber)$") != nil,
        extractedPrice == trade[5] || (trade[1] == "Verkoop" && currency == "USD") else {
        throw keytradeError("Der Ausführungskurs ist nicht eindeutig lesbar.")
    }
    let price = try keytradeDecimal(extractedPrice, precision: 8)
    let gross = try keytradeField(lines,
        "(?:Bruttobetrag|Montant brut|Brutobedrag) (?:U )?([+-] )?(\(keytradeMoney)) ([A-Z]{3})(?:$|[DT])",
        "Bruttobetrag").fields
    let grossAmount = try keytradeDecimal(gross[2])
    let net = try keytradeField(lines,
        "^(Lastschrift|Débit|Debet|Gutschrift|Crédit|Credit) (\(keytradeMoney)) ([A-Z]{3})(?: ([A-Z]{3})| (?:Valutadatum|Date valeur) \(keytradeDay))?$",
        "Kontobuchung").fields
    let amount = try keytradeDecimal(net[2])
    let debit = ["Lastschrift", "Débit", "Debet"].contains(net[1])
    guard buy == debit, amount > 0, shares > 0, price > 0, gross[3] == currency, net[3] == currency,
        net[4].isEmpty || net[4] == currency, rounded(shares * price) == grossAmount, gross[1].isEmpty || gross[1] == (buy ? "- " : "+ ")
    else { throw keytradeError("Stückzahl, Kurswert, Währung und Buchungsrichtung stimmen nicht überein.") }

    let bookingDate = try keytradeExecutionDate(lines)
    let note = try keytradeOptional(lines,
        #"^(?:Auftragstyp|Type d' *ordre|Ordertype) *: (Limit \([0-9.,]+ ?[A-Z]{3,4}\)|Market)(?: I)?$"#, "Auftragsart")?[1]
    let compressedDutch = try keytradeOptional(lines,
        "^Beurstaks D - (\(keytradeMoney)) USD\\+ (\(keytradeMoney)) USD- (\(keytradeNumber))% - (\(keytradeMoney)) EUR$",
        "Aufgeschlüsselte niederländische Kosten")
    var units: [TransactionUnit] = []
    if let compressedDutch {
        guard trade[1] == "Verkoop", currency == "USD",
            lines.contains(where: { $0.hasSuffix("USDTransactiekosten") })
        else { throw keytradeError("Die mehrzeilige Kostenaufstellung passt nicht zum Verkauf.") }
        let fee = try keytradeDecimal(compressedDutch[1])
        let afterFee = try keytradeDecimal(compressedDutch[2])
        let percent = try keytradeDecimal(compressedDutch[3], precision: 8)
        let tax = try keytradeDecimal(compressedDutch[4])
        let rate = try keytradeRate(keytradeField(lines, "^Wisselkoers EUR/USD (\(keytradeNumber))$", "Devisenkurs").fields[1])
        guard grossAmount - fee == afterFee, rounded(grossAmount / rate * percent / 100) == tax else {
            throw keytradeError("Steuer, Gebühr und Zwischensumme der Kostenaufstellung stimmen nicht überein.")
        }
        units = [keytradeUnit("TAX", rounded(tax * rate), currency), keytradeUnit("FEE", fee, currency)]
    } else {
        let tax = try keytradeOptional(lines,
            "(?:Beurstaks|Taxe boursière) - (\(keytradeNumber))% - (\(keytradeMoney)) ([A-Z]{3})(?:$|Courtage|Makelaarsloon)", "Börsensteuer")
        if let tax {
            let value = try keytradeDecimal(tax[2])
            let percent = try keytradeDecimal(tax[1], precision: 8)
            guard tax[3] == currency, rounded(grossAmount * percent / 100) == value else {
                throw keytradeError("Die Börsensteuer passt nicht zum Kurswert.")
            }
            units.append(keytradeUnit("TAX", value, currency))
        }
        let fee = try keytradeOptional(lines,
            "(?:Transaktionskosten |Frais de transaction |Makelaarsloon - |Courtage - )(\(keytradeMoney)) ([A-Z]{3})$", "Handelsgebühr")
        if let fee {
            guard fee[2] == currency else { throw keytradeError("Die Handelsgebühr ist in einer anderen Währung ausgewiesen.") }
            units.append(keytradeUnit("FEE", try keytradeDecimal(fee[1]), currency))
        }
        let forex = try keytradeOptional(lines,
            "^Wechselkurs EUR/USD ([0-9.,]+) (\(keytradeMoney)) EUR$", "Informationskurs")
        if let forex {
            let quote = try keytradeRate(forex[1])
            guard currency == "USD", rounded(amount / quote) == (try keytradeDecimal(forex[2])) else {
                throw keytradeError("Der ausgewiesene EUR-Gegenwert ist nicht nachvollziehbar.")
            }
        }
    }
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard grossAmount + (buy ? charges : -charges) == amount else {
        throw keytradeError("Kontobetrag, Kurswert, Steuern und Gebühren stimmen nicht überein.")
    }
    try keytradeAppend(&result, context, type: buy ? "BUY" : "SELL", date: bookingDate, amount: amount,
        shares: shares, name: trade[3], isin: trade[4], currency: currency, units: units, note: note)
}

private func keytradeExecutionDate(_ lines: [String]) throws -> String {
    let key = "(Ausführungsdatum und -zeit|Date et heure d'exécution|Datum en tijdstip van uitvoering)"
    let time = #"[0-9]{2}:[0-9]{2}:[0-9]{2}"#
    let date = #"[0-9]{2}/P?[0-9]{2}/[0-9]{4}"#
    let fields = try keytradeField(lines, "\(key) *: (\(date))[ L](\(time)) (?:CET|EST)", "Ausführungszeit").fields
    let execution = try keytradeDate(fields[2].replacingOccurrences(of: "P", with: ""), time: fields[3])
    if fields[2].contains("P") {
        let order = try keytradeField(lines, "^Ordre créé à *: (\(keytradeDay)) (\(time)) CET$", "Auftragszeit").fields
        guard try keytradeDate(order[1], time: order[2]) == execution else {
            throw keytradeError("Ausführungs- und Auftragszeit sind nicht eindeutig lesbar.")
        }
    }
    return execution
}

func keytradeAppend(_ result: inout ImportPreview, _ context: ImportContext, type: String, date: String,
    amount: Decimal, shares: Decimal, name: String, isin: String, currency: String,
    units: [TransactionUnit], note: String?) throws {
    guard ["EUR", "USD"].contains(currency), context.accountCurrency == currency else {
        throw keytradeError("Die Abrechnungswährung \(currency) stimmt nicht mit dem gewählten Konto überein.")
    }
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: currency)
    guard security.currency == currency else {
        throw keytradeError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
        currency: currency, shares: decimalString(shares), securityID: security.id, units: units, note: note)
}

func keytradeUnit(_ type: String, _ amount: Decimal, _ currency: String) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: currency)
}

func keytradeDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func keytradeRate(_ value: String) throws -> Decimal {
    let locale = value.contains(",") ? "de" : "en"
    let rate = decimalValue(try importNumber(value, locale: locale, precision: 10))
    guard rate >= Decimal(string: "0.000001")!, rate <= 1_000_000 else {
        throw keytradeError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    return rate
}

func keytradeDate(_ date: String, time: String? = nil) throws -> String {
    let day = date.replacingOccurrences(of: "/", with: ".")
    return try importDate(day + (time.map { " " + $0 } ?? ""))
}

func keytradeMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().flatMap { index, line in regexMatches(line, pattern).map { (index, $0) } }
}

func keytradeField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = keytradeMatches(lines, pattern)
    guard matches.count == 1 else { throw keytradeError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

func keytradeOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = keytradeMatches(lines, pattern)
    guard matches.count <= 1 else { throw keytradeError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func keytradeError(_ reason: String) -> PortfolioIOError {
    .invalid("Keytrade Bank: " + reason)
}
