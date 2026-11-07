import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on OldenburgischeLandesbankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let olbDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let olbMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let olbNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
private let olbSecurity = #"([A-Z]{2}[A-Z0-9]{9}[0-9]) \(([A-Z0-9]{6})\)"#
private let olbIssuer = #"(?m)^ *Oldenburgische Landesbank AG(?:[ \t]|$)"#

func isOldenburgischeLandesbankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(16_384)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, olbIssuer) != nil
}

func parseOldenburgischeLandesbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Oldenburgische Landesbank")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw olbError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }
        if lines.contains(where: { $0.hasPrefix("Stornierung ") }) {
            throw olbError("Die Stornierung benötigt die Zuordnung zur ursprünglichen Buchung.")
        }
        if lines.contains("Steuerpflichtige Fondsfusion") {
            throw olbError("Die Fondsfusion benötigt eine Kapitalmaßnahme mit Anschaffungsdaten.")
        }
        let trade = lines.filter { $0 == "WERTPAPIERABRECHNUNG" }
        let yields = lines.filter { $0 == "ERTRAGSAUSSCHÜTTUNG" }
        let advance = lines.filter { $0 == "VORABPAUSCHALE" }
        let statement = lines.contains { $0.hasPrefix("Auszug Euro-Konto ") }
        guard trade.count + yields.count + advance.count + (statement ? 1 : 0) == 1 else {
            throw olbError("Die Belegart ist unbekannt oder mehrfach vorhanden.")
        }
        if statement {
            try parseOLBCash(lines, context: context, result: &result)
        } else if !trade.isEmpty {
            try parseOLBTrade(lines, context: context, result: &result)
        } else if !yields.isEmpty {
            try parseOLBDividend(lines, context: context, result: &result)
        } else {
            try parseOLBAdvanceTax(lines, context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.skippedItems = nil
        result.warnings.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseOLBTrade(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let title = try olbField(lines, #"^(Kauf|Verkauf)(?: -|:) (.+)$"#, "Auftragsart").fields
    let buy = title[1] == "Kauf"
    let position = try olbField(lines,
        "^\(olbSecurity) (\(olbNumber)) (\(olbNumber)) ([A-Z]{3}) (\(olbMoney)) EUR$", "Wertpapier und Kurswert").fields
    let shares = try olbDecimal(position[3], precision: 8)
    let price = try olbDecimal(position[4], precision: 8)
    let currency = position[5]
    let gross = try olbDecimal(position[6])
    let amount = try olbDecimal(olbField(lines, "^Ausmachender Betrag: (\(olbMoney)) EUR$", "Nettobetrag").fields[1])
    var units = try olbCosts(lines)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard shares > 0, price > 0, gross > 0, amount > 0, gross + (buy ? charges : -charges) == amount else {
        throw olbError("Kurswert, Kosten, Steuern und Kontobetrag stimmen nicht überein.")
    }
    let quote = try olbOptional(lines,
        "^Devisenkurs EUR/ ([A-Z]{3}) (\(olbNumber)) vom (\(olbDay))$", "Devisenkurs")
    if let quote {
        let rawRate = try olbDecimal(quote[2], precision: 10)
        let rate = try olbInverse(rawRate)
        let foreign = rounded(shares * price)
        guard currency != "EUR", currency == quote[1], rounded(gross * rawRate) == foreign,
            rounded(foreign * rate) == gross else {
            throw olbError("Ausführungskurs, Fremdwährungsbrutto und Devisenkurs stimmen nicht überein.")
        }
        units.insert(olbGross(gross, foreign: foreign, currency: currency, rate: rate), at: 0)
    } else {
        guard currency == "EUR", rounded(shares * price) == gross else {
            throw olbError("Stückzahl und Ausführungskurs widersprechen dem Kurswert.")
        }
    }
    let execution = try olbField(lines,
        "(?:^| )Ausführung (\(olbDay))(?: ([0-9]{2}:[0-9]{2}:[0-9]{2}))?(?:Orderreferenz .+)?$",
        "Ausführung").fields
    let date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
    _ = try importDate(olbField(lines, "^DE[0-9]+ (\(olbDay))$", "Verrechnungskonto und Valuta").fields[1])
    let order = try olbField(lines, #"Orderreferenz ([0-9]+)$"#, "Orderreferenz").fields[1]
    let trade = try olbField(lines, #"Handelsreferenz ([0-9]+)$"#, "Handelsreferenz").fields[1]
    try olbAppend(&result, context, name: title[2], isin: position[1], wkn: position[2],
        securityCurrency: currency, type: buy ? "BUY" : "SELL", date: date, amount: amount, shares: shares,
        units: units, note: "Ord.-Ref.: " + order + " | Handels.-Ref.: " + trade)
}

private func parseOLBDividend(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let title = try olbField(lines, #"^(?:Ausschüttung|Dividendengutschrift) – (.+)$"#, "Belegart").fields[1]
    let position = try olbField(lines,
        "^\(olbSecurity) (\(olbNumber)) (\(olbNumber)) ([A-Z]{3})$", "Wertpapier und Ausschüttung je Stück").fields
    let shares = try olbDecimal(position[3], precision: 8)
    let price = try olbDecimal(position[4], precision: 8)
    let currency = position[5]
    let foreign = try olbField(lines, "^Dividendengutschrift (\(olbMoney)) ([A-Z]{3})$", "Bruttoausschüttung").fields
    let foreignGross = try olbDecimal(foreign[1])
    guard shares > 0, price > 0, foreignGross > 0, currency == foreign[2], rounded(shares * price) == foreignGross else {
        throw olbError("Stückzahl und Ausschüttung je Stück widersprechen dem Bruttobetrag.")
    }
    let amount = try olbDecimal(olbField(lines, "^Ausmachender Betrag \\+ (\(olbMoney)) EUR$", "Nettogutschrift").fields[1])
    var units = try olbCosts(lines)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let quote = try olbOptional(lines, "^Devisenkurs EUR/ ([A-Z]{3}) (\(olbNumber))$", "Devisenkurs")
    let gross: Decimal
    if let quote {
        let conversion = try olbField(lines,
            "^Umrechnung in EUR (\(olbMoney)) ([A-Z]{3}) (\(olbMoney)) EUR$", "Ausgeschriebene Umrechnung").fields
        let rate = try olbInverse(olbDecimal(quote[2], precision: 10))
        gross = try olbDecimal(conversion[3])
        guard currency != "EUR", quote[1] == currency, conversion[2] == currency,
            try olbDecimal(conversion[1]) == foreignGross, rounded(shares * price * rate) == gross else {
            throw olbError("Ausschüttung, Devisenkurs und ausgewiesene Umrechnung stimmen nicht überein.")
        }
        units.insert(olbGross(gross, foreign: foreignGross, currency: currency, rate: rate), at: 0)
    } else {
        guard currency == "EUR" else { throw olbError("Der Devisenkurs fehlt.") }
        gross = foreignGross
    }
    guard amount > 0, gross - charges == amount, units.allSatisfy({ $0.type != "FEE" }) else {
        throw olbError("Bruttobetrag, Steuern und Nettogutschrift stimmen nicht überein.")
    }
    let date = try importDate(olbField(lines, "^Zahlbarkeitstag (\(olbDay))$", "Zahlbarkeitstag").fields[1])
    let exDate = try olbOptional(lines, "^Ex-Tag (\(olbDay))$", "Ex-Tag").map { try importDate($0[1]) }
    try olbAppend(&result, context, name: title, isin: position[1], wkn: position[2],
        securityCurrency: currency, type: "DIVIDENDS", date: date, amount: amount, shares: shares,
        units: units, exDate: exDate)
}

private func parseOLBAdvanceTax(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let position = try olbField(lines, "^\(olbSecurity) (.+) (\(olbNumber))$", "Wertpapier und Bestand").fields
    let shares = try olbDecimal(position[4], precision: 8)
    let currency = try olbField(lines, "^Vorabpauschale pro Stück \(olbNumber) ([A-Z]{3})$", "Wertpapierwährung").fields[1]
    let paid = try olbOptional(lines, "^Summe Steuern (\(olbMoney)) EUR$", "Steuersumme")
    let debit = try olbOptional(lines,
        "^Die angefallenen Steuern werden am (\(olbDay)) von Ihrem Konto .+$", "Belastungstag")
    let units = try olbCosts(lines)
    guard currency == "EUR", shares > 0, units.allSatisfy({ $0.type == "TAX" }) else {
        throw olbError("Währung oder Kosten der Vorabpauschale sind nicht eindeutig.")
    }
    if let paid, let debit {
        let amount = try olbDecimal(paid[1])
        guard amount > 0, units.reduce(0, { $0 + decimalValue($1.amount) }) == amount else {
            throw olbError("Einzelsteuern und Belastung stimmen nicht überein.")
        }
        try olbAppend(&result, context, name: position[3], isin: position[1], wkn: position[2],
            securityCurrency: currency, type: "TAXES", date: importDate(debit[1]), amount: amount, shares: shares, units: [])
    } else {
        guard paid == nil, debit == nil, units.isEmpty else {
            throw olbError("Die angefallenen Steuern oder ihr Belastungstag fehlen.")
        }
        let day = try importDate(olbField(lines, "^Zahltag (\(olbDay))$", "Zahltag").fields[1])
        let reason = "Buchung wird nicht unterstützt bzw. benötigt."
        result.skippedItems = [ImportSkippedItem(reason: reason, date: day, amount: "0",
            currency: "EUR", shares: decimalString(shares), isin: position[1])]
        result.warnings.append("Die Vorabpauschale weist keine Steuerbelastung aus.")
    }
}

private func olbCosts(_ lines: [String]) throws -> [TransactionUnit] {
    let labels = [("Orderentgelt", "FEE"), ("Kapitalertragsteuer", "TAX"),
        ("Solidaritätszuschlag", "TAX"), ("Kirchensteuer", "TAX")]
    let units = try labels.compactMap { label, kind -> TransactionUnit? in
        let pattern = "^\(label):? -?(\(olbMoney)) EUR$"
        let rows = lines.filter { $0.hasPrefix(label + " ") || $0.hasPrefix(label + ":") }
        guard !rows.isEmpty else { return nil }
        let value = try olbField(rows, pattern, label).fields[1]
        guard rows.count == 1 else { throw olbError("\(label) erscheint mehrfach.") }
        return TransactionUnit(type: kind, amount: decimalString(try olbDecimal(value)), currency: "EUR")
    }
    if let tax = try olbOptional(lines, "^Summe Steuern (\(olbMoney)) EUR$", "Steuersumme") {
        let actual = units.filter { $0.type == "TAX" }.reduce(0) { $0 + decimalValue($1.amount) }
        guard try olbDecimal(tax[1]) == actual else { throw olbError("Einzelsteuern und Steuersumme stimmen nicht überein.") }
    }
    return units
}

private func olbAppend(_ result: inout ImportPreview, _ context: ImportContext, name: String, isin: String, wkn: String,
    securityCurrency: String, type: String, date: String, amount: Decimal, shares: Decimal,
    units: [TransactionUnit], note: String? = nil, exDate: String? = nil) throws {
    let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: securityCurrency)
    guard security.currency == securityCurrency || security.currency == "EUR" else {
        throw olbError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    let applied = security.currency == "EUR" ? units.filter { $0.type != "GROSS_VALUE" } : units
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount), currency: "EUR",
        shares: decimalString(shares), securityID: security.id, units: applied, note: note)
    if let exDate { result.transactions[0].exDate = exDate }
}

private func olbGross(_ amount: Decimal, foreign: Decimal, currency: String, rate: Decimal) -> TransactionUnit {
    TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: "EUR",
        forexAmount: decimalString(foreign), forexCurrency: currency, exchangeRate: decimalString(rate))
}

private func olbInverse(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw olbError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let inverse = 1 / quote
    let truncated = rounded(inverse, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return inverse - truncated > half ? truncated + half * 2 : truncated
}

func olbDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func olbMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

func olbField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = olbMatches(lines, pattern)
    guard matches.count == 1 else { throw olbError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func olbOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = olbMatches(lines, pattern)
    guard matches.count <= 1 else { throw olbError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func olbError(_ reason: String) -> PortfolioIOError {
    .invalid("Oldenburgische Landesbank: " + reason)
}
