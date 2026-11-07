import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Selected cash settlements and ex ante costs based on TradeRepublicPDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

func trIsCorporate(_ text: String) -> Bool {
    trContains(text, "^(?:AUSÜBUNG VON OPTIONSSCHEINEN|TILGUNG|REPAYMENT|ZWANGSÜBERNAHME|FUSION|KAPITALREDUKTION|BARAUSSCHÜTTUNG|DISTRIBUZIONE)$")
}

func trIsCostAdvisory(_ text: String) -> Bool {
    trContains(text, "^EX-ANTE KOSTENINFORMATION ZUM WERTPAPIER(?:KAUF|VERKAUF)$")
}

func trAppendCostAdvisory(_ text: String, result: inout ImportPreview) throws {
    guard !trContains(text, "^(?:BUCHUNG|GELDBUCHUNG|WERTPAPIERABRECHNUNG|VERRECHNUNGSKONTO )")
        else { throw trError("Kosteninformation enthält eine separate Buchungsabrechnung") }
    let date = try trOne(text, "^.*DATUM (" + pdfDay + ")$", "Datum der Kosteninformation")
    let row = try trOne(text, "^WERTPAPIER BESTELLUNG / BETRAG WERT(?: HANDELSPLATZ)?\\n[^\\n]+\\n(?:Buy|Kauf|Verkauf) (" + trNumber + ") Stk\\. " + trNumber + " €(?: .*)?\\n(?:ISIN: )?(" + trISINPattern + ")$", "Vorgemerkte Wertpapierposition")
    guard row[2] == (try pdfISIN(text)) else { throw trError("Wertpapierkennung der Kosteninformation ist mehrdeutig") }
    let fee = try trOne(text, "^KOSTEN DES WERTPAPIERVERKAUFS BETRAG\\n(?:(?!KOSTEN |GESAMT )[^\\n]+\\n)*GESAMT (" + trNumber + ") €$", "Vorgemerkte Kosten")
    let quantityLocale = row[1].contains(",") || regexFirst(row[1], "^[0-9]{1,3}(?:\\.[0-9]{3})+$") != nil ? "de" : "en"
    let quantity = try trDecimal(row[1], locale: quantityLocale, precision: 8)
    let amount = try trDecimal(fee[1], locale: "de")
    guard quantity > 0, amount >= 0 else { throw trError("Ungültige Position in der Kosteninformation") }
    let reason = "Die Buchung wird mit diesem Dokument nicht verarbeitet. Ihre Bank oder Ihr Broker stellt ein anderes Dokument dafür zur Verfügung."
    result.skippedItems = [ImportSkippedItem(reason: reason, date: try importDate(date[1]), amount: decimalString(amount), currency: "EUR", shares: decimalString(quantity), isin: row[2])]
    result.warnings.append("Ex-ante-Kosteninformation: Die tatsächliche Buchung benötigt die Wertpapierabrechnung.")
}

func trAppendCorporate(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let title = try trOne(text, "^(AUSÜBUNG VON OPTIONSSCHEINEN|TILGUNG|REPAYMENT|ZWANGSÜBERNAHME|FUSION|KAPITALREDUKTION|BARAUSSCHÜTTUNG|DISTRIBUZIONE)$", "Art der Kapitalmaßnahme")[1]
    guard !trContains(text, "^[0-9]+ Einbuchung |Korrektur des Belegs")
        else { throw trError("Kapitalmaßnahme mit Einbuchung oder Belegkorrektur benötigt eine eigene Zuordnung") }
    let booking = try trSettlement(text), locale = trLocale(booking.rawAmount)
    let cash = try trDecimal(booking.rawAmount, locale: locale)
    guard cash > 0 else { throw trError("Nur positive Barausgleiche werden unterstützt") }
    let isin = try pdfISIN(text)
    let preliminary = text.components(separatedBy: "\n" + (title == "REPAYMENT" ? "BILLING" : title == "DISTRIBUZIONE" ? "PRENOTAZIONE" : "ABRECHNUNG"))[0]
    let name: String, rawShares: String, securityCurrency: String, gross: Decimal
    let income = ["KAPITALREDUKTION", "BARAUSSCHÜTTUNG", "DISTRIBUZIONE"].contains(title)
    let firstValue = regexMatches(text, "^Zwischensumme (" + trNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines).first
    let numberedValue = regexMatches(text, "^1 (?:Kurswert|Barausgleich|Market value) (" + trNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines).first
    if title == "DISTRIBUZIONE" {
        let row = try trOne(preliminary, "^(.+?) (" + trNumber + ") Pz\\. " + trNumber + " ([A-Z]{3}) (" + trNumber + ") \\3\\n([^\\n]+)\\nISIN: " + isin + "$", "Ausschüttungsposition")
        (name, rawShares, securityCurrency, gross) = (row[1] + " " + row[5], row[2], row[3], try trDecimal(row[4], locale: locale))
    } else if title == "BARAUSSCHÜTTUNG" {
        let row = try trOne(preliminary, "^POSITION ANZAHL ERTRAG BETRAG\\n(.+?) (" + trNumber + ") ([A-Z]{3})\\n(" + trNumber + ") Stücke " + trNumber + " \\3\\n" + isin + "$", "Ausschüttungsposition")
        (name, rawShares, securityCurrency, gross) = (row[1], row[4], row[3], try trDecimal(row[2], locale: locale))
    } else if let position = regexFirst(preliminary, "^1 Ausbuchung Long @" + trNumber + " (?:€|[A-Z]{3}) (.+?)" + isin + " (" + trNumber + ") Stücke$", options: .anchorsMatchLines) {
        guard let value = firstValue else { throw trError("Bruttoabfindung fehlt") }
        (name, rawShares, securityCurrency, gross) = (position[1], position[2], value[2], try trDecimal(value[1], locale: locale))
    } else if let position = regexFirst(preliminary, "^NR\\. BUCHUNG WERTPAPIER BETRAG\\n(?:Short @" + trNumber + " € )?(.+)\\n1 Ausbuchung (" + trNumber + ") Stücke\\n" + isin + "$", options: .anchorsMatchLines) {
        guard let value = firstValue else { throw trError("Bruttoabfindung fehlt") }
        (name, rawShares, securityCurrency, gross) = (position[1], position[2], value[2], try trDecimal(value[1], locale: locale))
    } else {
        let position = try trOne(preliminary, "^1 (?:Ausbuchung|Tilgung|Repayment|Kapitalmaßnahme) (.+?) (" + trNumber + ") (?:Stk|Pcs)\\.\\n([^\\n]+)\\n" + isin + "$", "Kapitalmaßnahmenposition")
        guard let value = numberedValue else { throw trError("Bruttoabfindung fehlt") }
        let continuation = position[3].replacingOccurrences(of: " [\\w]{4} [\\w]{3,4} [0-9.,]+$", with: "", options: .regularExpression)
        (name, rawShares, securityCurrency, gross) = (position[1] + " " + continuation, position[2], value[2], try trDecimal(value[1], locale: locale))
    }
    let shares = try trDecimal(rawShares, locale: locale, precision: 8)
    guard shares > 0, gross > 0 else { throw trError("Menge und Brutto der Kapitalmaßnahme müssen positiv sein") }
    let cut = text.components(separatedBy: "\n").prefix {
        regexFirst($0, "^" + trSettlementHeader + "$") == nil
    }.joined(separator: "\n")
    let settlementCurrency = booking.currency
    var grossUnit: TransactionUnit?
    var grossLocal = gross
    if settlementCurrency != securityCurrency {
        let fx = try trOne(cut, "^Zwischensumme (" + trNumber + ") (?:"
            + securityCurrency + "/" + settlementCurrency + "|" + settlementCurrency + "/" + securityCurrency + ") (" + trNumber + ") " + settlementCurrency + "$", "Währungsumrechnung")
        let quote = try trDecimal(fx[1], locale: locale, precision: 12)
        guard quote > 0, let firstValue, firstValue[2] == securityCurrency,
            try trDecimal(firstValue[1], locale: locale) == gross else { throw trError("Fremdwährungsbrutto ist nicht eindeutig") }
        let inverse = 1 / quote
        let lower = rounded(inverse, scale: 10, mode: .down)
        let rate = inverse - lower == Decimal(string: "0.00000000005")! ? lower : rounded(inverse, scale: 10)
        grossLocal = try trDecimal(fx[2], locale: locale)
        guard abs(rounded(gross * rate) - grossLocal) <= Decimal(string: "0.01")! else { throw trError("Währungsumrechnung stimmt nicht mit der Bruttosumme überein") }
        // For a cash-settled sale, PP converts the posted amount back at the exchange rate.
        // The difference from the printed foreign currency amount remains within the rounding tolerance.
        let foreign = income ? gross : rounded(grossLocal * quote)
        guard abs(foreign - gross) <= Decimal(string: "0.01")! else { throw trError("Fremdwährungsbrutto weicht von der Abrechnung ab") }
        grossUnit = TransactionUnit(type: "GROSS_VALUE", amount: decimalString(grossLocal), currency: settlementCurrency,
                                    forexAmount: decimalString(foreign), forexCurrency: securityCurrency, exchangeRate: decimalString(rate))
    }
    var normalizedCost: [String] = []
    var refund = Decimal.zero
    var totals: [Decimal] = []
    let labelPattern = "^(?:(?:[0-9]+ )?(.+?) )?(" + trNumber + ") ([A-Z]{3})$"
    // Read only settlement and total lines. Tax treatment on later pages repeats the costs.
    let financialLines = title == "DISTRIBUZIONE" ? [try trOne(cut, "^TOTALE " + trNumber + " [A-Z]{3}$", "Ausschüttungssumme")[0]]
        : cut.components(separatedBy: "\n").drop { $0 != (title == "REPAYMENT" ? "BILLING" : "ABRECHNUNG") }.dropFirst().map { $0 }
    for line in financialLines {
        guard let row = regexFirst(line, labelPattern) else { continue }
        let value = try trDecimal(row[2], locale: locale)
        if ["", "GESAMT", "TOTAL", "TOTALE", "SUMME"].contains(row[1]) {
            guard row[3] == settlementCurrency else { throw trError("Abrechnungssumme in falscher Währung") }
            totals.append(value)
        } else if row[1].hasSuffix(" Optimierung") {
            guard row[3] == settlementCurrency, value >= 0, securityCurrency == settlementCurrency,
                regexFirst(row[1], "^(?:Kapitalertrags?steuer|Solidaritätszuschlag|Kirchensteuer) Optimierung$") != nil else { throw trError("Steueroptimierung nicht zugeordnet") }
            refund += value
        } else if regexFirst(row[1], "^(?:Zwischensumme(?: [0-9.,]+ [A-Z]{3}/[A-Z]{3})?|Kurswert|Barausgleich|Market value)$") != nil {
            continue
        } else {
            guard row[3] == settlementCurrency, value <= 0 else { throw trError("Steuer- oder Gebührenzeile ist widersprüchlich") }
            let label = row[1].replacingOccurrences(of: " [0-9.,]+ [A-Z]{3}/[A-Z]{3}$", with: "", options: .regularExpression)
            guard regexFirst(label, "^(?:Kapitalertrags?steuer|Solidaritätszuschlag|Kirchensteuer|Quellensteuer(?: .+)?|Fremdkostenzuschlag)$") != nil
                else { throw trError("Nicht zugeordneter Abrechnungsposten: " + label) }
            normalizedCost.append(label + " " + trCostNumber(value, source: row[2]) + " " + settlementCurrency)
        }
    }
    let costs = try tradeRepublicUnits(normalizedCost.joined(separator: "\n"), currency: settlementCurrency, gross: grossUnit)
    let charged = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let main = cash - refund
    guard main > 0, grossLocal - charged == main,
        totals == (refund > 0 ? [main, refund] : [main]) else { throw trError("Barausgleich, Steuer und Kontobuchung stimmen nicht überein") }
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: income ? "DIVIDENDS" : "SELL", date: booking.date,
                                amount: decimalString(main), currency: settlementCurrency, shares: decimalString(shares),
                                securityID: security.id, units: (grossUnit.map { [$0] } ?? []) + costs)
    if income, let ex = regexFirst(preliminary, "^(?:Barausschüttung mit Ex-Datum|Distribuzione con l.ex-tag) (" + pdfDay + ")\\.$", options: .anchorsMatchLines) {
        result.transactions[result.transactions.count - 1].exDate = try importDate(ex[1])
    }
    if refund > 0 {
        try appendImportTransaction(&result, context, type: "TAX_REFUND", date: booking.date, amount: decimalString(refund),
                                    currency: settlementCurrency, shares: decimalString(shares), securityID: security.id)
    }
}
