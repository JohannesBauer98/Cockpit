import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on ThurgauerKantonalbankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let tkbIssuer = "Thurgauer Kantonalbank"
private let tkbNumber = #"(?:[0-9]+|[0-9]{1,3}(?:'[0-9]{3})+)(?:\.[0-9]+)?"#
private let tkbMonths = [
    "Januar": 1, "Februar": 2, "März": 3, "April": 4, "Mai": 5, "Juni": 6,
    "Juli": 7, "August": 8, "September": 9, "Oktober": 10, "November": 11, "Dezember": 12,
]

private func tkbLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "’", with: "'")
        .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
}

func isThurgauerKantonalbankDocument(_ raw: String) -> Bool {
    raw.contains(tkbIssuer) && tkbLines(raw).contains(tkbIssuer)
}

func parseThurgauerKantonalbankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: tkbIssuer)
    do {
        let lines = tkbLines(raw)
        let text = lines.joined(separator: "\n")
        guard lines.contains(tkbIssuer),
            tkbMatches(text, #"^Abrechnung: "#).count == 1,
            tkbMatches(text, #"^(?:Storno|Stornoabrechnung|Stornierung)(?:\s|$)"#).isEmpty
        else { throw tkbInvalid("Absender oder Abrechnungsart ist nicht eindeutig.") }
        _ = try tkbOne(text, #"^Abrechnung: Ihr Kauf$"#, "Kaufabrechnung")
        let position = try tkbOne(
            text, "^AUD (\(tkbNumber)) (.+-) Valoren-Nr\\. ([A-Z0-9]{5,9})$", "AUD-Nominalposition")
        let identifier = try tkbOne(
            text, #"^([0-9]{2}\.[0-9]{2}\.[0-9]{2}) ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])$"#, "Laufzeit und ISIN")
        guard let positionIndex = lines.firstIndex(of: position[0]), positionIndex + 1 < lines.count,
            lines[positionIndex + 1] == identifier[0]
        else { throw tkbInvalid("Laufzeit und ISIN gehören nicht eindeutig zur Position.") }
        let nominal = try tkbValue(position[1], precision: 6)
        let price = try tkbOne(text, "^Kurs (\(tkbNumber))% AUD (\(tkbNumber))$", "Kurs")
        let priceValue = try tkbValue(price[1], precision: 8)
        let clean = try tkbValue(price[2])
        let interest = try tkbOptional(
            text, "^(Marchzinsen \\([0-9]+ Tage\\)) AUD (\(tkbNumber))$", "Marchzinsen")
        guard tkbMatches(text, #"^Marchzinsen "#).count == (interest == nil ? 0 : 1) else {
            throw tkbInvalid("Marchzinsen sind nicht eindeutig in AUD angegeben.")
        }
        let accrued = try interest.map { try tkbValue($0[2]) } ?? 0
        let gross = try tkbValue(tkbOne(text, "^Kurswert AUD (\(tkbNumber))$", "Kurswert")[1])
        guard nominal > 0, priceValue > 0, clean > 0, rounded(nominal * priceValue / 100) == clean,
            clean + accrued == gross
        else { throw tkbInvalid("Nominal, Prozentkurs, Marchzinsen und Kurswert widersprechen sich.") }

        let rateText = try tkbOne(text, "^Wechselkurs AUD/CHF (\(tkbNumber))$", "AUD/CHF-Kurs")[1]
        let rate = try tkbValue(rateText, precision: 12)
        guard rate >= Decimal(string: "0.000001")!, rate <= 1_000_000 else {
            throw tkbInvalid("Ungültiger AUD/CHF-Kurs.")
        }
        let amountFields = try tkbOne(
            text, "^Zu Ihren Lasten Valuta ([0-9]{2}\\.[0-9]{2}\\.[0-9]{4}) CHF (\(tkbNumber))$", "CHF-Belastung")
        let amount = try tkbValue(amountFields[2])
        let total = try tkbValue(tkbOne(text, "^Total AUD (\(tkbNumber))$", "AUD-Total")[1])
        let costs = try [("Umsatzabgabe", "TAX"), ("Courtage", "FEE"), ("Gebühren Gegenpartei", "FEE")]
            .compactMap { label, kind -> TransactionUnit? in
                guard let line = try tkbOptional(text, "^\(label) AUD (\(tkbNumber))$", label) else {
                    guard tkbMatches(text, "^\(label) ").isEmpty else {
                        throw tkbInvalid("Kostenwährung ist nicht eindeutig.")
                    }
                    return nil
                }
                guard tkbMatches(text, "^\(label) ").count == 1 else {
                    throw tkbInvalid("Kostenzeile ist mehrfach vorhanden.")
                }
                return try tkbUnit(kind, foreign: tkbValue(line[1]), rate: rate)
            }
        let foreignCosts = costs.reduce(Decimal.zero) { $0 + decimalValue($1.forexAmount ?? "0") }
        let localCosts = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard total == gross + foreignCosts, amount > 0, rounded(total * rate) == amount else {
            throw tkbInvalid("Wert, Kosten, Devisenkurs und Belastung stimmen nicht überein.")
        }
        let grossUnit = tkbUnit("GROSS_VALUE", foreign: gross, rate: rate)
        let expectedGross = amount - localCosts
        let translatedGross = decimalValue(grossUnit.amount)
        guard expectedGross > 0, abs(expectedGross - translatedGross) <= Decimal(string: "0.01")! else {
            throw tkbInvalid("Umrechnung des Kurswerts weicht um mehr als einen Rappen ab.")
        }
        var units = [grossUnit] + costs
        if expectedGross != translatedGross {
            let corrected = adjustedPDFGrossUnit(grossUnit, gross: decimalString(expectedGross))
            guard corrected.forexAmount == grossUnit.forexAmount else {
                throw tkbInvalid("Die Rundungsdifferenz würde den gedruckten AUD-Kurswert ändern.")
            }
            // For a one-centime adjustment, PP reattaches the gross unit after the charges.
            units = costs + [corrected]
        }

        let execution = try tkbOne(
            text, #"^Wir haben für Sie am ([0-9]{1,2})\. (\p{L}+) ([0-9]{4}), ([0-9]{1,2}):([0-9]{2}):([0-9]{2}) Uhr gekauft.*$"#,
            "Ausführung")
        guard let day = Int(execution[1]), let month = tkbMonths[execution[2]], let hour = Int(execution[4]) else {
            throw tkbInvalid("Datum der Ausführung ist ungültig.")
        }
        let date = try importDate(execution[3] + String(format: "-%02d-%02dT%02d", month, day, hour)
            + ":" + execution[5] + ":" + execution[6])
        guard try String(date.prefix(10)) <= String(importDate(amountFields[1]).prefix(10)) else {
            throw tkbInvalid("Valuta liegt vor dem Handelstag.")
        }
        let security = try tkbSecurity(
            position[2] + identifier[1], isin: identifier[2], valor: position[3],
            context: context, result: &result)
        let reference = try tkbOptional(text, #"^(Referenznummer [0-9]+)(?: .*)?$"#, "Referenznummer")?[1]
        let parts = [reference, interest.map { $0[1] + ": " + $0[2] + " AUD" }].compactMap { $0 }
        try appendImportTransaction(
            &result, context, type: "BUY", date: date, amount: decimalString(amount),
            currency: "CHF", shares: decimalString(nominal / 100), securityID: security.id,
            units: units, note: parts.isEmpty ? nil : parts.joined(separator: " | "))
    } catch {
        result = ImportPreview(source: tkbIssuer)
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func tkbSecurity(
    _ name: String, isin: String, valor: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let matches = context.existingSecurities.filter { $0.isin == isin || $0.wkn == valor }
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    if let existing = candidates.first {
        guard candidates.count == 1, existing.currency == "AUD", existing.isin == nil || existing.isin == isin,
            existing.wkn == nil || existing.wkn == valor
        else { throw tkbInvalid("ISIN, Valor oder Wertpapierwährung widerspricht dem Bestand.") }
        return existing
    }
    // PP speichert Schweizer Valoren im WKN-Feld.
    var freshContext = context
    freshContext.existingSecurities = []
    var security = try importSecurity(&result, freshContext, name: name, isin: isin, currency: "AUD")
    security.wkn = valor
    result.securities[result.securities.index(before: result.securities.endIndex)] = security
    return security
}

private func tkbUnit(_ type: String, foreign: Decimal, rate: Decimal) -> TransactionUnit {
    TransactionUnit(
        type: type, amount: decimalString(rounded(foreign * rate)), currency: "CHF",
        forexAmount: decimalString(foreign), forexCurrency: "AUD", exchangeRate: decimalString(rate))
}

private func tkbValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

private func tkbMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func tkbOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try tkbOptional(text, pattern, label) else {
        throw tkbInvalid("\(label) fehlt.")
    }
    return row
}

private func tkbOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = tkbMatches(text, pattern)
    guard rows.count <= 1 else { throw tkbInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func tkbInvalid(_ reason: String) -> PortfolioIOError {
    .invalid("Thurgauer Kantonalbank: " + reason)
}
