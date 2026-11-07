import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on NIBCBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let nibcIssuer = #"^[\t ]*NIBC Direct Depotservice · Postfach 41 07 40 · 76207 Karlsruhe(?:[\t ]|$)"#
private let nibcTradeTitle = #"^Wertpapier Abrechnung (Kauf|Verkauf)(?:\s.*)?$"#
private let nibcDividendTitle = #"^(?:Dividendengutschrift|Ausschüttung Investmentfonds|Ertragsgutschrift(?: .+)?)$"#
private let nibcDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let nibcMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#

func isNIBCBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(4_096)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, nibcIssuer, options: .anchorsMatchLines) != nil
}

func parseNIBCBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "NIBC Bank N.V.")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }),
            lines.filter({ regexFirst($0, nibcIssuer) != nil }).count == 1
        else {
            throw nibcError("Absender oder Beleggrenze ist nicht eindeutig.")
        }
        let protected = [
            "Steuerliche Ausgleichrechnung", "Einbehaltene Quellensteuer",
            "Anrechenbare Quellensteuer", "abgeführte Kapitalertragsteuer", "abgeführte Kirchensteuer",
        ]
        guard !lines.contains(where: { line in protected.contains { line.hasPrefix($0) } }) else {
            throw nibcError("Steuerausgleich oder Quellensteuer benötigt eine gesonderte Zuordnung.")
        }
        let trades = lines.compactMap { regexFirst($0, nibcTradeTitle) }
        let dividends = lines.filter { regexFirst($0, nibcDividendTitle) != nil }
        guard trades.count + dividends.count == 1 else {
            throw nibcError("Genau eine Wertpapierabrechnung oder Ausschüttung wird erwartet.")
        }
        let positionPattern = #"^Stück ([0-9.,]+) (.+?) +([A-Z]{2}[A-Z0-9]{9}[0-9]) \(([A-Z0-9]{6})\)$"#
        let position = try nibcField(lines, positionPattern, "Wertpapier")
        let shares = try importNumber(position.fields[1], locale: "de", precision: 8)
        guard decimalValue(shares) > 0 else { throw nibcError("Die Stückzahl muss positiv sein.") }
        var name = position.fields[2]
        if let next = lines.dropFirst(position.index + 1).first,
            !next.hasPrefix("Handels-/Ausf"), !next.hasPrefix("Zahlbarkeitstag")
        {
            name += " " + next
        }
        let netPattern = "^Ausmachender Betrag (\(nibcMoney))([-+]?) ([A-Z]{3})$"
        let net = try nibcField(lines, netPattern, "Nettobetrag").fields
        let netAmount = try nibcDecimal(net[1])
        guard netAmount > 0, net[3] == "EUR" else {
            throw nibcError("Geprüft sind positive Buchungsbeträge auf einem EUR-Konto.")
        }
        let costs = try nibcCosts(lines)
        let charges = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }

        if let trade = trades.first {
            let buy = trade[1] == "Kauf"
            let grossPattern = "^Kurswert (\(nibcMoney))([-+]?) EUR$"
            let gross = try nibcField(lines, grossPattern, "Kurswert").fields
            let grossAmount = try nibcDecimal(gross[1])
            guard (buy ? net[2] != "+" : net[2] != "-"),
                (buy ? gross[2] != "+" : gross[2] != "-"),
                grossAmount > 0, grossAmount + (buy ? charges : -charges) == netAmount,
                !lines.contains(where: { $0.hasPrefix("Devisenkurs ") })
            else {
                throw nibcError("Kurswert, Kosten und Kontobetrag stimmen nicht überein.")
            }
            let time = try nibcField(
                lines, "^Schlusstag/-Zeit (\(nibcDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: .*)?$", "Schlusstag und Zeit")
            let date = try importDate(time.fields[1] + " " + time.fields[2])
            let notes = lines.filter { $0.hasPrefix("Limit ") || $0.hasPrefix("Stoplimit ") }
            guard notes.count <= 1 else { throw nibcError("Die Limitangabe ist mehrdeutig.") }
            let security = try importSecurity(
                &result, context, name: name, isin: position.fields[3], wkn: position.fields[4], currency: "EUR")
            guard security.currency == "EUR" else {
                throw nibcError("Die Wertpapierwährung passt nicht zum EUR-Handel ohne Umrechnung.")
            }
            try appendImportTransaction(
                &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(netAmount),
                currency: "EUR", shares: shares, securityID: security.id, units: costs, note: notes.first)
        } else {
            let currencyPattern = #"^.*(?:Dividende pro Stück|Ertrag pro Stück|Ausschüttung pro St\.) [0-9.,]+ ([A-Z]{3})$"#
            let declared = try nibcField(lines, currencyPattern, "Ausschüttungswährung").fields[1]
            let grossPattern = "^(?:Dividendengutschrift|Ausschüttung) (\(nibcMoney)) ([A-Z]{3}) (\(nibcMoney))\\+ EUR$"
            let gross = try nibcField(lines, grossPattern, "Bruttoausschüttung").fields
            let quotedRate = try nibcField(lines, #"^Devisenkurs EUR / ([A-Z]{3}) +([0-9.,]+)$"#, "Devisenkurs").fields
            let rate = decimalValue(try importNumber(quotedRate[2], locale: "de", precision: 10))
            let foreignAmount = try nibcDecimal(gross[1])
            let grossAmount = try nibcDecimal(gross[3])
            guard declared == "USD", declared == gross[2], declared == quotedRate[1],
                rate >= Decimal(string: "0.000001")!, rate <= 1_000_000,
                net[2] == "+", foreignAmount > 0, grossAmount > 0,
                rounded(foreignAmount / rate) == grossAmount, grossAmount - charges == netAmount
            else {
                throw nibcError("Devisenkurs, Brutto, Kosten und Gutschrift stimmen nicht überein.")
            }
            let posting = try nibcField(
                lines, "^Den Betrag buchen wir mit Wertstellung (\(nibcDay)) zu Gunsten .+$", "Wertstellung")
            let date = try importDate(posting.fields[1])
            let exRows = lines.filter { $0.hasPrefix("Ex-Tag ") }
            guard exRows.count <= 1 else { throw nibcError("Das Ex-Datum ist mehrdeutig.") }
            let exDate = try exRows.first.map { line in
                try importDate(nibcField([line], "^Ex-Tag (\(nibcDay))(?: .*)?$", "Ex-Datum").fields[1])
            }
            let security = try importSecurity(
                &result, context, name: name, isin: position.fields[3], wkn: position.fields[4], currency: declared)
            guard [declared, "EUR"].contains(security.currency) else {
                throw nibcError("Die vorhandene Wertpapierwährung passt nicht zur Ausschüttung.")
            }
            var units = costs
            if security.currency != "EUR" {
                let inverse = 1 / rate
                let down = rounded(inverse, scale: 10, mode: .down)
                let half = Decimal(string: "0.00000000005")!
                let effective = inverse - down > half ? down + half * 2 : down
                units.insert(TransactionUnit(
                    type: "GROSS_VALUE", amount: decimalString(grossAmount), currency: "EUR",
                    forexAmount: decimalString(foreignAmount), forexCurrency: declared,
                    exchangeRate: decimalString(effective)), at: 0)
            }
            try appendImportTransaction(
                &result, context, type: "DIVIDENDS", date: date, amount: decimalString(netAmount),
                currency: "EUR", shares: shares, securityID: security.id, units: units)
            result.transactions[0].exDate = exDate
        }
    } catch {
        result.transactions = []
        result.securities = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func nibcCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let amount = "(\(nibcMoney))- EUR$"
    let percent = #"[0-9.,]+ *% .+ "#
    let rules: [(String, String, String)] = [
        ("Finanztransaktionssteuer", "", "TAX"),
        ("Kapitalertragsteuer", percent, "TAX"),
        ("Solidaritätszuschlag", percent, "TAX"),
        ("Kirchensteuer", percent, "TAX"),
        ("Provision", "(?:[0-9.,]+ % .+ )?", "FEE"),
        ("Transaktionsentgelt Börse", "", "FEE"),
        ("Übertragungs-/Liefergebühr", "", "FEE"),
    ]
    var units: [TransactionUnit] = []
    for (label, middle, type) in rules {
        let candidates = lines.filter { $0 == label || $0.hasPrefix(label + " ") }
        guard candidates.count <= 1 else { throw nibcError("\(label) ist mehrfach vorhanden.") }
        guard let line = candidates.first else { continue }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + " " + middle + amount
        let fields = try nibcField([line], pattern, label).fields
        units.append(TransactionUnit(type: type, amount: decimalString(try nibcDecimal(fields[1])), currency: "EUR"))
    }
    return units
}

private func nibcField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count == 1 else { throw nibcError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func nibcDecimal(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func nibcError(_ message: String) -> PortfolioIOError {
    .invalid("NIBC Direct: " + message)
}
