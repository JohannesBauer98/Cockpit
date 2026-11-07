import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on GenoBrokerPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let genoIssuer = #"(?m)^ *GENO Broker GmbH Kundenservice · Postfach "#
private let genoDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let genoNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
private let genoMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let genoIdentifier = #"([A-Z]{2}[A-Z0-9]{9}[0-9]) \(([A-Z0-9]{6})\)"#
private let genoTradeTitle = #"^Wertpapier Abrechnung (Kauf|Verkauf)(?: aus Kapitalmaßnahme)?$"#
private let genoYieldTitle = #"^(?:Dividendengutschrift|Ausschüttung Investmentfonds)$"#

func isGenoBrokerDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, genoIssuer) != nil
}

func parseGenoBrokerPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "GENO Broker")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw genoError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }
        let trades = genoMatches(lines, genoTradeTitle)
        let yields = genoMatches(lines, genoYieldTitle)
        let fusion = lines.filter { $0 == "Fusion" }
        guard trades.count + yields.count + fusion.count == 1 else {
            throw genoError("Die Belegart ist unbekannt oder mehrfach ausgewiesen.")
        }
        guard fusion.isEmpty else {
            throw genoError("Die Fusion benötigt eine Kapitalmaßnahme mit Zuordnung beider Depotpositionen und Anschaffungsdaten.")
        }
        let primary = Array(lines.prefix { !$0.hasPrefix("Seite 2") })
        if let trade = trades.first {
            try parseGenoTrade(primary, buy: trade.fields[1] == "Kauf", context: context, result: &result)
        } else {
            try parseGenoYield(primary, context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct GenoPosition {
    let name: String
    let shares: Decimal
    let isin: String
    let wkn: String
}

private func genoPosition(_ lines: [String]) throws -> GenoPosition {
    let row = try genoField(lines, "^Stück (\(genoNumber)) (.+?)(?: \(genoIdentifier))?$", "Wertpapier")
    let shares = try genoDecimal(row.fields[1], precision: 8)
    guard shares > 0, lines.indices.contains(row.index + 1) else {
        throw genoError("Wertpapierbezeichnung oder Stückzahl fehlen.")
    }
    let continuation = lines[row.index + 1]
    let name = continuation.hasPrefix("Handels-/Ausführungsplatz ") ? row.fields[2] : row.fields[2] + " " + continuation
    if !row.fields[3].isEmpty {
        return GenoPosition(name: name, shares: shares, isin: row.fields[3], wkn: row.fields[4])
    }
    guard lines.indices.contains(row.index + 2),
        let identifier = regexFirst(lines[row.index + 2], "^\(genoIdentifier)$")
    else { throw genoError("Die Wertpapierkennung fehlt oder ist mehrdeutig.") }
    return GenoPosition(name: name, shares: shares, isin: identifier[1], wkn: identifier[2])
}

private func parseGenoTrade(_ lines: [String], buy: Bool, context: ImportContext, result: inout ImportPreview) throws {
    let direction = buy ? "Lasten" : "Gunsten"
    let posting = try genoField(lines, "^Den Gegenwert buchen wir mit Valuta (\(genoDay)) zu \(direction) des Kontos .+$", "Valuta")
    _ = try importDate(posting.fields[1])
    let position = try genoPosition(lines)
    let time = try genoField(lines,
        "^Schlusstag/-Zeit (\(genoDay)) ([0-9]{2}:[0-9]{2})(?::([0-9]{2}))?(?: .*)?$", "Schlusstag und -zeit").fields
    // The original parser truncates execution times to minutes.
    let date = try importDate(time[1] + " " + time[2])
    if !time[3].isEmpty { _ = try importDate(time[1] + " " + time[2] + ":" + time[3]) }
    let price = try genoField(lines,
        "^(?:Ausführungskurs|Abrech\\.-Preis) (\(genoNumber)) ([A-Z]{3})(?: .*)?$", "Ausführungskurs").fields
    let currency = price[2]
    let perShare = try genoDecimal(price[1], precision: 8)
    let gross = try genoField(lines, "^Kurswert (\(genoMoney))(-?) *EUR$", "Kurswert").fields
    let grossAmount = try genoDecimal(gross[1])
    let cash = try genoField(lines, "^Ausmachender Betrag (\(genoMoney))(-?) *EUR$", "Kontobetrag").fields
    let amount = try genoDecimal(cash[1])
    var units = try genoCosts(lines)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard amount > 0, grossAmount > 0, perShare > 0, cash[2] == (buy ? "-" : ""), gross[2] == cash[2],
        grossAmount + (buy ? charges : -charges) == amount
    else { throw genoError("Kurswert, Kosten und Kontobetrag stimmen nicht überein.") }
    let forex = try genoOptional(lines,
        "^Devisenkurs \\(EUR/([A-Z]{3})\\) (\(genoNumber)) vom (\(genoDay))$", "Devisenkurs")
    if let forex {
        let quote = try genoDecimal(forex[2], precision: 10)
        let rate = try genoInverse(quote)
        let foreign = rounded(position.shares * perShare)
        guard buy, currency != "EUR", forex[1] == currency, rounded(foreign * rate) == grossAmount,
            rounded(grossAmount * quote) == foreign
        else { throw genoError("Ausführungskurs und Fremdwährungsbruttowert stimmen nicht überein.") }
        units.insert(genoGross(grossAmount, foreign: foreign, currency: currency, rate: rate), at: 0)
    } else {
        guard currency == "EUR", rounded(position.shares * perShare) == grossAmount else {
            throw genoError("Ausführungskurs und Kurswert stimmen nicht überein.")
        }
    }
    let inlineOrder = try genoOptional(lines, #"^Auftragsnummer ([0-9]+/[0-9.]+)$"#, "Auftragsnummer")
    let splitOrder = lines.firstIndex(of: "Auftragsnummer")
    var order = inlineOrder.map { "Auftragsnummer: " + $0[1] }
    if let splitOrder {
        guard inlineOrder == nil else { throw genoError("Die Auftragsnummer ist mehrdeutig.") }
        order = lines.dropFirst(splitOrder + 1).first.flatMap {
            regexFirst($0, #"^[^/]+ ([0-9]+/[0-9.]+) .*Datum.*$"#).map { "Auftragsnummer: " + $0[1] }
        }
    }
    let limit = try genoOptional(lines, #"^(Limit .+)$"#, "Limit")?[1]
    let notes = [order, limit].compactMap { $0 }
    try genoAppend(&result, context, position: position, currency: currency, type: buy ? "BUY" : "SELL", date: date,
        amount: amount, units: units, note: notes.isEmpty ? nil : notes.joined(separator: " | "))
}

private func parseGenoYield(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let position = try genoPosition(lines)
    let quote = try genoField(lines,
        "^(?:Zahlbarkeitstag \(genoDay) )?(?:Dividende pro Stück|Ausschüttung pro St\\.) (\(genoNumber)) ([A-Z]{3})$",
        "Ausschüttung je Stück").fields
    let currency = quote[2]
    let perShare = try genoDecimal(quote[1], precision: 10)
    let cash = try genoField(lines, "^Ausmachender Betrag (\(genoMoney))\\+ EUR$", "Kontobetrag").fields
    let amount = try genoDecimal(cash[1])
    let gross = try genoField(lines,
        "^(?:Dividendengutschrift|Ausschüttung) (?:(\(genoMoney)) ([A-Z]{3}) )?(\(genoMoney))\\+ EUR$",
        "Bruttoausschüttung").fields
    let grossAmount = try genoDecimal(gross[3])
    var units = try genoCosts(lines)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard amount > 0, grossAmount > 0, perShare > 0, grossAmount - charges == amount else {
        throw genoError("Bruttoausschüttung, bezahlte Steuern und Kontogutschrift stimmen nicht überein.")
    }
    let rate = try genoOptional(lines, "^Devisenkurs EUR / ([A-Z]{3}) (\(genoNumber))$", "Devisenkurs")
    if let rate {
        guard currency != "EUR", rate[1] == currency, gross[2] == currency else {
            throw genoError("Die Währung der Ausschüttung ist widersprüchlich.")
        }
        let foreign = try genoDecimal(gross[1])
        let inverse = try genoInverse(genoDecimal(rate[2], precision: 10))
        guard rounded(position.shares * perShare) == foreign, rounded(foreign * inverse) == grossAmount else {
            throw genoError("Stückzahl, Bruttoausschüttung und Devisenkurs stimmen nicht überein.")
        }
        units.insert(genoGross(grossAmount, foreign: foreign, currency: currency, rate: inverse), at: 0)
    } else {
        guard currency == "EUR", gross[2].isEmpty, rounded(position.shares * perShare) == grossAmount else {
            throw genoError("Bruttoausschüttung und Wertpapierwährung sind nicht abgestimmt.")
        }
    }
    let date = try importDate(genoField(lines,
        "^Den Betrag buchen wir mit Wertstellung (\(genoDay)) zu Gunsten des Kontos .+$", "Wertstellung").fields[1])
    let exDate = try genoOptional(lines, "^Ex-Tag (\(genoDay))(?: .*)?$", "Ex-Tag").map { try importDate($0[1]) }
    let reference = try genoField(lines, #"^Abrechnungsnr\. ([0-9]+)$"#, "Abrechnungsnummer").fields[1]
    try genoAppend(&result, context, position: position, currency: currency, type: "DIVIDENDS",
        date: date, amount: amount, units: units, note: "Abrechnungsnr.: " + reference, exDate: exDate)
}

private func genoCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let withheld = lines.contains { $0.hasPrefix("Einbehaltene Quellensteuer ") }
    if !withheld, lines.contains(where: { $0.hasPrefix("Anrechenbare Quellensteuer ") }) {
        throw genoError("Eine anrechenbare Quellensteuer ohne belegten Steuerabzug ist mehrdeutig.")
    }
    if lines.contains("Verrechnete anrechenbare ausländische Quellensteuer"), !withheld {
        let basis = try genoDecimal(genoField(lines,
            "^Berechnungsgrundlage für die Kapitalertragsteuer (\(genoMoney)) EUR$", "Bemessungsgrundlage").fields[1])
        guard basis == 0 else {
            throw genoError("Die Quellensteueranrechnung verändert die Bemessungsgrundlage. Der Beleg weist keinen dazugehörigen Steuerabzug aus.")
        }
    }
    let labels = [
        ("Einbehaltene Quellensteuer", " .+", "TAX"),
        ("Kapitalertragsteuer", " .+", "TAX"),
        ("Solidaritätszuschlag", " .+", "TAX"),
        ("Kirchensteuer", " .+", "TAX"),
        ("Provision", "(?: .+)?", "FEE"),
        ("Transaktionsentgelt Börse", "", "FEE"),
        ("Handelsentgelt", "", "FEE"),
        ("Übertragungs-/Liefergebühr", "", "FEE"),
        ("Fremde Spesen", "", "FEE"),
        ("Eigene Spesen", "", "FEE"),
        ("Fremde Auslagen", "", "FEE"),
    ]
    return try labels.compactMap { label, middle, kind in
        let rows = lines.filter { $0.hasPrefix(label + " ") }
        guard !rows.isEmpty else { return nil }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + middle + " (\(genoMoney))- *EUR$"
        let amount = try genoDecimal(genoField(rows, pattern, label).fields[1])
        guard rows.count == 1 else { throw genoError("\(label) ist mehrfach ausgewiesen.") }
        return TransactionUnit(type: kind, amount: decimalString(amount), currency: "EUR")
    }
}

private func genoAppend(_ result: inout ImportPreview, _ context: ImportContext, position: GenoPosition, currency: String,
    type: String, date: String, amount: Decimal, units: [TransactionUnit], note: String?, exDate: String? = nil) throws {
    let security = try importSecurity(&result, context, name: position.name, isin: position.isin, wkn: position.wkn, currency: currency)
    guard security.currency == currency || security.currency == "EUR" else {
        throw genoError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    let applied = security.currency == "EUR" ? units.filter { $0.type != "GROSS_VALUE" } : units
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
        currency: "EUR", shares: decimalString(position.shares), securityID: security.id, units: applied, note: note)
    if let exDate { result.transactions[0].exDate = exDate }
}

private func genoGross(_ amount: Decimal, foreign: Decimal, currency: String, rate: Decimal) -> TransactionUnit {
    TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: "EUR",
        forexAmount: decimalString(foreign), forexCurrency: currency, exchangeRate: decimalString(rate))
}

private func genoInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw genoError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

private func genoDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func genoMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

private func genoField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = genoMatches(lines, pattern)
    guard matches.count == 1 else { throw genoError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func genoOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = genoMatches(lines, pattern)
    guard matches.count <= 1 else { throw genoError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

private func genoError(_ reason: String) -> PortfolioIOError {
    .invalid("GENO Broker: " + reason)
}
