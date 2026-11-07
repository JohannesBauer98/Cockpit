import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: BourseDirectPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let bourseSource = "Bourse Direct"
private let bourseNumber = #"(?:[0-9]{1,3}(?: [0-9]{3})+|[0-9]+)"#
private let bourseMoney = "(" + bourseNumber + ",[0-9]{2})"
private let boursePrice = "(" + bourseNumber + ",[0-9]+)"
private let bourseShares = "(" + bourseNumber + "(?:,[0-9]+)?)"
private let bourseISIN = #"([A-Z]{2}[A-Z0-9]{9}[0-9])"#
private let bourseDate = #"^([0-9]{2}/[0-9]{2}/[0-9]{4}) +(.+)$"#
private let bourseHeading = "Date Désignation Débit (€) Crédit (€)"

private struct BourseRow {
    let position: Int
    let date: String
    let label: String
    let details: [String]
}

private struct BourseTaxKey: Hashable {
    let date: String
    let isin: String
}

private struct BourseTax {
    let position: Int
    let amount: Decimal
}

func isBourseDirectDocument(_ raw: String) -> Bool {
    raw.contains(bourseSource) && (raw.contains("Avis d'Opération") || raw.contains("Avis d’Opération"))
}

func parseBourseDirectPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        let rows = try bourseRows(raw)
        let taxPattern = "^TAXE TRANSACT FINANCIERES +" + bourseISIN + " +TTF +" + bourseMoney + "$"
        var taxes: [BourseTaxKey: BourseTax] = [:]
        var consumedTaxes = Set<BourseTaxKey>()
        var preview = ImportPreview(source: bourseSource)
        for row in rows where row.label.hasPrefix("TAXE TRANSACT FINANCIERES ") {
            guard row.details.isEmpty, let tax = regexFirst(row.label, taxPattern) else {
                throw bourseError("Die Finanztransaktionssteuer ist nicht eindeutig.")
            }
            let key = BourseTaxKey(date: row.date, isin: tax[1])
            let amount = try bourseValue(tax[2])
            guard taxes[key] == nil, amount > 0 else {
                throw bourseError("Die Finanztransaktionssteuer ist mehrfach oder mit ungültigem Betrag ausgewiesen.")
            }
            taxes[key] = BourseTax(position: row.position, amount: amount)
        }
        let tradePattern = "^(ACHAT|VENTE) +(COMPTANT|ETRANGER) +" + bourseISIN + " +(.+?) {2,}" + bourseMoney + "$"
        let dividendPattern = "^COUPONS +" + bourseISIN + " +(.+?) {2,}" + bourseMoney + "$"
        let depositPattern = #"^VIREMENT ESPECES +VIRT .+? {2,}"# + bourseMoney + "$"
        let feePattern = "^DROITS DE GARDE +(.+?) {2,}" + bourseMoney + "$"
        var trades: [(BourseRow, [String])] = []
        var dividends: [(BourseRow, [String])] = []
        var deposits: [(BourseRow, String)] = []
        var fees: [(BourseRow, [String])] = []
        for row in rows {
            try Task.checkCancellation()
            if regexFirst(row.label, taxPattern) != nil { continue }
            if let trade = regexFirst(row.label, tradePattern) {
                trades.append((row, trade))
            } else if let dividend = regexFirst(row.label, dividendPattern) {
                dividends.append((row, dividend))
            } else if row.details.isEmpty, let deposit = regexFirst(row.label, depositPattern) {
                deposits.append((row, deposit[1]))
            } else if row.details.isEmpty, let fee = regexFirst(row.label, feePattern) {
                fees.append((row, fee))
            } else if row.label.hasPrefix("INVESTISSEMENT ESPECES ") {
                throw bourseError("Der Auszug enthält eine separate Bargeldbewegung ohne belegte Buchungsrichtung.")
            } else {
                throw bourseError("Der Auszug enthält eine unbekannte oder unvollständige Buchung.")
            }
        }
        let byTaxKey = Dictionary(grouping: trades, by: { BourseTaxKey(date: $0.0.date, isin: $0.1[3]) })
        for (row, trade) in trades {
            let key = BourseTaxKey(date: row.date, isin: trade[3])
            if let tax = taxes[key] {
                guard byTaxKey[key]?.count == 1, trade[1] == "ACHAT", tax.position > row.position else {
                    throw bourseError("Die Finanztransaktionssteuer ist keinem eindeutigen Kauf zugeordnet.")
                }
                consumedTaxes.insert(key)
            }
            try bourseTrade(row, trade, additionalTax: taxes[key]?.amount ?? 0, context: context, preview: &preview)
        }
        guard consumedTaxes == Set(taxes.keys) else {
            throw bourseError("Der Kauf zur ausgewiesenen Finanztransaktionssteuer fehlt.")
        }
        for (row, dividend) in dividends {
            try bourseDividend(row, dividend, context: context, preview: &preview)
        }
        for (row, amount) in deposits {
            try bourseCash(row, type: "DEPOSIT", amount: amount, context: context, preview: &preview)
        }
        for (row, fee) in fees {
            try bourseCash(row, type: "FEES", amount: fee[2], note: bourseLabel(fee[1]), context: context, preview: &preview)
        }
        guard !preview.transactions.isEmpty else { throw bourseError("Der Auszug enthält keine unterstützte Buchung.") }
        return preview
    } catch {
        var preview = ImportPreview(source: bourseSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func bourseError(_ message: String) -> PortfolioIOError { .invalid("Bourse Direct: " + message) }

private func bourseLabel(_ value: String) -> String { value.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

private func bourseValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

private func bourseRows(_ raw: String) throws -> [BourseRow] {
    guard isBourseDirectDocument(raw) else { throw bourseError("Absender oder Belegtyp fehlt.") }
    let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map {
        $0.replacingOccurrences(of: "\u{00a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ")
            .replacingOccurrences(of: "\t", with: "  ").trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    let headers = lines.indices.filter { bourseLabel(lines[$0]) == bourseHeading }
    let footers = lines.indices.filter { lines[$0].hasPrefix("Sous réserve de bonne fin /") }
    guard headers.count == 1, footers.count == 1, let header = headers.first, let footer = footers.first,
          header + 1 < footer,
          lines[..<header].filter({ $0.hasPrefix("COMPTE N° ") }).count == 1 else {
        throw bourseError("Konto, EUR-Spalten oder Transaktionstabelle sind nicht eindeutig.")
    }
    let starts = lines.indices.filter { regexFirst(lines[$0], bourseDate) != nil }
    guard starts.first == header + 1, starts.allSatisfy(((header + 1)..<footer).contains) else {
        throw bourseError("Buchungen außerhalb der belegten Transaktionstabelle sind nicht zuordenbar.")
    }
    let ends = Array(starts.dropFirst()) + [footer]
    return try zip(starts, ends).map { start, end in
        guard let row = regexFirst(lines[start], bourseDate) else { throw bourseError("Buchungsdatum fehlt.") }
        let date = try importDate(row[1].replacingOccurrences(of: "/", with: "."))
        return BourseRow(position: start, date: date, label: row[2], details: lines[(start + 1)..<end].map(bourseLabel))
    }
}

private func bourseSecurity(_ preview: inout ImportPreview, context: ImportContext,
    isin: String, name: String, currency: String) throws -> Security {
    let security = try importSecurity(&preview, context, name: bourseLabel(name), isin: isin, currency: currency)
    guard security.isin == isin, security.currency == currency else {
        throw bourseError("ISIN oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    return security
}

private func bourseUnit(_ type: String, _ value: Decimal) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(value), currency: "EUR")
}

private func bourseCash(_ row: BourseRow, type: String, amount: String, note: String? = nil,
    context: ImportContext, preview: inout ImportPreview) throws {
    let value = try bourseValue(amount)
    guard value > 0 else { throw bourseError("Bargeldbewegung muss einen positiven Betrag ausweisen.") }
    try appendImportTransaction(&preview, context, type: type, date: row.date, amount: decimalString(value),
        currency: "EUR", note: note)
}

private func bourseTrade(_ row: BourseRow, _ trade: [String], additionalTax: Decimal,
    context: ImportContext, preview: inout ImportPreview) throws {
    let buy = trade[1] == "ACHAT"
    let quantityPattern = #"^QUANTITE : ([+-])"# + bourseShares + "$"
    let amountPattern = #"^COURS : \+"# + boursePrice + #" BRUT : \+"# + bourseMoney + "$"
    guard row.details.count >= 3,
          let quantity = regexFirst(row.details[0], quantityPattern), quantity[1] == (buy ? "+" : "-"),
          let amounts = regexFirst(row.details[1], amountPattern),
          let last = row.details.last,
          let execution = regexFirst(last, #"^Heure Execution: ([0-9]{2}:[0-9]{2}:[0-9]{2}) Lieu: .+$"#) else {
        throw bourseError("Stückzahl, Bruttobetrag oder Ausführungszeit des Handels fehlt.")
    }
    let shares = try bourseValue(quantity[2], precision: 8)
    let price = try bourseValue(amounts[1], precision: 12)
    let gross = try bourseValue(amounts[2])
    let net = try bourseValue(trade[5])
    guard shares > 0, price > 0, gross > 0, net > 0, rounded(shares * price) == gross else {
        throw bourseError("Stückzahl und Kurs stimmen nicht mit dem Bruttobetrag überein.")
    }
    let costs = try bourseTradeCosts(row.details.dropFirst(2).dropLast(), gross: gross, shares: shares)
    let totalCosts = additionalTax + costs.foreignTax + costs.fee
    guard net == (buy ? gross + totalCosts : gross - totalCosts) else {
        throw bourseError("Brutto, Steuern und Gebühren stimmen nicht mit dem Nettobetrag überein.")
    }
    let securityCurrency = costs.fx?.forexCurrency ?? "EUR"
    let security = try bourseSecurity(&preview, context: context, isin: trade[3], name: trade[4], currency: securityCurrency)
    var units: [TransactionUnit] = []
    if additionalTax > 0 { units.append(bourseUnit("TAX", additionalTax)) }
    if costs.foreignTax > 0 { units.append(bourseUnit("TAX", costs.foreignTax)) }
    if costs.fee > 0 { units.append(bourseUnit("FEE", costs.fee)) }
    if let fx = costs.fx { units.append(fx) }
    let date = try importDate(String(row.date.prefix(10)) + "T" + execution[1])
    try appendImportTransaction(&preview, context, type: buy ? "BUY" : "SELL", date: date,
        amount: decimalString(net), currency: "EUR", shares: decimalString(shares), securityID: security.id, units: units)
}

private func bourseTradeCosts(_ details: ArraySlice<String>, gross: Decimal, shares: Decimal)
    throws -> (fee: Decimal, foreignTax: Decimal, fx: TransactionUnit?) {
    let feePattern = #"^COURTAGE : \+"# + bourseMoney + #" TVA : \+"# + bourseMoney + "$"
    let taxPattern = #"^TAXE ETRANG : \+"# + bourseMoney + "$"
    let fxPattern = #"^COURS EN ([A-Z]{3}) : \+"# + boursePrice + #" TX ([A-Z]{3})/EUR : \+"# + boursePrice + "$"
    var fee: Decimal?
    var foreignTax: Decimal?
    var fx: TransactionUnit?
    for detail in details {
        if fee == nil, let costs = regexFirst(detail, feePattern) {
            guard try bourseValue(costs[2]) == 0 else { throw bourseError("Umsatzsteuer auf Courtage ist nicht eindeutig enthalten.") }
            fee = try bourseValue(costs[1])
        } else if foreignTax == nil, let tax = regexFirst(detail, taxPattern) {
            foreignTax = try bourseValue(tax[1])
        } else if fx == nil, let quote = regexFirst(detail, fxPattern), quote[1] == quote[3], quote[1] != "EUR" {
            let price = try bourseValue(quote[2], precision: 12)
            let rate = try bourseValue(quote[4], precision: 12)
            let foreignGross = rounded(gross * rate)
            guard price > 0, rate > 0, foreignGross > 0, foreignGross == rounded(shares * price) else {
                throw bourseError("Fremdwährungskurs und Umrechnung stimmen nicht mit dem Brutto überein.")
            }
            fx = TransactionUnit(type: "GROSS_VALUE", amount: decimalString(gross), currency: "EUR",
                forexAmount: decimalString(foreignGross), forexCurrency: quote[1],
                exchangeRate: decimalString(rounded(1 / rate, scale: 10)))
        } else {
            throw bourseError("Kosten oder Wechselkurs sind mehrfach oder nicht eindeutig ausgewiesen.")
        }
    }
    return (fee ?? 0, foreignTax ?? 0, fx)
}

private func bourseDividend(_ row: BourseRow, _ dividend: [String],
    context: ImportContext, preview: inout ImportPreview) throws {
    let qtyPattern = #"^QUANTITE : -"# + bourseShares + "$"
    let grossPattern = #"^PX UN\.BRUT : \+"# + boursePrice + #" BRUT : \+"# + bourseMoney + "$"
    let commissionPattern = #"^COMMISSION : \+"# + bourseMoney + #"(?: CRED\. IMPOT : \+"# + bourseMoney + ")?$"
    guard (3...4).contains(row.details.count), let quantity = regexFirst(row.details[0], qtyPattern),
          let values = regexFirst(row.details[1], grossPattern), let costs = regexFirst(row.details[2], commissionPattern),
          try bourseValue(costs[1]) == 0 else {
        throw bourseError("Dividende, Stückzahl, Brutto oder Provision ist nicht eindeutig.")
    }
    let shares = try bourseValue(quantity[1], precision: 8)
    let price = try bourseValue(values[1], precision: 12)
    let gross = try bourseValue(values[2])
    let net = try bourseValue(dividend[3])
    let tax = gross - net
    guard shares > 0, price > 0, net > 0, tax >= 0, rounded(shares * price) == gross else {
        throw bourseError("Stückzahl, Brutto und Netto der Dividende stimmen nicht überein.")
    }
    if row.details.count == 4 {
        let taxPattern = #"^PRELEVEM\. : \+"# + bourseMoney + #" CONTRI\.SOC : \+"# + bourseMoney + "$"
        guard !costs[2].isEmpty, let displayed = regexFirst(row.details[3], taxPattern) else {
            throw bourseError("Die ausgewiesenen Dividendensteuern sind nicht eindeutig.")
        }
        let taxCredit = try bourseValue(costs[2])
        let withholding = try bourseValue(displayed[1])
        let social = try bourseValue(displayed[2])
        guard abs(taxCredit + withholding + social - tax) <= Decimal(1) / 100 else {
            throw bourseError("Die Einzelbeträge der Dividendensteuer stimmen nicht mit dem Abzug überein.")
        }
    } else if !costs[2].isEmpty {
        throw bourseError("Zu den Dividendensteuern fehlen ausgewiesene Einzelbeträge.")
    }
    let security = try bourseSecurity(&preview, context: context, isin: dividend[1], name: dividend[2], currency: "EUR")
    try appendImportTransaction(&preview, context, type: "DIVIDENDS", date: row.date, amount: decimalString(net),
        currency: "EUR", shares: decimalString(shares), securityID: security.id, units: [bourseUnit("TAX", tax)])
}
