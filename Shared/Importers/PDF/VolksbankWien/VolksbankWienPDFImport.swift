import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on VolksbankWienPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let wienIssuer = "VOLKSBANK WIEN AG"
private let wienDay = #"[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}"#
private let wienNumber = #"[0-9.,]+"#

private func wienLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
}

func isVolksbankWienDocument(_ raw: String) -> Bool {
    raw.contains(wienIssuer) && wienLines(raw).contains(wienIssuer)
}

func parseVolksbankWienPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Volksbank Wien AG")
    let lines = wienLines(raw)
    do {
        guard lines.contains(wienIssuer) else { throw wienInvalid("Absender fehlt.") }
        let text = lines.joined(separator: "\n")
        _ = try wienOne(
            text, "^Wir haben für Sie am \(wienDay) unten angeführtes Geschäft abgerechnet:$", "Geschäftsabrechnung")
        let kind = try wienOne(text, #"^Geschäftsart: (Kauf aus Dauerauftrag|Ertrag)$"#, "Geschäftsart")[1]
        guard wienMatches(text, #"^Geschäftsart: "#).count == 1,
            wienMatches(text, #"^(?:Storno|Stornoabrechnung|Stornierung)(?:\s|$)"#).isEmpty
        else { throw wienInvalid("Gemischte Abrechnungen oder Storno sind nicht unterstützt.") }

        let title = try wienOne(text, #"^Titel: ([A-Z]{2}[A-Z0-9]{9}[0-9]) +(\S.*)$"#, "Wertpapiertitel")
        guard let titleIndex = lines.firstIndex(of: title[0]), titleIndex + 1 < lines.count,
            !lines[titleIndex + 1].isEmpty, !lines[titleIndex + 1].contains(":")
        else { throw wienInvalid("Fortsetzung des Wertpapiernamens fehlt.") }
        let name = title[2].replacingOccurrences(
            of: #"(?<=(^|\s)\S) (?=\S(\s|$))"#, with: "", options: .regularExpression)
            + " " + lines[titleIndex + 1]
        let security = try importSecurity(&result, context, name: name, isin: title[1], currency: "EUR")
        guard security.currency == "EUR" else {
            throw wienInvalid("Währung des vorhandenen Wertpapiers passt nicht zur Abrechnung.")
        }
        let settlement = try wienOne(
            text, "^(Zu Lasten|Zu Gunsten) .+ (-?\(wienNumber)) EUR$", "Abrechnungsbetrag")
        guard wienMatches(text, #"^Zu (?:Lasten|Gunsten) "#).count == 1 else {
            throw wienInvalid("Abrechnungsbetrag ist mehrdeutig.")
        }
        let net = try wienAmount(settlement[2])
        guard (settlement[1] == "Zu Lasten" && net < 0) || (settlement[1] == "Zu Gunsten" && net > 0) else {
            throw wienInvalid("Abrechnungsbetrag und Buchungsrichtung widersprechen sich.")
        }

        if kind == "Kauf aus Dauerauftrag" {
            let shares = try wienOne(text, "^Zugang: (\(wienNumber)) Stk$", "Stückzahl")[1]
            let price = try wienOne(text, "^Kurs: (\(wienNumber)) EUR$", "Kurs")[1]
            let grossText = try wienOne(text, "^Kurswert: -(\(wienNumber)) EUR$", "Kurswert")[1]
            let gross = try wienAmount(grossText)
            let shareCount = try wienAmount(shares, precision: 8)
            let fee = try wienDeduction(text, "Fondskaufspesen", type: "FEE")
            guard shareCount > 0, gross > 0, net < 0,
                try rounded(shareCount * wienAmount(price, precision: 8)) == gross,
                gross + (fee.map { decimalValue($0.amount) } ?? 0) == -net
            else { throw wienInvalid("Stückzahl, Kurswert, Spesen und Belastung stimmen nicht überein.") }
            let date = try wienDate(wienOne(text, "^Schlusstag: (\(wienDay))$", "Schlusstag")[1])
            let note = try wienOptional(text, #"^(Auftrags-Nr\.: \S.*)$"#, "Auftragsnummer")?[1]
            try appendImportTransaction(
                &result, context, type: "BUY", date: date, amount: decimalString(-net),
                currency: "EUR", shares: decimalString(shareCount), securityID: security.id,
                units: fee.map { [$0] } ?? [], note: note)
        } else {
            try appendWienDividend(text, net: net, security: security, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: "Volksbank Wien AG")
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendWienDividend(
    _ text: String, net: Decimal, security: Security, context: ImportContext, result: inout ImportPreview
) throws {
    let shares = try wienOne(text, "^(\(wienNumber)) Stk$", "Stückzahl")[1]
    let shareCount = try wienAmount(shares, precision: 8)
    let rate = try wienOne(text, "^Ertrag: (\(wienNumber)) EUR$", "Ertrag je Anteil")[1]
    let gross = try wienAmount(wienOne(text, "^Bruttoertrag: (\(wienNumber)) EUR$", "Bruttoertrag")[1])
    let taxes = try [
        wienDeduction(text, "Kapitalertrags?steuer", type: "TAX"),
        wienDeduction(text, "KESt Ausländische Dividende", type: "TAX"),
    ].compactMap { $0 }
    let tax = taxes.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard shareCount > 0, gross > 0, try rounded(shareCount * wienAmount(rate, precision: 8)) == gross,
        gross - tax == net
    else { throw wienInvalid("Bruttoertrag, Steuerabzüge und Abrechnungsbetrag stimmen nicht überein.") }
    let date = try wienDate(wienOne(text, "^Valuta (\(wienDay))$", "Valuta")[1])
    let exDate = try wienOptional(text, "^Extag: (\(wienDay))$", "Ex-Datum").map { try wienDate($0[1]) }
    guard exDate.map({ $0 <= date }) ?? true else { throw wienInvalid("Ex-Datum folgt der Gutschrift.") }
    // When the amount is a debit, PP separates the positive gross dividend from the full tax transaction.
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(net < 0 ? gross : net),
        currency: "EUR", shares: decimalString(shareCount), securityID: security.id, units: net < 0 ? [] : taxes)
    result.transactions[result.transactions.count - 1].exDate = exDate
    if net < 0 {
        try appendImportTransaction(
            &result, context, type: "TAXES", date: date, amount: decimalString(tax),
            currency: "EUR", shares: decimalString(shareCount), securityID: security.id)
    }
}

private func wienDeduction(_ text: String, _ label: String, type: String) throws -> TransactionUnit? {
    let prefix = "^\(label): "
    guard !wienMatches(text, prefix).isEmpty else { return nil }
    let row = try wienOne(text, prefix + "(-?)(\(wienNumber)) EUR$", label)
    guard wienMatches(text, prefix).count == 1 else { throw wienInvalid("Kostenzeile ist mehrdeutig.") }
    let value = try wienAmount(row[2])
    guard row[1] == "-" || value == 0 else { throw wienInvalid("Kosten benötigen ein Abzugsvorzeichen.") }
    if row[1].isEmpty { return nil }
    return TransactionUnit(type: type, amount: decimalString(value), currency: "EUR")
}

private func wienDate(_ raw: String) throws -> String {
    let parts = raw.split(separator: ".")
    guard parts.count == 3, let day = Int(parts[0]), let month = Int(parts[1]) else {
        throw wienInvalid("Ungültiges Datum.")
    }
    return try importDate(String(parts[2]) + String(format: "-%02d-%02d", month, day))
}

private func wienAmount(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

private func wienMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func wienOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try wienOptional(text, pattern, label) else {
        throw wienInvalid("\(label) fehlt.")
    }
    return row
}

private func wienOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = wienMatches(text, pattern)
    guard rows.count <= 1 else { throw wienInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func wienInvalid(_ reason: String) -> PortfolioIOError {
    .invalid("Volksbank Wien: " + reason)
}
