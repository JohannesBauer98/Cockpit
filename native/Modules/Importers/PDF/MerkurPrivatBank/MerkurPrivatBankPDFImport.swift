import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on MerkurPrivatBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let merkurIssuer = #"(?m)^ *(?:(?:Am Marktplatz 10|Merkurstraße 2) · 97762 Hammelburg\b|MERKUR PRIVATBANK KGaA *$)"#
private let merkurDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let merkurNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
private let merkurMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let merkurTrade = #"^Wertpapier Abrechnung (Kauf|Verkauf)$"#
private let merkurYield = #"^(Ertragsgutschrift nach § 27 KStG|Ausschüttung Investmentfonds|Dividendengutschrift|Vorabpauschale Investmentfonds)$"#

func isMerkurPrivatBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, merkurIssuer) != nil
}

func parseMerkurPrivatBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Merkur Privatbank")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw merkurError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }
        let trades = merkurMatches(lines, merkurTrade)
        let yields = merkurMatches(lines, merkurYield)
        let statements = lines.filter { $0.hasPrefix("Kontoauszug Nr. ") }
        guard trades.count + yields.count + statements.count == 1 else {
            throw merkurError("Die Belegart ist unbekannt oder mehrfach ausgewiesen.")
        }
        if !statements.isEmpty {
            try parseMerkurStatement(lines, context: context, result: &result)
        } else {
            let block = Array(lines.prefix { !$0.hasPrefix("Seite 2") })
            try parseMerkurSecurity(block, trade: trades.first?.fields[1], advanceTax: yields.first?.fields[1] == "Vorabpauschale Investmentfonds",
                context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseMerkurSecurity(_ lines: [String], trade: String?, advanceTax: Bool, context: ImportContext,
    result: inout ImportPreview) throws {
    let position = try merkurField(lines,
        "^Stück (\(merkurNumber)) (.+?) ([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$", "Wertpapier")
    let shares = try merkurDecimal(position.fields[1], precision: 8)
    guard shares > 0, lines.indices.contains(position.index + 1) else {
        throw merkurError("Wertpapierbezeichnung oder Stückzahl fehlen.")
    }
    let name = position.fields[2] + " " + lines[position.index + 1]
    let net = try merkurField(lines, "^Ausmachender Betrag (\(merkurMoney))([-+]?) EUR$", "Kontobetrag").fields
    let amount = try merkurDecimal(net[1])
    var units = try merkurCosts(lines)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let type: String
    let date: String
    let currency: String
    let note: String
    var exDate: String?
    guard amount > 0 else { throw merkurError("Der Kontobetrag muss positiv sein.") }
    if let trade {
        let buy = trade == "Kauf"
        type = buy ? "BUY" : "SELL"
        let price = try merkurDecimal(merkurField(lines,
            "^Ausführungskurs (\(merkurNumber)) EUR .+$", "Ausführungskurs").fields[1], precision: 8)
        let gross = try merkurField(lines, "^Kurswert (\(merkurMoney))(-?) EUR$", "Kurswert").fields
        let grossAmount = try merkurDecimal(gross[1])
        guard price > 0, grossAmount > 0, rounded(shares * price) == grossAmount,
            net[2] == (buy ? "-" : ""), gross[2] == net[2], grossAmount + (buy ? charges : -charges) == amount
        else { throw merkurError("Kurswert, Kosten und Kontobetrag stimmen nicht überein.") }
        let time = try merkurField(lines,
            "^Schlusstag/-Zeit (\(merkurDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2}) .+$", "Schlusstag und -zeit").fields
        date = try importDate(time[1] + " " + time[2])
        let direction = buy ? "Lasten" : "Gunsten"
        _ = try importDate(merkurField(lines,
            "^Den Gegenwert buchen wir mit Valuta (\(merkurDay)) zu \(direction) des Kontos .+$", "Valuta").fields[1])
        note = try merkurField(lines, #"^(Auftragsnummer [A-Za-z0-9/.-]+)$"#, "Auftragsnummer").fields[1]
        currency = "EUR"
    } else {
        type = advanceTax ? "TAXES" : "DIVIDENDS"
        let direction = advanceTax ? "Lasten" : "Gunsten"
        let value = try importDate(merkurField(lines,
            "^Den Betrag buchen wir mit Wertstellung (\(merkurDay)) zu \(direction) des Kontos .+$",
            "Wertstellung").fields[1])
        let yieldLabel = advanceTax ? "Vorabpauschale pro St\\." : "(?:Ertrag|Ausschüttung|Dividende) pro (?:Stück|St\\.)"
        let quote = try merkurField(lines,
            "^Zahlbarkeitstag (\(merkurDay)) \(yieldLabel) (\(merkurNumber)) ([A-Z]{3})$",
            "Zahlbarkeitstag und Ertrag je Stück").fields
        currency = quote[3]
        date = advanceTax ? value : try importDate(quote[1])
        note = try merkurField(lines, #"^(Abrechnungsnr\. [A-Za-z0-9]+)$"#, "Abrechnungsnummer").fields[1]
        if advanceTax {
            guard currency == "EUR", net[2] == "-", !units.isEmpty,
                units.allSatisfy({ $0.type == "TAX" }), amount == charges else {
                throw merkurError("Die ausgewiesenen Steuern stimmen nicht mit der Vorabpauschale überein.")
            }
            units = []
        } else {
            let price = try merkurDecimal(quote[2], precision: 10)
            let gross = try merkurField(lines,
                "^(?:Dividendengutschrift(?: nach § 27 KStG)?|Ausschüttung) (?:(\(merkurMoney)) ([A-Z]{3}) )?(\(merkurMoney))\\+ EUR$",
                "Bruttoausschüttung").fields
            let grossAmount = try merkurDecimal(gross[3])
            guard price > 0, grossAmount > 0, net[2] == "+", grossAmount - charges == amount else {
                throw merkurError("Bruttoausschüttung, Steuern und Kontogutschrift stimmen nicht überein.")
            }
            let forex = try merkurOptional(lines,
                "^Devisenkurs EUR / ([A-Z]{3}) (\(merkurNumber))$", "Devisenkurs")
            if let forex {
                guard currency != "EUR", currency == forex[1], currency == gross[2] else {
                    throw merkurError("Die Währungsangaben der Ausschüttung sind widersprüchlich.")
                }
                let foreign = try merkurDecimal(gross[1])
                let rate = try merkurInverse(merkurDecimal(forex[2], precision: 10))
                guard foreign > 0, rounded(shares * price) == foreign, rounded(foreign * rate) == grossAmount else {
                    throw merkurError("Stückzahl, Bruttoausschüttung und Devisenkurs stimmen nicht überein.")
                }
                units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(grossAmount), currency: "EUR",
                    forexAmount: decimalString(foreign), forexCurrency: currency, exchangeRate: decimalString(rate)), at: 0)
            } else {
                guard currency == "EUR", gross[2].isEmpty, rounded(shares * price) == grossAmount else {
                    throw merkurError("Ausschüttung je Stück und Bruttoertrag stimmen nicht überein.")
                }
            }
            exDate = try merkurOptional(lines, "^Ex-Tag (\(merkurDay))(?: .*)?$", "Ex-Tag").map { try importDate($0[1]) }
        }
    }
    let security = try importSecurity(&result, context, name: name,
        isin: position.fields[3], wkn: position.fields[4], currency: currency)
    guard security.currency == currency || security.currency == "EUR" else {
        throw merkurError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    if security.currency == "EUR" { units.removeAll { $0.type == "GROSS_VALUE" } }
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
        currency: "EUR", shares: decimalString(shares), securityID: security.id, units: units, note: note)
    if let exDate { result.transactions[0].exDate = exDate }
}

private func merkurCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let labels = [
        ("Provision", "", "FEE"), ("Übertragungs-/Liefergebühr", "", "FEE"),
        ("Kapitalertragsteuer", " .+", "TAX"), ("Solidaritätszuschlag", " .+", "TAX"),
        ("Einbehaltene Quellensteuer", " .+", "TAX"),
    ]
    if lines.contains(where: { $0.hasPrefix("Anrechenbare Quellensteuer ") }),
        !lines.contains(where: { $0.hasPrefix("Einbehaltene Quellensteuer ") }) {
        throw merkurError("Die anrechenbare Quellensteuer ist keinem belegten Steuerabzug zugeordnet.")
    }
    return try labels.compactMap { label, middle, kind in
        let rows = lines.filter { $0.hasPrefix(label + " ") }
        guard !rows.isEmpty else { return nil }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + middle + " (\(merkurMoney))- EUR$"
        let amount = try merkurDecimal(merkurField(rows, pattern, label).fields[1])
        guard rows.count == 1 else { throw merkurError("\(label) erscheint mehrfach.") }
        return TransactionUnit(type: kind, amount: decimalString(amount), currency: "EUR")
    }
}

private func parseMerkurStatement(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    _ = try merkurField(lines, #"^EUR-Konto Kontonummer [0-9]+$"#, "Kontonummer")
    let year = try merkurField(lines, #"^Kontoauszug Nr\. [0-9]{1,2}/([0-9]{4})$"#, "Auszugsjahr").fields[1]
    _ = try merkurField(lines, "^erstellt am \(merkurDay) [0-9]{2}:[0-9]{2} Blatt 1 von 1$", "Seitenzahl")
    let opening = try merkurField(lines, "^alter Kontostand (\(merkurMoney)) ([HS])$", "Alter Kontostand")
    let closing = try merkurField(lines,
        "^neuer Kontostand vom (\(merkurDay)) (\(merkurMoney)) ([HS])$", "Neuer Kontostand")
    let cutoff = try importDate(closing.fields[1])
    guard opening.index < closing.index, cutoff.hasPrefix(year) else {
        throw merkurError("Auszugsjahr und Salden sind nicht eindeutig abgegrenzt.")
    }
    let short = #"[0-9]{2}\.[0-9]{2}\."#
    let pattern = "^(\(short)) (\(short)) (.+?) PN:[0-9]+ (\(merkurMoney)) ([HS])$"
    var balance = try merkurDecimal(opening.fields[1]) * (opening.fields[2] == "H" ? 1 : -1)
    var count = 0
    for line in lines[(opening.index + 1)..<closing.index] {
        guard let row = regexFirst(line, pattern) else {
            if regexFirst(line, "^\(short) | PN:") != nil { throw merkurError("Eine Umsatzzeile ist nicht eindeutig lesbar.") }
            continue
        }
        let date = try importDate(row[1] + year)
        _ = try importDate(row[2] + year)
        let amount = try merkurDecimal(row[4])
        let credit = row[5] == "H"
        let label = row[3].uppercased()
        guard amount > 0, date <= cutoff else { throw merkurError("Buchungstag oder Betrag passen nicht zum Auszug.") }
        guard credit ? ["DAUERAUFTRAG", "GUTSCHRIFT", "NEUANLAGE"].contains(label) : label == "FESTGELDANLAGE" else {
            throw merkurError("Umsatzart oder Vorzeichen sind nicht belegt.")
        }
        balance += credit ? amount : -amount
        try appendImportTransaction(&result, context, type: credit ? "DEPOSIT" : "REMOVAL", date: date,
            amount: decimalString(amount), currency: "EUR", note: row[3].capitalized(with: Locale(identifier: "de_DE")))
        count += 1
    }
    let end = try merkurDecimal(closing.fields[2]) * (closing.fields[3] == "H" ? 1 : -1)
    guard count > 0, balance == end else {
        throw merkurError("Anfangssaldo, Umsätze und Endsaldo stimmen nicht überein.")
    }
}

private func merkurInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw merkurError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

private func merkurDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func merkurMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

private func merkurField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = merkurMatches(lines, pattern)
    guard matches.count == 1 else { throw merkurError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func merkurOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = merkurMatches(lines, pattern)
    guard matches.count <= 1 else { throw merkurError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

private func merkurError(_ reason: String) -> PortfolioIOError {
    .invalid("Merkur Privatbank: " + reason)
}
