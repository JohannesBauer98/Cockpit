import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on OpenBankSAPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let openBankTitle = #"^[\t ]*TRANSAKTIONSABRECHNUNG[\t ]*$"#
private let openBankIssuer =
    #"^[\t ]*VERTRIEBSGESELLSCH\.[\t ]*:[\t ]*OPEN BANK,? S\.A\.(?:[\t ]|$)"#
private let openBankMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)?,[0-9]{2}"#

func isOpenBankDocument(_ raw: String) -> Bool {
    regexFirst(raw, openBankTitle, options: .anchorsMatchLines) != nil
        && regexFirst(raw, openBankIssuer, options: .anchorsMatchLines) != nil
}

func parseOpenBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Open Bank S.A.")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw openBankError("Eine ausgelesene Belegzeile ist zu lang.")
        }
        let text = lines.joined(separator: "\n")
        _ = try openBankField(text, openBankTitle, "Belegtitel")
        _ = try openBankField(text, openBankIssuer, "Vertriebsgesellschaft")
        let kind = try openBankField(
            text, #"^TRANSAKTION[\t ]+(ZEICHNUNG|RÜCKERSTATTUNG|MAXIMAL VERFÜGBARE ERSTATTUNG)$"#,
            "Transaktionsart")[1]
        let type = kind == "ZEICHNUNG" ? "BUY" : "SELL"

        let quotedCurrency = try openBankField(
            text, "^\(openBankSpaced("ANGEGEBEN"))[\\t ]+\(openBankSpaced("IN"))[\\t ]*:[\\t ]+([A-Z]{3})$",
            "Wertpapierwährung")[1]
        let position = try openBankField(
            text, "^\(openBankSpaced("DATUM"))[\\t ]*:[\\t ]+([0-9]{2})-([0-9]{2})-([0-9]{4})[\\t ]+"
                + "(.+?)[\\t ]+\(openBankSpaced("WECHSELKURS"))[\\t ]*:[\\t ]+([0-9]+(?:,[0-9]+)?)$",
            "Wertpapier und Wechselkurs")
        let issueDate = try importDate("\(position[3])-\(position[2])-\(position[1])")
        let rate = try openBankDecimal(position[5], precision: 10)
        let isin = try openBankField(
            text, "^\(openBankSpaced("ISIN"))[\\t ]*:[\\t ]+([A-Z]{2}[A-Z0-9]{9}[0-9])$", "ISIN")[1]
        let shares = try openBankDecimal(openBankField(
            text, #"^BETEILIGUNGEN[\t ]+([0-9.,]+)$"#, "Stückzahl")[1], precision: 8)
        let date = try importDate(openBankField(
            text, #"^DATUM NETTOINVENTARWERT[\t ]+([0-9]{2}\.[0-9]{2}\.[0-9]{4})$"#, "Bewertungsdatum")[1])
        let nav = try openBankField(
            text, #"^NETTOINVENTARWERT[\t ]+([0-9.,]+)[\t ]+([A-Z]{3})$"#, "Nettoinventarwert")
        let gross = try openBankField(
            text, "^BETRAG[\\t ]+(\(openBankMoney))[\\t ]+([A-Z]{3})$", "Betrag")
        let net = try openBankField(
            text, "^NETTOBETRAG[\\t ]+(\(openBankMoney))[\\t ]+([A-Z]{3})$", "Nettobetrag")
        let amount = try openBankDecimal(net[1], precision: 2)
        guard [quotedCurrency, nav[2], gross[2], net[2]].allSatisfy({ $0 == "EUR" }), rate == 1 else {
            throw openBankError("Geprüft sind nur EUR-Abrechnungen ohne Währungsumrechnung.")
        }
        guard amount > 0, shares > 0, date <= issueDate,
            try openBankDecimal(nav[1], precision: 8) > 0,
            try openBankDecimal(gross[1], precision: 2) == amount
        else {
            throw openBankError("Stückzahl, Bewertungsdatum oder Buchungsbetrag widersprechen dem Beleg.")
        }
        try validateOpenBankCosts(lines)

        let referenceRows = lines.filter { $0.hasSuffix("PERSÖNLICHES KONTO") }
        var note: String?
        if !referenceRows.isEmpty {
            let referencePattern = "^\(openBankSpaced("TRANSAKTIONSNUMMER"))[\\t ]*:[\\t ]+"
                + "([0-9][0-9\\t ]*)[\\t ]+PERSÖNLICHES KONTO$"
            let reference = try openBankField(referenceRows.joined(separator: "\n"), referencePattern, "Transaktionsnummer")
            guard referenceRows.count == 1 else {
                throw openBankError("Mehrere Zeilen zur Transaktionsnummer.")
            }
            note = "Transaktion-Nr.: " + reference[1].filter { !$0.isWhitespace }
        }
        let security = try importSecurity(&result, context, name: position[4], isin: isin, currency: "EUR")
        guard security.currency == "EUR" else {
            throw openBankError("Die vorhandene Wertpapierwährung widerspricht dem Beleg.")
        }
        // The original uses the stated settlement amount. Shares × NAV is not authoritative.
        try appendImportTransaction(
            &result, context, type: type, date: date, amount: decimalString(amount),
            currency: "EUR", shares: decimalString(shares), securityID: security.id, note: note)
    } catch {
        result.transactions = []
        result.securities = []
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func validateOpenBankCosts(_ lines: [String]) throws {
    let labels = ["EINBEHALT", "GESAMTKOSTEN", "GESAMTANREIZE"]
    for label in labels {
        let candidates = lines.filter { $0 == label || $0.hasPrefix(label + " ") || $0.hasPrefix(label + "\t") }
        guard candidates.count <= 1 else { throw openBankError("Mehrere Zeilen für \(label).") }
        guard let line = candidates.first else { continue }
        guard let match = regexFirst(line, "^\(label)[\\t ]+(?:(\(openBankMoney))[\\t ]+)?EUR$"),
            match[1].isEmpty || (try? openBankDecimal(match[1], precision: 2)) == 0
        else {
            throw openBankError("Nicht belegte Beträge oder Währung für \(label).")
        }
    }
}

private func openBankSpaced(_ word: String) -> String {
    word.map(String.init).joined(separator: "[\\t ]*")
}

private func openBankField(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let fields = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard fields.count == 1 else { throw openBankError("\(label) fehlt oder ist mehrdeutig.") }
    return fields[0]
}

private func openBankDecimal(_ value: String, precision: Int) throws -> Decimal {
    let normalized = value.hasPrefix(",") ? "0" + value : value
    return decimalValue(try importNumber(normalized, locale: "de", precision: precision))
}

private func openBankError(_ message: String) -> PortfolioIOError {
    .invalid("Open Bank: " + message)
}
