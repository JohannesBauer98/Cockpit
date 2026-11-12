import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: HelloBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let helloSource = "Hello Bank"
private let helloNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,(?:[0-9]+|--))?"#
private let helloRate = "(" + helloNumber + "|,[0-9]+)"
private let helloDay = #"([0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4})"#
private let helloMoney = "(-?" + helloNumber + ") ([A-Z]{3})"
private let helloOperation = #"^Gesch[äÄ]ftsart: (Kauf|Verkauf|Kauf aus Dauerauftrag|Ertrag|Freier Erhalt)$"#

private struct HelloBankFX {
    let quote: Decimal
    let date: String
    let foreign: String
    let settlement: String

    var rate: Decimal { rounded(1 / quote, scale: 10) }

    func unit(_ type: String, foreignAmount: Decimal) -> TransactionUnit {
        TransactionUnit(type: type, amount: decimalString(rounded(foreignAmount * rate)), currency: settlement,
            forexAmount: decimalString(foreignAmount), forexCurrency: foreign, exchangeRate: decimalString(rate))
    }
}

private let helloChargeTypes: [(label: String, type: String)] = [
    (#"Kapitalertragss?teuer"#, "TAX"),
    ("KESt Ausländische Dividende", "TAX"),
    ("Quellensteuer US-Emittent", "TAX"),
    ("Quellensteuer", "TAX"),
    ("Umsatzsteuer", "TAX"),
    ("Fremde Spesen", "FEE"),
    ("Eigene Spesen", "FEE"),
    ("Inkassoprovision", "FEE"),
    ("Grundgebühr", "FEE"),
]

func isHelloBankDocument(_ raw: String) -> Bool {
    (raw.contains("Hellobank BNP Paribas Austria") || raw.contains("Hello bank!"))
        && (raw.contains("Geschäftsart:") || raw.contains("GeschÄftsart:"))
}

func parseHelloBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isHelloBankDocument(raw) else { throw helloError("Absender oder Belegtyp fehlt.") }
        let lines = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: "\u{00a0}", with: " ").trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let fields = lines.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let operations = fields.indices.filter { fields[$0].hasPrefix("Geschäftsart:") || fields[$0].hasPrefix("GeschÄftsart:") }
        guard operations.count == 1, let start = operations.first, let kind = regexFirst(fields[start], helloOperation),
              !fields.contains(where: { regexFirst($0, #"(?i)^Storno\b"#) != nil }) else {
            throw helloError("Geschäftsart ist nicht eindeutig oder benötigt eine Originalbuchung.")
        }
        let titles = fields.indices.filter { fields[$0].hasPrefix("Titel:") }
        guard titles.count == 1, let title = titles.first, title > start, title + 1 < lines.count,
              let identity = regexFirst(lines[title], #"^Titel: +([A-Z]{2}[A-Z0-9]{9}[0-9]) +(.+)$"#),
              !fields[title + 1].contains(":") else {
            throw helloError("ISIN oder Wertpapierbezeichnung ist nicht eindeutig.")
        }
        let name = identity[2] + " " + lines[title + 1]
        let body = Array(fields.dropFirst(start + 1))
        var preview = ImportPreview(source: helloSource)
        if kind[1] == "Freier Erhalt" {
            try helloDelivery(body, isin: identity[1], name: name, context: context, preview: &preview)
        } else {
            try helloTradeOrDividend(body, kind: kind[1], isin: identity[1], name: name, context: context, preview: &preview)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: helloSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func helloError(_ message: String) -> PortfolioIOError { .invalid("Hello Bank: " + message) }

private func helloValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    let number = raw.hasPrefix(",") ? "0" + raw : raw
    return decimalValue(try importNumber(number.replacingOccurrences(of: ",--", with: ",00"), locale: "de", precision: precision))
}

private func helloDate(_ raw: String, time: String = "") throws -> String {
    let parts = raw.split(separator: ".")
    guard parts.count == 3, let day = Int(parts[0]), let month = Int(parts[1]), let year = Int(parts[2]) else {
        throw helloError("Ungültiges Buchungsdatum.")
    }
    return try importDate(String(format: "%04d-%02d-%02d", year, month, day) + (time.isEmpty ? "" : "T" + time))
}

private func helloMatch(_ rows: [String], _ pattern: String, _ label: String) throws -> (index: Int, values: [String]) {
    let matches = rows.enumerated().compactMap { index, row in regexFirst(row, pattern).map { (index, $0) } }
    guard matches.count == 1, let found = matches.first else { throw helloError(label + " fehlt oder ist mehrfach ausgewiesen.") }
    return found
}

private func helloOptionalDate(_ rows: [String], prefix: String) throws -> String? {
    let candidates = rows.filter { $0.hasPrefix(prefix) }
    guard !candidates.isEmpty else { return nil }
    let row = try helloMatch(candidates, "^" + prefix + " " + helloDay + "$", prefix)
    guard candidates.count == 1 else { throw helloError(prefix + " ist mehrfach ausgewiesen.") }
    return try helloDate(row.values[1])
}

private func helloSecurity(isin: String, name: String, currency: String, context: ImportContext,
    preview: inout ImportPreview) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard security.isin == isin, security.currency == currency else {
        throw helloError("ISIN oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    return security
}

private func helloDelivery(_ rows: [String], isin: String, name: String, context: ImportContext,
    preview: inout ImportPreview) throws {
    let qty = try helloMatch(rows, "^Zugang: (" + helloNumber + ") Stk$", "Zugang").values
    let dated = try helloMatch(rows, "^Kassatag: " + helloDay + "$", "Kassatag").values
    let basis = try helloMatch(rows, "^steuerlicher Anschaffungswert: " + helloMoney + "$", "Anschaffungswert").values
    let date = try helloDate(dated[1])
    let shares = try helloValue(qty[1], precision: 8)
    let amount = try helloValue(basis[1])
    guard shares > 0, amount >= 0, !rows.contains(where: { $0.hasPrefix("Zu Lasten ") || $0.hasPrefix("Zu Gunsten ") }) else {
        throw helloError("Freier Erhalt enthält keine eindeutige Stückzahl, Bewertung oder Buchungsrichtung.")
    }
    if let trade = try helloOptionalDate(rows, prefix: "Schlusstag:"), trade > date {
        throw helloError("Der Schlusstag liegt nach dem Kassatag.")
    }
    let security = try helloSecurity(isin: isin, name: name, currency: basis[2], context: context, preview: &preview)
    try appendImportTransaction(&preview, context, type: "DELIVERY_INBOUND", date: date, amount: decimalString(amount),
        currency: basis[2], shares: decimalString(shares), securityID: security.id)
}

private func helloTradeOrDividend(_ rows: [String], kind: String, isin: String, name: String,
    context: ImportContext, preview: inout ImportPreview) throws {
    let isDividend = kind == "Ertrag"
    let buy = !isDividend && kind != "Verkauf"
    let direction = buy ? "Zugang: " : "Abgang: "
    let quantityPrefix = isDividend ? "^(?:Abgang: )?" : "^" + direction
    let qty = try helloMatch(rows, quantityPrefix + "(" + helloNumber + ") Stk(?: Teilausführung)?$", "Stückzahl").values
    let grossRow = try helloMatch(rows, (isDividend ? "^Bruttoertrag: " : "^Kurswert: ") + helloMoney + "$", "Bruttobetrag")
    let price = try helloMatch(Array(rows[..<grossRow.index]), (isDividend ? "^(?:Dividende|Ertrag): " : "^Kurs: ")
        + helloMoney + "$", "Kurs").values
    let netRow = try helloMatch(rows, "^(Zu Lasten|Zu Gunsten) IBAN .+ " + helloMoney + "$", "Nettobetrag")
    let valueDay = try helloMatch(rows, "^Valuta " + helloDay + "$", "Valuta")
    let valueDate = try helloDate(valueDay.values[1])
    let shares = try helloValue(qty[1], precision: 8)
    let unitPrice = try helloValue(price[1], precision: 12)
    let gross = try helloValue(grossRow.values[1])
    let net = try helloValue(netRow.values[2])
    let foreign = grossRow.values[2]
    let settlement = netRow.values[3]
    guard grossRow.index < netRow.index, netRow.index < valueDay.index, settlement == "EUR", price[2] == foreign,
          shares > 0, unitPrice > 0, buy ? gross < 0 && net < 0 : gross > 0 && net > 0,
          netRow.values[1] == (buy ? "Zu Lasten" : "Zu Gunsten"),
          rounded(shares * unitPrice) == abs(gross) else {
        throw helloError("Stückzahl, Kurs, Bruttobetrag und Buchungsrichtung passen nicht zusammen.")
    }
    let date: String
    let exDate: String?
    if isDividend {
        date = valueDate
        exDate = try helloOptionalDate(rows, prefix: "Extag:")
        let record = try helloOptionalDate(rows, prefix: "Record-Tag:")
        guard exDate.map({ $0 <= date }) != false, record.map({ $0 <= date }) != false else {
            throw helloError("Ausschüttungs- oder Stichtagsdatum widerspricht der Valuta.")
        }
        if let exDate, let record, exDate > record {
            throw helloError("Der Ex-Tag liegt nach dem Stichtag.")
        }
    } else {
        let trade = try helloMatch(rows, "^Handelszeit: " + helloDay + #"(?: um ([0-9]{2}:[0-9]{2}:[0-9]{2}) Uhr)?$"#, "Handelszeit").values
        date = try helloDate(trade[1], time: trade[2])
        exDate = nil
        guard date.prefix(10) <= valueDate.prefix(10) else { throw helloError("Der Handelstag liegt nach der Valuta.") }
        if let closing = try helloOptionalDate(rows, prefix: "Schlusstag:"), closing.prefix(10) != date.prefix(10) {
            throw helloError("Handelszeit und Schlusstag widersprechen sich.")
        }
    }
    let detail = rows[(grossRow.index + 1)..<netRow.index]
    let ledger = try helloLedger(detail, gross: gross, foreign: foreign, net: net, settlement: settlement, valueDate: valueDate)
    let references = rows.dropFirst(netRow.index + 1).filter { $0.hasPrefix("Devisenkurs:") }
    if !references.isEmpty {
        let footer = try helloMatch(references, "^Devisenkurs: " + helloRate + " \\(" + helloDay + "\\)$", "Devisenkursreferenz").values
        guard let fx = ledger.fx, references.count == 1, try helloValue(footer[1], precision: 12) == fx.quote,
              try helloDate(footer[2]) == fx.date else {
            throw helloError("Die Devisenkursreferenz widerspricht der Abrechnung.")
        }
    }
    let grossUnit = ledger.fx?.unit("GROSS_VALUE", foreignAmount: abs(gross))
    let localGross = grossUnit.map { decimalValue($0.amount) } ?? abs(gross)
    let totalCosts = ledger.charges.reduce(Decimal(0)) { $0 + decimalValue($1.amount) }
    guard abs(net) == (buy ? localGross + totalCosts : localGross - totalCosts) else {
        throw helloError("Brutto, Steuern, Spesen und Netto stimmen nicht überein.")
    }
    let security = try helloSecurity(isin: isin, name: name, currency: foreign, context: context, preview: &preview)
    let type = isDividend ? "DIVIDENDS" : (buy ? "BUY" : "SELL")
    try appendImportTransaction(&preview, context, type: type, date: date, amount: decimalString(abs(net)),
        currency: settlement, shares: decimalString(shares), securityID: security.id,
        units: (grossUnit.map { [$0] } ?? []) + ledger.charges)
    if let exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
}

private struct HelloBankCharge {
    let amount: Decimal
    let currency: String
}

private func helloLedger(_ rows: ArraySlice<String>, gross: Decimal, foreign: String, net: Decimal, settlement: String,
    valueDate: String) throws -> (fx: HelloBankFX?, charges: [TransactionUnit]) {
    let conversion = "^Devisenkurs: " + helloRate + " \\(" + helloDay + "\\) " + helloMoney + "$"
    var currency = foreign
    var balance = gross
    var fx: HelloBankFX?
    var costs: [Int: HelloBankCharge] = [:]
    for line in rows {
        if let row = regexFirst(line, conversion) {
            let quote = try helloValue(row[1], precision: 12)
            let date = try helloDate(row[2])
            let amount = try helloValue(row[3])
            let target = row[4]
            guard quote > 0, date <= valueDate, foreign != settlement,
                  fx.map({ $0.quote == quote && $0.date == date }) != false,
                  (currency == foreign && target == settlement) || (currency == settlement && target == foreign) else {
                throw helloError("Devisenkurs, Währungspaar oder Datum widerspricht der Valuta.")
            }
            let converted = currency == foreign ? balance / quote : balance * quote
            guard abs(rounded(converted) - amount) <= Decimal(1) / 100 else {
                throw helloError("Devisenkurs und umgerechneter Zwischenbetrag stimmen nicht überein.")
            }
            fx = HelloBankFX(quote: quote, date: date, foreign: foreign, settlement: settlement)
            balance = amount
            currency = target
        } else if let subtotal = regexFirst(line, "^" + helloMoney + "$") {
            guard subtotal[2] == currency, try helloValue(subtotal[1]) == balance else {
                throw helloError("Zwischenbetrag stimmt nicht mit den Buchungen überein.")
            }
        } else {
            let charge = helloChargeTypes.indices.lazy.compactMap { index in
                regexFirst(line, "^" + helloChargeTypes[index].label + ": " + helloMoney + "$").map { (index, $0) }
            }.first
            guard let (index, row) = charge, costs[index] == nil, row[2] == currency else {
                throw helloError("Steuer, Spesen oder Zwischenbetrag ist nicht eindeutig ausgewiesen.")
            }
            let value = try helloValue(row[1])
            guard value <= 0 else { throw helloError("Eine Steuer oder Gebühr hat ein ungültiges Vorzeichen.") }
            costs[index] = HelloBankCharge(amount: -value, currency: row[2])
            balance += value
        }
    }
    guard balance == net, currency == settlement, foreign == settlement || fx != nil else {
        throw helloError("Zwischenbeträge und Nettobuchung stimmen nicht überein.")
    }
    let units = try costs.sorted { $0.key < $1.key }.map { index, cost -> TransactionUnit in
        let type = helloChargeTypes[index].type
        if cost.currency == settlement {
            return TransactionUnit(type: type, amount: decimalString(cost.amount), currency: settlement)
        }
        guard let fx, cost.currency == foreign else { throw helloError("Für Fremdwährungskosten fehlt ein Devisenkurs.") }
        return fx.unit(type, foreignAmount: cost.amount)
    }
    return (fx, units)
}
