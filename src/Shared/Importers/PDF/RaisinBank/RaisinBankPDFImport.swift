import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layouts and tax type order based on RaisinBankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let raisinIssuer = #"^(?:© Raisin Bank AG|Raisin Bank AG Niedenau 61[-–]63 60325 Frankfurt am Main)$"#
private let raisinNumber = #"[0-9][0-9.,]*"#
private let raisinDate = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let raisinISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let raisinIdentifier = #"[A-Za-z0-9_]+(?:-[A-Za-z0-9_]+){4}"#

func isRaisinBankDocument(_ raw: String) -> Bool {
    raw.contains("Raisin") && regexFirst(raisinText(raw), raisinIssuer, options: .anchorsMatchLines) != nil
}

func parseRaisinBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var preview = ImportPreview(source: "Raisin Bank AG")
    do {
        let text = raisinText(raw)
        guard regexFirst(text, raisinIssuer, options: .anchorsMatchLines) != nil else {
            throw raisinError("Absender fehlt.")
        }
        guard regexFirst(text, #"^(?:Storno|Stornierung|Korrektur)\b"#, options: [.anchorsMatchLines, .caseInsensitive]) == nil else {
            throw raisinError("Korrekturbelege benötigen die ursprüngliche Buchung.")
        }
        let title = try raisinOne(text, #"^(Kauf|Verkauf|Aus(?:s)?chüttung|Vorabpauschale)$"#, "Abrechnungstitel")[1]
        if title == "Vorabpauschale" {
            try raisinAdvanceTax(text, context: context, preview: &preview)
        } else {
            try raisinSettlement(text, title: title, context: context, preview: &preview)
        }
    } catch {
        preview = ImportPreview(source: "Raisin Bank AG")
        preview.errors = [error.localizedDescription]
    }
    return preview
}

private func raisinText(_ raw: String) -> String {
    raw.components(separatedBy: .newlines)
        .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

private func raisinError(_ message: String) -> PortfolioIOError {
    .invalid("Raisin Bank: " + message)
}

private func raisinOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count == 1 else { throw raisinError(label + " fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func raisinAmount(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

private func raisinCheckAccount(_ currency: String, _ context: ImportContext) throws {
    guard !context.accountId.isEmpty else { throw raisinError("Zielkonto fehlt.") }
    if let target = context.accountCurrency, target != currency {
        throw raisinError("Kontowährung \(target) stimmt nicht mit \(currency) überein.")
    }
}

private func raisinSecurity(
    _ preview: inout ImportPreview, _ context: ImportContext, name: String, isin: String, currency: String
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard security.currency == currency else {
        throw raisinError("Die Wertpapierwährung widerspricht der Abrechnung.")
    }
    return security
}

private func raisinNote(_ text: String, _ label: String) throws -> String? {
    let headings = regexMatches(text, "^" + label + "$", options: .anchorsMatchLines)
    guard !headings.isEmpty else { return nil }
    guard headings.count == 1 else { throw raisinError(label + " steht mehrfach im Beleg.") }
    let row = try raisinOne(text, "^" + label + "\\n(?:[^\\n]* )?(" + raisinIdentifier + ")$", label)
    return label + ": " + row[1]
}

private func raisinSettlement(
    _ text: String, title: String, context: ImportContext, preview: inout ImportPreview
) throws {
    let dividend = title != "Kauf" && title != "Verkauf"
    let purchase = title == "Kauf"
    let form = dividend ? "^Sie haben eine Dividende erhalten(?: |$)" :
        "^Wir haben für Sie " + (purchase ? "gekauft" : "verkauft") + "(?: |$)"
    _ = try raisinOne(text, form, "Geschäftsart")
    let positionHeader = dividend ? "Positionsgröße / Anteile Auszahlung pro Stück Gesamteinnahme" :
        "Nominal/Anzahl Kurs Kurswert"
    let position = try raisinOne(text,
        "^Wertpapier ISIN\\n(.+?) (" + raisinISIN + ")\\n" + positionHeader + "\\n(" +
        raisinNumber + ") Stück (" + raisinNumber + ") ([A-Z]{3}) (" + raisinNumber +
        ") ([A-Z]{3})$", "Wertpapierposition")
    let shares = try importNumber(position[3], locale: "de")
    let securityCurrency = try importCurrency(position[5])
    let positionValue = try raisinAmount(position[6])
    guard decimalValue(shares) > 0, position[7] == securityCurrency, positionValue > 0 else {
        throw raisinError("Stückzahl oder Währung des Positionsbetrags ist widersprüchlich.")
    }

    let settlement = try raisinOne(text, "^Valuta Betrag zu Ihren (Lasten|Gunsten)\\n(" + raisinDate +
        ") (" + raisinNumber + ") ([A-Z]{3})$", "Kontobuchung")
    guard settlement[1] == (purchase ? "Lasten" : "Gunsten") else {
        throw raisinError("Zahlungsrichtung und Geschäftsart passen nicht zusammen.")
    }
    let currency = try importCurrency(settlement[4])
    try raisinCheckAccount(currency, context)
    let valueDate = try importDate(settlement[2])
    let net = try raisinAmount(settlement[3])
    let taxes = try raisinTaxes(text, currency: currency)
    let taxTotal = taxes.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard net > 0 else { throw raisinError("Kontobetrag muss positiv sein.") }
    let security = try raisinSecurity(&preview, context, name: position[1], isin: position[2], currency: securityCurrency)

    if dividend {
        let grossRow = try raisinOne(text, "^Dividende: (" + raisinNumber + ") ([A-Z]{3})$", "Bruttodividende")
        let incomeRow = try raisinOne(text, "^Gesamteinnahme: (" + raisinNumber + ") ([A-Z]{3})$", "Gesamteinnahme")
        let declaredTaxes = try raisinOne(text, "^Gesamtbetrag der einbehaltenen Steuern: (" + raisinNumber +
            ") ([A-Z]{3})$", "Steuersumme")
        let gross = try raisinAmount(grossRow[1])
        guard [grossRow[2], incomeRow[2], declaredTaxes[2]].allSatisfy({ $0 == currency }),
              try raisinAmount(incomeRow[1]) == gross, try raisinAmount(declaredTaxes[1]) == taxTotal,
              net + taxTotal == gross else {
            throw raisinError("Brutto, Steuern und Kontogutschrift stimmen nicht überein.")
        }
        for category in ["Gezahlte", "Anrechenbare"] {
            let row = try raisinOne(text, "^" + category + " ausländische Quellensteuer: (" +
                raisinNumber + ") ([A-Z]{3})$", "Ausländische Quellensteuer")
            guard row[2] == currency, try raisinAmount(row[1]) == 0 else {
                throw raisinError("Ausländische Quellensteuer ist für dieses Layout noch nicht belegt.")
            }
        }
        let rates = regexMatches(text, "^Devisenkurs: (" + raisinNumber + ") ([A-Z]{3})/([A-Z]{3})$",
            options: .anchorsMatchLines)
        var units: [TransactionUnit] = []
        if securityCurrency != currency {
            guard rates.count == 1, let rate = rates.first, rate[2] == currency, rate[3] == securityCurrency else {
                throw raisinError("Ein passender Wechselkurs fehlt.")
            }
            let factor = decimalValue(try importNumber(rate[1], locale: "de", precision: 10))
            guard factor > 0, rounded(positionValue / factor) == gross else {
                throw raisinError("Fremdwährungsbetrag und Wechselkurs stimmen nicht mit dem Brutto überein.")
            }
            let inverse = 1 / factor
            let floor = rounded(inverse, scale: 10, mode: .down)
            let halfUnit = Decimal(sign: .plus, exponent: -11, significand: 5)
            let storedRate = inverse - floor > halfUnit ? floor + 2 * halfUnit : floor
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: currency,
                forexAmount: decimalString(positionValue), forexCurrency: securityCurrency, exchangeRate: decimalString(storedRate)))
        } else {
            // One verified layout rounds the position line differently from the stated dividend.
            guard rates.isEmpty, abs(positionValue - gross) <= Decimal(sign: .plus, exponent: -2, significand: 1) else {
                throw raisinError("Positionswert und ausgewiesene Bruttodividende weichen voneinander ab.")
            }
        }
        units += taxes
        try appendImportTransaction(&preview, context, type: "DIVIDENDS", date: valueDate, amount: decimalString(net),
            currency: currency, shares: shares, securityID: security.id, units: units,
            note: raisinNote(text, "Auftragsnummer"))
    } else {
        let dates = regexMatches(text, "^Handelsdatum: (" + raisinDate + ")$",
            options: .anchorsMatchLines) + regexMatches(text,
            "^Handelsdatum, Uhrzeit: (" + raisinDate + ") ([0-9]{2}:[0-9]{2}:[0-9]{2})$",
            options: .anchorsMatchLines)
        guard dates.count == 1, let execution = dates.first else {
            throw raisinError("Handelsdatum oder Uhrzeit ist nicht eindeutig.")
        }
        let tradeDate = try importDate(execution[1] + (execution.count == 3 ? " " + execution[2] : ""))
        guard currency == securityCurrency, String(valueDate.prefix(10)) >= String(tradeDate.prefix(10)),
              net == (purchase ? positionValue + taxTotal : positionValue - taxTotal) else {
            throw raisinError("Kurswert, Steuern und Kontobuchung stimmen nicht überein.")
        }
        let statedValues = regexMatches(text, "^Kurswert: (" + raisinNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines)
        guard statedValues.count <= 1,
              try statedValues.allSatisfy({ row in
                  let amount = try raisinAmount(row[1])
                  return row[2] == currency && amount == positionValue
              })
        else { throw raisinError("Die Abrechnung nennt widersprüchliche Kurswerte.") }
        try appendImportTransaction(&preview, context, type: purchase ? "BUY" : "SELL", date: tradeDate,
            amount: decimalString(net), currency: currency, shares: shares, securityID: security.id,
            units: taxes, note: raisinNote(text, "Abrechnungsnummer"))
    }
}

private func raisinTaxes(_ text: String, currency: String) throws -> [TransactionUnit] {
    let labels = [
        ("Einbehaltene deutsche Kapitalertrags?steuer", "Kapitalertragsteuer"),
        ("Kapitalertrags?steuer", "Kapitalertragsteuer"),
        ("Einbehaltene deutsche Kirchensteuer", "Kirchensteuer"),
        ("Solidaritätszuschlag", "Solidaritätszuschlag"),
        ("Einbehaltener deutscher Solidaritätszuschlag", "Solidaritätszuschlag"),
        ("Kirchensteuer", "Kirchensteuer"),
    ]
    var units: [TransactionUnit] = []
    var categories: Set<String> = []
    for (label, category) in labels {
        let rows = regexMatches(text, "^" + label + ": ([-+]?" + raisinNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines)
        guard rows.count <= 1 else { throw raisinError("Eine Steuerposition steht mehrfach im Beleg.") }
        if let row = rows.first {
            guard categories.insert(category).inserted else {
                throw raisinError("Eine Steuerart ist mehrfach bezeichnet.")
            }
            let amount = try raisinAmount(row[1])
            guard row[2] == currency, amount >= 0 else {
                throw raisinError("Eine Steuerposition ist keine belegte Belastung in Kontowährung.")
            }
            units.append(TransactionUnit(type: "TAX", amount: decimalString(amount), currency: currency))
        }
    }
    return units
}

private func raisinAdvanceTax(
    _ text: String, context: ImportContext, preview: inout ImportPreview
) throws {
    _ = try raisinOne(text, "^Es wurde eine Steuervorauszahlung geleistet(?: |$)", "Steuervorauszahlung")
    let name = try raisinOne(text, "^Wertpapierbezeichnung (.+)$", "Wertpapierbezeichnung")[1]
    let isin = try raisinOne(text, "^ISIN (" + raisinISIN + ")$", "ISIN")[1]
    let unitCurrency = try raisinOne(text, "^Höhe der Vorabpauschale pro Anteil " + raisinNumber +
        " ([A-Z]{3})$", "Währung der Vorabpauschale")[1]
    let rawShares = try raisinOne(text, "^Bestand (" + raisinNumber + ") Stück$", "Bestand")[1]
    let explicitEnglish = rawShares.contains(".") && !rawShares.contains(",") &&
        regexFirst(rawShares, #"^[0-9]{1,3}(?:\.[0-9]{3})+$"#) == nil
    let shares = try importNumber(rawShares, locale: explicitEnglish ? "en" : "de")
    let date = try importDate(raisinOne(text, "^Tag des steuerpflichtigen Zuflusses (" + raisinDate + ")$", "Steuerdatum")[1])
    let settled = try raisinOne(text, "^Betrag(?: zu Ihren Lasten)? (-?" + raisinNumber +
        ") ([A-Z]{3})$", "Steuerbelastung")
    let currency = try importCurrency(settled[2])
    try raisinCheckAccount(currency, context)
    let signed = try raisinAmount(settled[1])
    guard signed <= 0, decimalValue(shares) > 0, unitCurrency == currency else {
        throw raisinError("Vorabpauschale weist eine unzulässige Währung, Stückzahl oder Gutschrift aus.")
    }
    let components = regexMatches(text, "^(Kapitalertragsteuer|Solidaritätszuschlag|Kirchensteuer) (-?" +
        raisinNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines)
    guard Set(components.map { $0[1] }).count == components.count else {
        throw raisinError("Eine Steuerposition steht mehrfach im Beleg.")
    }
    var accounted = Decimal.zero
    for component in components {
        let amount = try raisinAmount(component[2])
        guard component[3] == currency, amount <= 0 else {
            throw raisinError("Steuerpositionen müssen in Kontowährung belastet werden.")
        }
        accounted += amount
    }
    guard signed == accounted else { throw raisinError("Die Einzelsteuern ergeben nicht die Vorabpauschalenbelastung.") }

    if signed == 0 {
        let reason = "Buchung wird nicht unterstützt bzw. benötigt."
        preview.skippedItems = [ImportSkippedItem(reason: reason, date: date, amount: "0",
            currency: currency, shares: shares, isin: isin)]
        preview.warnings = [reason]
        return
    }
    let notes = regexMatches(text, "^Dokument ID: .+$", options: .anchorsMatchLines)
    guard notes.count <= 1 else { throw raisinError("Dokument-ID ist nicht eindeutig.") }
    let security = try raisinSecurity(&preview, context, name: name, isin: isin, currency: currency)
    try appendImportTransaction(&preview, context, type: "TAXES", date: date, amount: decimalString(-signed),
        currency: currency, shares: shares, securityID: security.id, note: notes.first?[0])
}
