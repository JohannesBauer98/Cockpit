import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on DirectaSimPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let directaIssuer = #"(?m)^[ \t]*DIRECTA SIM[ \t]*\r?$"#
private let directaDay = #"[0-9]{1,2}\.[0-9]{2}\.[0-9]{4}"#
private let directaTime = #"[0-9]{2}:[0-9]{2}:[0-9]{2}"#
private let directaInteger = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)"#
private let directaNumber = directaInteger + #"(?:,[0-9]+)?"#
private let directaMoney = directaInteger + #",[0-9]{2}"#
private let directaForeign = directaInteger + #",[0-9]{2,4}"#

func isDirectaSimDocument(_ raw: String) -> Bool {
    regexFirst(raw.replacingOccurrences(of: "\u{00a0}", with: " "), directaIssuer) != nil
}

func parseDirectaSimPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Directa SIM")
    do {
        let lines = raw.replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        guard context.accountCurrency == "EUR", lines.allSatisfy({ $0.utf8.count <= 4_096 }) else {
            throw directaError("Die Abrechnung benötigt lesbare Belegzeilen und ein EUR-Konto.")
        }
        _ = try directaField(lines, #"^DIRECTA SIM$"#, "Bankkennung")
        let order = try directaField(lines, #"^Nota Informativa per l'ordine ([A-Za-z0-9]+)$"#, "Auftragsnummer")[1]
        let position = try directaField(lines,
            "^per (l'acquisto|la vendita) di: (\(directaNumber)) (.+?) ISIN ([A-Z]{2}[A-Z0-9]{9}[0-9])(?: \\(FASE CORRENTE\\))?$",
            "Wertpapier und Ordermenge")
        let buy = position[1] == "l'acquisto"
        let operation = try directaField(lines, #"^Tipo di Operazione: (Acquisto|Vendita) Mercato di esecuzione: .+$"#,
            "Geschäftsart")[1]
        guard (operation == "Acquisto") == buy else {
            throw directaError("Die Geschäftsart ist widersprüchlich.")
        }
        let shares = try directaDecimal(position[2], precision: 8)
        let confirmed = try directaDecimal(directaField(lines, "^eseguito per: (\(directaNumber))$", "Ausgeführte Stückzahl")[1],
            precision: 8)
        let header = try directaField(lines, #"^Quantita' (?:(USD) )?(?:Euro|EUR) Prezzo Valuta$"#, "Währungsspalten")
        let foreign = !header[1].isEmpty
        let trade = try directaExecution(lines, foreign: foreign)
        guard shares > 0, shares == confirmed, shares == trade.shares else {
            throw directaError("Ordermenge und ausgeführte Stückzahl stimmen nicht überein.")
        }
        guard !foreign || buy else { throw directaError("Ein Verkauf mit Fremdwährungsabrechnung ist nicht belegt.") }
        let tax = try directaTax(lines, buy: buy)
        let costs = try directaCosts(lines, buy: buy, foreign: foreign, trade: trade)
        let charges = tax + costs.fee
        guard trade.gross > 0, costs.total > 0, trade.gross + (buy ? charges : -charges) == costs.total else {
            throw directaError("Kurswert, Steuern, Provision und Kontobetrag stimmen nicht überein.")
        }

        let currency = foreign ? "USD" : "EUR"
        let security = try importSecurity(&result, context, name: position[3], isin: position[4], currency: currency)
        guard security.currency == currency || security.currency == "EUR" else {
            throw directaError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
        }
        var units: [TransactionUnit] = []
        if tax > 0 { units.append(TransactionUnit(type: "TAX", amount: decimalString(tax), currency: "EUR")) }
        if costs.fee > 0 { units.append(TransactionUnit(type: "FEE", amount: decimalString(costs.fee), currency: "EUR")) }
        if security.currency == "USD", let rate = costs.rate {
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(trade.gross), currency: "EUR",
                forexAmount: decimalString(rounded(trade.forexGross)), forexCurrency: "USD", exchangeRate: decimalString(rate)))
        }
        try appendImportTransaction(&result, context, type: buy ? "BUY" : "SELL", date: trade.date,
            amount: decimalString(costs.total), currency: "EUR", shares: decimalString(shares), securityID: security.id,
            units: units, note: "Ordine " + order)
    } catch {
        result.securities.removeAll()
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private struct DirectaExecution {
    let date: String
    let shares: Decimal
    let gross: Decimal
    let forexGross: Decimal
}

private func directaExecution(_ lines: [String], foreign: Bool) throws -> DirectaExecution {
    let foreignColumn = foreign ? "(\(directaForeign)) " : "()"
    let provisional = foreign ? "\\*" : ""
    let reference = "\(foreignColumn)(\(directaMoney))\(provisional) (\(directaNumber))"
    let row = try directaField(lines,
        "^(\(directaDay)) (\(directaTime)) Eseguito (?:\\(\(directaTime)\\) )?(\(directaNumber)) \(reference) (\(directaDay))$",
        "Ausführungszeile")
    let confirmed = try directaField(lines, "^Controvalore: \(reference)$", "Ausgewiesener Kurswert")
    let price = try directaDecimal(row[6], precision: 10)
    let gross = try directaDecimal(row[5])
    let forexGross = foreign ? try directaDecimal(row[4], precision: 4) : .zero
    let confirmedForexGross = foreign ? try directaDecimal(confirmed[1], precision: 4) : .zero
    // The stated execution price is rounded. Both amount lines include the market value.
    guard price > 0, price == (try directaDecimal(confirmed[3], precision: 10)), gross == (try directaDecimal(confirmed[2])),
        forexGross == confirmedForexGross, !foreign || forexGross > 0
    else { throw directaError("Ausführungszeile und ausgewiesener Kurswert sind widersprüchlich.") }
    _ = try directaDate(row[7])
    return DirectaExecution(date: try directaDate(row[1], time: row[2]),
        shares: try directaDecimal(row[3], precision: 8), gross: gross, forexGross: forexGross)
}

private func directaCosts(_ lines: [String], buy: Bool, foreign: Bool, trade: DirectaExecution) throws
    -> (fee: Decimal, total: Decimal, rate: Decimal?) {
    let fees = lines.filter { $0.hasPrefix("Commissioni:") }
    let totals = lines.filter { $0.hasPrefix("Totale a Vs.") }
    let fx = lines.filter { $0.hasPrefix("=C/") }
    guard fees.count <= 1, totals.count == 1 else {
        throw directaError("Provision oder Kontobetrag fehlen oder sind mehrdeutig.")
    }
    let feeRow = fees.first ?? "Commissioni:"
    let direction = buy ? "Debito" : "Credito"
    if foreign {
        guard let fee = regexFirst(feeRow, "^Commissioni: (\(directaForeign)) (\(directaMoney))\\*$"),
            let total = regexFirst(totals[0], "^Totale a Vs\\. Debito : (\(directaForeign)) (\(directaMoney))$"),
            fx.count == 1, let exchange = regexFirst(fx[0], "^=C/\\$= (\(directaNumber))$")
        else { throw directaError("Die Fremdwährungsspalten oder der USD-Wechselkurs fehlen.") }
        let foreignFee = try directaDecimal(fee[1], precision: 4)
        let euroFee = try directaDecimal(fee[2])
        let quote = try directaDecimal(exchange[1], precision: 10)
        guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000,
            trade.forexGross + foreignFee == (try directaDecimal(total[1], precision: 4)),
            rounded(rounded(trade.forexGross) / quote) == trade.gross, rounded(foreignFee / quote) == euroFee
        else { throw directaError("Wechselkurs, Fremdwährungsspalten und EUR-Beträge stimmen nicht überein.") }
        // PP computes the inverse exchange rate to ten decimal places using HALF_DOWN.
        let inverse = 1 / quote
        let truncated = rounded(inverse, scale: 10, mode: .down)
        let half = Decimal(string: "0.00000000005")!
        let rate = inverse - truncated > half ? truncated + half * 2 : truncated
        return (euroFee, try directaDecimal(total[2]), rate)
    }
    let sign = buy ? "" : "-"
    guard let total = regexFirst(totals[0], "^Totale a Vs\\. \(direction) (\(directaMoney))$"), fx.isEmpty,
        let fee = regexFirst(feeRow, "^Commissioni:(?: \(sign)(\(directaMoney)))?$")
    else { throw directaError("Provision oder Kontobetrag passen nicht zur Geschäftsart.") }
    return (fee[1].isEmpty ? .zero : try directaDecimal(fee[1]), try directaDecimal(total[1]), nil)
}

private func directaTax(_ lines: [String], buy: Bool) throws -> Decimal {
    let withheld = lines.filter { $0.hasPrefix("Ritenuta:") }
    let gain = lines.filter { $0.hasPrefix("Capital Gain") }
    guard withheld.allSatisfy({ $0 == "Ritenuta:" }), withheld.count <= 1, gain.count <= 1 else {
        throw directaError("Der ausgewiesene Steuerabzug ist nicht eindeutig belegt.")
    }
    guard let row = gain.first, row != "Capital Gain" else { return .zero }
    guard !buy, let tax = regexFirst(row, "^Capital Gain \\* -(\(directaMoney))(?: \(directaNumber))?$") else {
        throw directaError("Die Kapitalertragsteuer passt nicht zur Geschäftsart.")
    }
    return try directaDecimal(tax[1])
}

private func directaDate(_ value: String, time: String = "") throws -> String {
    let date = value.count == 9 ? "0" + value : value
    return try importDate(date + (time.isEmpty ? "" : " " + time))
}

private func directaDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func directaField(_ lines: [String], _ pattern: String, _ label: String) throws -> [String] {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count == 1 else { throw directaError("\(label) fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func directaError(_ reason: String) -> PortfolioIOError {
    .invalid("Directa SIM: " + reason)
}
