import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on SantanderConsumerBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let santanderDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let santanderMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
let santanderNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
private let santanderIssuer = #"(?m)^ *Santander Consumer Bank (?:AG · Santander-Platz|GmbH, Postfach)"#
private let santanderIBAN = #"^[ \t]*Ihre IBAN: *(DE(?: *[0-9]){20}) +BIC: *(?:SCFBDE3 *3|CCBADE31) .+ EUR[ \t]*$"#

func isSantanderConsumerBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(16_384)).replacingOccurrences(of: "\u{feff}", with: "")
    if regexFirst(head, santanderIssuer) != nil { return true }
    let compact = head.lowercased().filter { !$0.isWhitespace }
    return compact.contains("www.santander.de")
        && regexFirst(head, santanderIBAN, options: .anchorsMatchLines) != nil
}

func parseSantanderConsumerBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Santander Consumer Bank")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw santanderError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }
        let trades = lines.filter { $0 == "Wertpapier Abrechnung Kauf" }
        let yields = lines.filter { $0 == "Dividendengutschrift" || $0 == "Ausschüttung Investmentfonds" }
        let bestFlex = lines.filter { $0.hasPrefix("BestFlex Kontonummer: ") }
        let german = santanderMatches(lines, santanderIBAN)
        guard trades.count + yields.count + bestFlex.count + (german.isEmpty ? 0 : 1) == 1 else {
            throw santanderError("Die Belegart ist unbekannt oder mehrfach ausgewiesen.")
        }
        if !bestFlex.isEmpty {
            try parseSantanderBestFlex(lines, context: context, result: &result)
        } else if !german.isEmpty {
            let ibans = Set(german.map { $0.fields[1].filter { !$0.isWhitespace } })
            guard ibans.count == 1, german.count == lines.filter({ $0.hasPrefix("Ihre IBAN:") }).count else {
                throw santanderError("Die Kontodaten der Auszugsseiten sind widersprüchlich.")
            }
            try parseSantanderGermanStatement(lines, context: context, result: &result)
        } else {
            try parseSantanderSecurity(lines, trade: !trades.isEmpty, context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseSantanderSecurity(_ lines: [String], trade: Bool, context: ImportContext,
    result: inout ImportPreview) throws {
    let block = Array(lines.prefix { !$0.hasPrefix("Seite 2") })
    let holding = try santanderField(block,
        "^Stück (\(santanderNumber)) (.+?) +([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$", "Wertpapier")
    let shares = try santanderDecimal(holding.fields[1], precision: 8)
    guard shares > 0, block.indices.contains(holding.index + 1) else {
        throw santanderError("Stückzahl oder Wertpapierbezeichnung fehlen.")
    }
    let name = holding.fields[2] + " " + block[holding.index + 1]
    let net = try santanderField(block, "^Ausmachender Betrag (\(santanderMoney))([-+]) EUR$", "Nettobetrag").fields
    let amount = try santanderDecimal(net[1])
    guard amount > 0 else { throw santanderError("Der Nettobetrag muss positiv sein.") }
    var units = try santanderSecurityCosts(block)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let date: String
    let note: String
    let currency: String
    var exDate: String?
    if trade {
        let gross = try santanderDecimal(santanderField(block,
            "^Kurswert (\(santanderMoney))- EUR$", "Kurswert").fields[1])
        let price = try santanderDecimal(santanderField(block,
            "^Ausführungskurs (\(santanderNumber)) EUR .+$", "Ausführungskurs").fields[1], precision: 8)
        guard net[2] == "-", gross > 0, price > 0, rounded(shares * price) == gross,
            gross + charges == amount, units.allSatisfy({ $0.type == "FEE" })
        else { throw santanderError("Ausführungskurs, Kurswert, Kosten und Kontobelastung stimmen nicht überein.") }
        let time = try santanderField(block,
            "^Schlusstag/-Zeit (\(santanderDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2}) .+$", "Schlusstag").fields
        date = try importDate(time[1] + " " + time[2])
        _ = try importDate(santanderField(block,
            "^Den Gegenwert buchen wir mit Valuta (\(santanderDay)) zu Lasten des Kontos .+$", "Valuta").fields[1])
        let order = try santanderField(block, #"^(Auftragsnummer [A-Za-z0-9/.-]+)$"#, "Auftragsnummer").fields[1]
        let limit = try santanderOptional(block, #"^(Limit .+)$"#, "Limit")?[1]
        note = limit.map { order + " | " + $0 } ?? order
        currency = "EUR"
    } else {
        let quote = try santanderField(block,
            "^Zahlbarkeitstag \(santanderDay) (?:Dividende|Ausschüttung) pro (?:Stück|St\\.) (\(santanderNumber)) ([A-Z]{3})$",
            "Ausschüttung je Stück").fields
        let perShare = try santanderDecimal(quote[1], precision: 10)
        currency = quote[2]
        let gross = try santanderField(block,
            "^(?:Dividendengutschrift|Ausschüttung) (?:(\(santanderMoney)) ([A-Z]{3}) )?(\(santanderMoney))\\+ EUR$",
            "Bruttoausschüttung").fields
        let base = try santanderDecimal(gross[3])
        guard net[2] == "+", base > 0, perShare > 0, base - charges == amount else {
            throw santanderError("Ausschüttung, Abzüge und Gutschrift stimmen nicht überein.")
        }
        let rate = try santanderOptional(block,
            "^Devisenkurs EUR / ([A-Z]{3}) +(\(santanderNumber))$", "Devisenkurs")
        if let rate {
            guard currency != "EUR", rate[1] == currency, gross[2] == currency else {
                throw santanderError("Die Währung der Ausschüttung ist widersprüchlich.")
            }
            let foreign = try santanderDecimal(gross[1])
            let inverse = try santanderInverse(santanderDecimal(rate[2], precision: 10))
            guard foreign > 0, rounded(shares * perShare) == foreign, rounded(foreign * inverse) == base else {
                throw santanderError("Stückzahl, Bruttoausschüttung und Devisenkurs stimmen nicht überein.")
            }
            units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(base), currency: "EUR",
                forexAmount: decimalString(foreign), forexCurrency: currency, exchangeRate: decimalString(inverse)), at: 0)
        } else {
            guard currency == "EUR", gross[2].isEmpty, rounded(shares * perShare) == base else {
                throw santanderError("Bruttoausschüttung und Wertpapierwährung sind nicht abgestimmt.")
            }
        }
        date = try importDate(santanderField(block,
            "^Den Betrag buchen wir mit Wertstellung (\(santanderDay)) zu Gunsten des Kontos .+$", "Wertstellung").fields[1])
        let ex = try santanderOptional(block, "^Ex-Tag (\(santanderDay))(?: (.*))?$", "Ex-Tag")
        exDate = try ex.map { try importDate($0[1]) }
        let identifier = try santanderField(block, #"^(Abrechnungsnr\. [A-Za-z0-9]+)$"#, "Abrechnungsnummer").fields[1]
        let detail = ex.flatMap { regexFirst($0[2], #"^Art der Dividende (.+)$"#)?[1] }
        note = detail.map { identifier + " | " + $0 } ?? identifier
    }
    let security = try importSecurity(&result, context, name: name,
        isin: holding.fields[3], wkn: holding.fields[4], currency: currency)
    guard security.currency == currency || security.currency == "EUR" else {
        throw santanderError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    if security.currency == "EUR" { units.removeAll { $0.type == "GROSS_VALUE" } }
    try appendImportTransaction(&result, context, type: trade ? "BUY" : "DIVIDENDS", date: date,
        amount: decimalString(amount), currency: "EUR", shares: decimalString(shares), securityID: security.id,
        units: units, note: note)
    if let exDate { result.transactions[0].exDate = exDate }
}

private func santanderSecurityCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let labels = [
        ("Einbehaltene Quellensteuer", " .+", "TAX"),
        ("Kapitalertragsteuer", " .+", "TAX"),
        ("Solidaritätszuschlag", " .+", "TAX"),
        ("Kirchensteuer", " .+", "TAX"),
        ("Provision", "", "FEE"),
        ("Fremde Abwicklungsgebühr", " .+", "FEE"),
    ]
    if lines.contains(where: { $0.hasPrefix("Anrechenbare Quellensteuer ") }),
        !lines.contains(where: { $0.hasPrefix("Einbehaltene Quellensteuer ") }) {
        throw santanderError("Anrechenbare und einbehaltene Quellensteuer sind nicht eindeutig zugeordnet.")
    }
    return try labels.compactMap { label, middle, kind in
        let rows = lines.filter { $0.hasPrefix(label + " ") }
        guard !rows.isEmpty else { return nil }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + middle + " (\(santanderMoney))- EUR$"
        let cost = try santanderField(rows, pattern, label).fields[1]
        guard rows.count == 1 else { throw santanderError("\(label) erscheint mehrfach.") }
        return TransactionUnit(type: kind, amount: decimalString(try santanderDecimal(cost)), currency: "EUR")
    }
}

private func santanderInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw santanderError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

func santanderDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func santanderMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

func santanderField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = santanderMatches(lines, pattern)
    guard matches.count == 1 else { throw santanderError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func santanderOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = santanderMatches(lines, pattern)
    guard matches.count <= 1 else { throw santanderError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func santanderError(_ reason: String) -> PortfolioIOError {
    .invalid("Santander Consumer Bank: " + reason)
}
