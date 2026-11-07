import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on SchelhammerCapitalBankAG in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let schelhammerIssuer = #"(?m)^ *Schelhammer Capital Bank AG, *\r?$"#
private let schelhammerDay = #"[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}"#
private let schelhammerInteger = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)"#
private let schelhammerNumber = schelhammerInteger + #"(?:,[0-9]+)?"#
private let schelhammerMoney = schelhammerInteger + #",[0-9]{2}"#

func isSchelhammerCapitalBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192)).replacingOccurrences(of: "\u{feff}", with: "")
        .replacingOccurrences(of: "\u{00a0}", with: " ")
    return regexFirst(head, schelhammerIssuer) != nil
}

func parseSchelhammerCapitalBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Schelhammer Capital Bank")
    do {
        guard context.accountCurrency == "EUR" else {
            throw schelhammerError("Für die Abrechnung wird ein EUR-Konto benötigt.")
        }
        let lines = raw.replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }),
            lines.filter({ $0.hasPrefix("Geschäftsart:") }).count == 1,
            let issuer = lines.firstIndex(of: "Schelhammer Capital Bank AG,"),
            let kind = lines.firstIndex(where: { $0.hasPrefix("Geschäftsart:") }), issuer < kind
        else { throw schelhammerError("Die Geschäftsart fehlt oder ist mehrdeutig.") }
        let titles = lines[(issuer + 1)..<kind].filter { $0.hasPrefix("Abrechnung ") }
        guard titles.count == 1 else { throw schelhammerError("Die Abrechnungsart fehlt oder ist mehrdeutig.") }
        let title = titles[0]
        let type: String
        let sharesLabel: String
        switch (title, lines[kind]) {
        case ("Abrechnung Handel", "Geschäftsart: Kauf"), ("Abrechnung Dauerauftrag", "Geschäftsart: Ausgabe Fonds aus Dauerauftrag"):
            type = "BUY"
            sharesLabel = "Zugang: "
        case ("Abrechnung Handel", "Geschäftsart: Verkauf"):
            type = "SELL"
            sharesLabel = "Abgang: "
        case ("Abrechnung Ereignis", "Geschäftsart: Ertrag"):
            type = "DIVIDENDS"
            sharesLabel = ""
        default:
            throw schelhammerError("Diese Geschäftsart ist nicht belegt.")
        }
        let dividend = type == "DIVIDENDS"
        let buy = type == "BUY"
        let position = try schelhammerField(lines, #"^Titel: ([A-Z]{2}[A-Z0-9]{9}[0-9]) +(.+)$"#, "Wertpapier")
        let quoteLabel = dividend ? "Ertrag" : "Kurs"
        let quote = try schelhammerField(lines, "^\(quoteLabel): (\(schelhammerNumber)) EUR$", "Kurs oder Ertrag")
        guard kind < position.index, quote.index > position.index + 1,
            !lines[position.index + 1].contains(":") else {
            throw schelhammerError("Wertpapierbezeichnung und Kurs oder Ertrag sind nicht eindeutig abgegrenzt.")
        }
        let name = position.fields[2] + " " + lines[position.index + 1]
        let shares = try schelhammerDecimal(schelhammerField(lines,
            "^\(sharesLabel)(\(schelhammerNumber)) Stk$", "Stückzahl").fields[1], precision: 8)
        let price = try schelhammerDecimal(quote.fields[1], precision: 10)
        let grossLabel = dividend ? "Zinsen/Dividenden" : "Kurswert"
        let sign = buy ? "-" : ""
        let gross = try schelhammerDecimal(schelhammerField(lines,
            "^\(grossLabel): \(sign)(\(schelhammerMoney)) EUR$", "Bruttobetrag").fields[1])
        let settlements = lines.filter { $0.hasPrefix("Zu Lasten IBAN ") || $0.hasPrefix("Zu Gunsten IBAN ") }
        let direction = buy ? "Lasten" : "Gunsten"
        let netPattern = dividend ? "\(schelhammerMoney)|0,--" : schelhammerMoney
        guard settlements.count == 1,
            let net = regexFirst(settlements[0], "^Zu \(direction) IBAN AT(?: ?[0-9]){18} \(sign)(\(netPattern)) EUR$")
        else { throw schelhammerError("Der Kontobetrag fehlt oder ist nicht eindeutig ausgewiesen.") }
        let amount = net[1] == "0,--" ? .zero : try schelhammerDecimal(net[1])
        let units = try schelhammerCosts(lines)
        let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard shares > 0, price > 0, gross > 0, rounded(shares * price) == gross,
            dividend || amount > 0, gross + (buy ? charges : -charges) == amount
        else { throw schelhammerError("Stückzahl, Kurswert, Kosten und Kontobetrag stimmen nicht überein.") }

        let valueDate = try schelhammerDate(schelhammerField(lines, "^Valuta (\(schelhammerDay))$", "Valuta").fields[1])
        let date: String
        let note: String?
        let exDate: String?
        if dividend {
            guard units.allSatisfy({ $0.type == "TAX" }) else {
                throw schelhammerError("Eine Provision in einer Ertragsabrechnung ist nicht belegt.")
            }
            date = valueDate
            note = try schelhammerOptional(lines, #"^(Auftragsnummer: [0-9]+) .+$"#, "Auftragsnummer")?[1]
            exDate = try schelhammerDate(schelhammerField(lines, "^Extag: (\(schelhammerDay))$", "Extag").fields[1])
        } else {
            let trade = try schelhammerField(lines, "^Handelszeit: (\(schelhammerDay))(?: um ([0-9]{2}:[0-9]{2}:[0-9]{2}) Uhr)?$",
                "Handelszeit").fields
            guard !trade[2].isEmpty || title == "Abrechnung Dauerauftrag" else {
                throw schelhammerError("Die Handelsuhrzeit fehlt.")
            }
            date = try schelhammerDate(trade[1], time: trade[2])
            let closingDate = try schelhammerDate(schelhammerField(lines,
                "^Schlusstag: (\(schelhammerDay))$", "Schlusstag").fields[1])
            let cashDate = try schelhammerDate(schelhammerField(lines, "^Kassatag: (\(schelhammerDay))$", "Kassatag").fields[1])
            guard date.prefix(10) == closingDate.prefix(10), cashDate == valueDate else {
                throw schelhammerError("Handelszeit, Schlusstag, Kassatag und Valuta sind widersprüchlich.")
            }
            note = try schelhammerField(lines, #"^(Auftrags-Nr\.: [0-9]+-[0-9.]+)$"#, "Auftragsnummer").fields[1]
            exDate = nil
        }
        let security = try importSecurity(&result, context, name: name, isin: position.fields[1], currency: "EUR")
        guard security.currency == "EUR" else {
            throw schelhammerError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
        }
        try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
            currency: "EUR", shares: decimalString(shares), securityID: security.id, units: units, note: note)
        if let exDate { result.transactions[0].exDate = exDate }
    } catch {
        result.securities.removeAll()
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func schelhammerCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let labels = [("Kapitalertrags?steuer", "TAX"), ("Auslands-KESt", "TAX"), ("Effektenprovision", "FEE")]
    return try labels.compactMap { label, kind in
        let rows = lines.filter { regexFirst($0, "^\(label):") != nil }
        guard !rows.isEmpty else { return nil }
        let field = try schelhammerField(rows, "^\(label): -(\(schelhammerMoney)) EUR$", "Steuer oder Provision")
        guard rows.count == 1 else { throw schelhammerError("Eine Steuer oder Provision ist mehrfach ausgewiesen.") }
        return TransactionUnit(type: kind, amount: decimalString(try schelhammerDecimal(field.fields[1])), currency: "EUR")
    }
}

private func schelhammerDate(_ value: String, time: String = "") throws -> String {
    guard let date = regexFirst(value, #"^([0-9]{1,2})\.([0-9]{1,2})\.([0-9]{4})$"#),
        let day = Int(date[1]), let month = Int(date[2])
    else { throw schelhammerError("Ein Datum ist nicht eindeutig lesbar.") }
    return try importDate(String(format: "%02d.%02d.%@", day, month, date[3]) + (time.isEmpty ? "" : " " + time))
}

private func schelhammerDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func schelhammerField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count == 1 else { throw schelhammerError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func schelhammerOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = lines.compactMap { regexFirst($0, pattern) }
    guard matches.count <= 1 else { throw schelhammerError("\(label) ist mehrdeutig.") }
    return matches.first
}

private func schelhammerError(_ reason: String) -> PortfolioIOError {
    .invalid("Schelhammer Capital Bank: " + reason)
}
