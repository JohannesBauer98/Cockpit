import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Income statements based on ErsteBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct ErsteDividendCost {
    let type: String
    let value: Decimal
}

func parseErsteLegacyDividend(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let modernTable = lines.contains("Wertpapierdetails")
    let number = modernTable ? #"[0-9]+(?:\.[0-9]+)?"# : ersteNumber
    let locale = modernTable ? "en" : "de"
    let day = "(?:\(ersteDay)|\(ersteLongDay))"
    let paymentDay = try ersteOptional(lines, "^Zahltag : (\(day))(?: .*)?$", "Zahltag")
    let valueDay = try ersteOptional(lines, "^Valutatag : (\(day))$", "Valutatag")
    guard let bookingDay = paymentDay?[1] ?? valueDay?[1] else { throw ersteError("Der Auszahlungstag fehlt.") }
    let exDate = try ersteOptional(lines, "^Ex-Tag : (\(day))(?: .*)?$", "Ex-Tag").map { try ersteDate($0[1]) }

    let name: String
    let isin: String
    let currency: String
    let gross: Decimal
    let shares: Decimal
    var costs: [ErsteDividendCost] = []
    if modernTable {
        isin = try ersteField(lines, "^ISIN : (\(ersteISIN))$", "ISIN").fields[1]
        name = try ersteField(lines, "^Wertpapierbezeichnung : (.+)$", "Wertpapierbezeichnung").fields[1]
        shares = try ersteDecimal(ersteField(lines, "^Anspruchsberechtigter : (\(number))$", "Stückzahl").fields[1], locale: locale)
        let stated = try ersteField(lines, "^Brutto-Betrag : ([A-Z]{3}) (\(number))$", "Bruttobetrag").fields
        currency = stated[1]
        gross = try ersteDecimal(stated[2], locale: locale)
        let taxHeadings = ersteMatches(lines, "^Steuer : (KESt[1-3]|Quellensteuer)$")
        let taxRows = ersteMatches(lines, "^Steuern : ([A-Z]{3}) (\(number))$")
        guard taxHeadings.count == taxRows.count, Set(taxHeadings.map { $0.fields[1] }).count == taxHeadings.count else {
            throw ersteError("Steuerart und -betrag sind nicht eindeutig zugeordnet.")
        }
        for heading in taxHeadings.sorted(by: { $0.fields[1] < $1.fields[1] }) {
            guard let row = taxRows.first(where: { $0.index == heading.index + 1 }), row.fields[1] == currency else {
                throw ersteError("Die Steuerwährung passt nicht zur Bruttoausschüttung.")
            }
            costs.append(ErsteDividendCost(type: "TAX", value: try ersteDecimal(row.fields[2], locale: locale)))
        }
        let fees = ersteMatches(lines, "^Spesen : \(currency) (\(number))$")
        guard fees.count <= 2, fees.count == lines.filter({ $0.hasPrefix("Spesen : ") }).count else {
            throw ersteError("Spesen sind mehrdeutig.")
        }
        for fee in fees { costs.append(ErsteDividendCost(type: "FEE", value: try ersteDecimal(fee.fields[1], locale: locale))) }
    } else {
        guard !lines.contains(where: { $0.contains("Devisen Kommission :") }) else {
            throw ersteError("Die getrennt ausgewiesene Devisenkommission ändert den Vergleich mit der Bruttoausschüttung.")
        }
        let position = try ersteField(lines,
            "^Wertpapier : (.+?) (?:Dividende Brutto|Ausschüttung Brutto|Liquidationsbetrag) : ([A-Z]{3}) (\(number))$",
            "Wertpapier und Bruttoausschüttung")
        let identifier = try ersteField(lines, "^WP-Kenn-Nr\\. : (\(ersteISIN))(?: .*)?$", "ISIN")
        guard (1...2).contains(identifier.index - position.index) else {
            throw ersteError("Wertpapierbezeichnung ist mehrdeutig.")
        }
        isin = identifier.fields[1]
        name = position.fields[1] + (identifier.index == position.index + 2 ? " " + lines[position.index + 1] : "")
        currency = position.fields[2]
        gross = try ersteDecimal(position.fields[3])
        shares = try ersteDecimal(ersteField(lines, "^WP-Bestand : (\(number))(?: .*)?$", "Stückzahl").fields[1])
        for (label, type) in [("Fremde Steuer", "TAX"), ("KESt(?: [A-Z]{1,3})?", "TAX"),
            ("Zahlungsprovision", "FEE"), ("Inkassogebühr", "FEE")] {
            if let row = try ersteOptional(lines, "(?:^| )\(label) : ([A-Z]{3}) (\(number))$", label) {
                guard row[1] == currency else { throw ersteError("Steuer oder Gebühr hat eine abweichende Währung.") }
                costs.append(ErsteDividendCost(type: type, value: try ersteDecimal(row[2])))
            }
        }
    }
    guard shares > 0, gross > 0 else { throw ersteError("Bestand oder Bruttoausschüttung fehlt.") }
    let cashPattern = modernTable ? "^Gesamtbetrag \\(in : EUR (\(number))$"
        : "(?:^| )(?:Dividende |Liquidation )?Netto : EUR (\(number))$"
    let cash = try ersteOptional(lines, cashPattern, "EUR-Nettobetrag")
    let payout = try ersteOptional(lines, "(?:^| )Auszahlungsbetrag : (?:EUR )?(\(number))$", "Auszahlungsbetrag")
    guard let cashString = payout?[1] ?? cash?[1] else { throw ersteError("EUR-Auszahlungsbetrag fehlt.") }
    let amount = try ersteDecimal(cashString, locale: locale)
    if let cash, let payout, try ersteDecimal(cash[1], locale: locale) != ersteDecimal(payout[1], locale: locale) {
        throw ersteError("Nettobetrag und Auszahlungsbetrag stimmen nicht überein.")
    }

    let totalCharges = costs.reduce(Decimal.zero) { $0 + $1.value }
    let units: [TransactionUnit]
    if currency != "EUR" {
        let grossNet = gross - totalCharges
        let foreignNetPattern = modernTable ? "^Gesamtbetrag : \(currency) (\(number))$"
            : "^Dividende Netto : \(currency) (\(number))$"
        let foreignNetField = try ersteOptional(lines, foreignNetPattern, "Fremdwährungs-Nettobetrag")
        guard modernTable || foreignNetField != nil else { throw ersteError("Der Fremdwährungs-Nettobetrag fehlt.") }
        let foreignNet = try foreignNetField.map { try ersteDecimal($0[1], locale: locale) } ?? grossNet
        let quote = try ersteDecimal(ersteField(lines, "(?:^| )Devisenkurs : (\(number))$", "Devisenkurs").fields[1],
            locale: locale, precision: 10)
        let rate = try ersteRate(quote, inverse: !modernTable)
        guard grossNet == foreignNet, rounded(foreignNet * rate) == amount else {
            throw ersteError("Fremdwährungsbetrag, Abzüge und EUR-Auszahlung stimmen nicht überein.")
        }
        let convertedCharges = costs.map {
            ersteUnit($0.type, rounded($0.value * rate), foreign: $0.value, currency: currency, rate: rate)
        }
        let settledGross = amount + convertedCharges.reduce(0) { $0 + decimalValue($1.amount) }
        let grossUnit = ersteUnit("GROSS_VALUE", settledGross, foreign: gross, currency: currency, rate: rate)
        units = [grossUnit] + convertedCharges
    } else {
        guard gross - totalCharges == amount else {
            throw ersteError("Bruttoausschüttung, Abzüge und Auszahlung stimmen nicht überein.")
        }
        units = costs.map { ersteUnit($0.type, $0.value) }
    }
    try ersteAppend(&result, context, type: "DIVIDENDS", date: ersteDate(bookingDay), amount: amount,
        shares: shares, name: name, isin: isin, securityCurrency: currency, units: units,
        note: ersteReference(lines), exDate: exDate)
}

func parseErsteModernDividend(_ lines: [String], title: String, indented: Bool, context: ImportContext,
    result: inout ImportPreview) throws {
    let detailIndex = lines.firstIndex(of: "Kosten im Detail") ?? lines.count
    let statement = Array(lines.prefix(detailIndex))
    guard statement.contains(where: { $0.hasPrefix("Beträge in ") && $0.hasSuffix("Beträge in EUR") }) else {
        throw ersteError("Die Kontowährung der Ausschüttung ist nicht als EUR ausgewiesen.")
    }
    let spacedISIN = #"[A-Z0-9](?: *[A-Z0-9]){11}"#
    let position = try ersteField(statement, "^I *S *I *N *: (\(spacedISIN)) (.+)$", "ISIN und Wertpapier")
    let identifier = position.fields[1].replacingOccurrences(of: " ", with: "")
    let spaced = !position.fields[0].hasPrefix("ISIN:")
    let firstName = spaced ? position.fields[2].replacingOccurrences(of: " ", with: "") : position.fields[2]
    guard position.index + 1 < statement.count else { throw ersteError("Wertpapierbezeichnung fehlt.") }
    let name = firstName + " " + statement[position.index + 1]
    let shares = try ersteDecimal(ersteField(statement,
        "^Menge/Währung: (\(ersteNumber)) STK$", "Stückzahl").fields[1])
    let exDate = try ersteOptional(statement, "^Extag:? (\(ersteDay))(?: .*)?$", "Ex-Tag").map { try ersteDate($0[1]) }
    let gross = try ersteField(statement, "^Brutto ([A-Z]{3}) (\(ersteCents))(?: (\(ersteCents)))?$", "Bruttobetrag").fields
    let securityCurrency = gross[1]
    let isFX = securityCurrency != "EUR"
    let reported = try ersteDecimal(gross[2])
    guard !isFX || !gross[3].isEmpty, isFX || gross[3].isEmpty, reported > 0, shares > 0 else {
        throw ersteError("Bruttowert oder Stückzahl sind nicht eindeutig.")
    }
    let baseGross = isFX ? try ersteDecimal(gross[3]) : reported
    let date = try ersteOptional(statement, "^.* mit Valuta (\(ersteDay))(?: .*)?$", "Valuta")
    let settlement = try ersteField(statement, "^(Gutschrift|Lastschrift) (-?)(\(ersteCents))$", "Kontobuchung").fields
    let debit = settlement[1] == "Lastschrift"
    let amount = try ersteDecimal(settlement[3])
    let taxRows = [("KESt", #"^KESt [A-Z]{1,3} .+ "#), ("QESt", #"^QESt .+ "#)]
    var units: [TransactionUnit] = []
    if isFX {
        let daily = try ersteOptional(statement,
            "^Devisenkurs \(securityCurrency)/EUR vom \(ersteDay) (\(ersteNumber))$", "Devisenkurs")
        let quoted = try ersteOptional(statement,
            "^Devisenkurs Kunde \(securityCurrency) / EUR vom \(ersteDay) \(ersteNumber)$", "Kundenkurs")
        let mid = try ersteOptional(statement, "^Mitte (\(ersteNumber))$", "Mittelkurs")
        guard (daily != nil && quoted == nil && mid == nil) || (daily == nil && quoted != nil && mid != nil),
            let rateText = daily?[1] ?? mid?[1]
        else { throw ersteError("Fremdwährungskurs fehlt oder ist mehrdeutig.") }
        let rate = try ersteRate(ersteDecimal(rateText), inverse: true)
        guard rounded(reported * rate) == baseGross else {
            throw ersteError("Der ausgewiesene Bruttobetrag passt nicht zum Devisenkurs.")
        }
        units.append(ersteUnit("GROSS_VALUE", baseGross, foreign: reported, currency: securityCurrency, rate: rate))
    }
    for (_, pattern) in taxRows {
        let rows = ersteMatches(statement, pattern + "-(\(ersteCents))$")
        let amounts = try rows.map { try ersteDecimal($0.fields[1]) }
        units += amounts.map { ersteUnit("TAX", $0) }
    }
    let feePattern = "^(?:Zahlungsprovision|Einmalige Kosten) -(\(ersteCents))$"
    if let fee = try ersteOptional(statement, feePattern, "Zahlungsgebühr") {
        units.append(ersteUnit("FEE", try ersteDecimal(fee[1])))
    }
    let expected = baseGross - units.filter { $0.type != "GROSS_VALUE" }.reduce(0) { $0 + decimalValue($1.amount) }
    guard (debit ? settlement[2] == "-" && expected == -amount && !isFX && amount > 0 : settlement[2].isEmpty && expected == amount) else {
        throw ersteError("Bruttoertrag, Steuer und Kontobuchung stimmen nicht überein.")
    }
    let bookingDate: String
    if let date {
        bookingDate = try ersteDate(date[1])
    } else {
        guard amount == 0 else { throw ersteError("Valuta der Kontobuchung fehlt.") }
        bookingDate = try ersteDate(ersteField(lines, "^.*, am (\(ersteDay))$", "Belegdatum").fields[1])
    }
    let note = indented && ["Ausschüttung", "Quartalsdividende"].contains(title) ? title : nil
    try ersteAppend(&result, context, type: debit ? "TAXES" : "DIVIDENDS", date: bookingDate,
        amount: amount, shares: shares, name: name, isin: identifier, securityCurrency: securityCurrency,
        units: debit ? [] : units, note: note, exDate: exDate)
}
