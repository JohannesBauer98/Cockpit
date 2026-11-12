import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on LGTBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let lgtSource = "LGT Bank AG"
private let lgtDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let lgtWrittenDay = #"[0-9]{1,2}\. [A-Za-zäöüÄÖÜ]+ [0-9]{4}"#
private let lgtNumber = #"(?:[0-9]{1,3}(?:['’ ][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let lgtISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let lgtTradeHeader = #"^Abrechnung (Kauf|Verkauf|Zeichnung)(?: .+?)? Portfolio: \S+$"#
private let lgtIncomeHeader = #"^Barausschüttung Portfolio: \S+$"#

func isLGTBankDocument(_ raw: String) -> Bool {
    raw.contains("LGT Bank")
        && !lgtMatches(lgtText(raw), #"^LGT Bank(?: \(Schweiz\))? AG$"#).isEmpty
}

func parseLGTBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: lgtSource)
    do {
        let text = lgtText(raw)
        let trade = try lgtOptional(text, lgtTradeHeader, "Handelsabrechnung")
        let income = try lgtOptional(text, lgtIncomeHeader, "Barausschüttung")
        guard (trade != nil) != (income != nil) else {
            throw lgtInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        if let trade {
            try parseLGTTrade(text, header: trade, context: context, result: &result)
        } else {
            try parseLGTIncome(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: lgtSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func lgtText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

private func lgtInvalid(_ message: String) -> PortfolioIOError {
    .invalid("LGT Bank AG: " + message)
}

private func lgtMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func lgtOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = lgtMatches(text, pattern)
    guard rows.count <= 1 else { throw lgtInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func lgtOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try lgtOptional(text, pattern, label) else {
        throw lgtInvalid("\(label) fehlt.")
    }
    return row
}

private func lgtDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

private func lgtWrittenDate(_ value: String) throws -> String {
    let row = try lgtOne(value, #"^([0-9]{1,2})\. ([A-Za-zäöüÄÖÜ]+) ([0-9]{4})$"#, "Datum")
    let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli",
                  "August", "September", "Oktober", "November", "Dezember"]
    guard let month = months.firstIndex(of: row[2]), let day = Int(row[1]) else {
        throw lgtInvalid("Ausgeschriebenes Datum ist ungültig.")
    }
    return try importDate(String(format: "%@-%02d-%02d", row[3], month + 1, day))
}

private func lgtSecurity(
    name: String, isin: String, wkn: String?, currency: String, context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let all = context.existingSecurities + result.securities
    let byISIN = all.filter { $0.isin == isin }
    let matches = byISIN.isEmpty && wkn != nil ? all.filter { $0.wkn == wkn } : byISIN
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    if let existing = candidates.first {
        // LGT prints the WKN on trade statements and the Valor on dividend statements.
        guard candidates.count == 1, existing.currency == currency, existing.isin == nil || existing.isin == isin else {
            throw lgtInvalid("ISIN, Wertpapierkennung oder Währung widerspricht dem Bestand.")
        }
        return existing
    }
    let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: currency,
                            isin: isin, wkn: wkn, feed: "MANUAL")
    result.securities.append(security)
    return security
}

private func lgtCosts(
    _ text: String, currency: String, negative: Bool, dividendGross: Decimal? = nil
) throws -> [TransactionUnit] {
    let labels = [(#"Eidg\. Umsatzabgabe"#, "TAX"), ("Verrechnungssteuer", "TAX"), ("Quellensteuer", "TAX"),
                  ("Courtage", "FEE"), (".+ Meldegebühr", "FEE"), (".+ Börsengebühr", "FEE"),
                  ("Broker Kommission", "FEE")]
    return try labels.compactMap { label, type in
        let markers = lgtMatches(text, "^\(label)(?: |$)")
        guard !markers.isEmpty else { return nil }
        let row = try lgtOne(
            text, "^\(label) +(?:([0-9]+) % +)?([A-Z]{3}) +(-?\(lgtNumber))$", label)
        let signed = try lgtDecimal(row[3])
        guard markers.count == 1, row[2] == currency, signed == 0 || (signed < 0) == negative else {
            throw lgtInvalid("Währung oder Vorzeichen einer Steuer oder Gebühr widerspricht der Abrechnung.")
        }
        if let dividendGross, !row[1].isEmpty {
            let percent = try lgtDecimal(row[1])
            guard percent <= 100, abs(rounded(dividendGross * percent / 100) - abs(signed)) <= Decimal(string: "0.01")! else {
                throw lgtInvalid("Steuersatz und Steuerbetrag widersprechen einander.")
            }
        }
        return TransactionUnit(type: type, amount: decimalString(abs(signed)), currency: currency)
    }
}

private func lgtOrderReference(_ text: String) throws -> String? {
    try lgtOptional(text, #"^(Auftragsnummer: [0-9]+)(?: |$)"#, "Auftragsnummer")?[1]
}

private func parseLGTTrade(
    _ text: String, header: [String], context: ImportContext, result: inout ImportPreview
) throws {
    let lines = text.components(separatedBy: "\n")
    guard let start = lines.firstIndex(of: header[0]),
          let end = lines[start...].firstIndex(where: { regexFirst($0, "^Valuta \(lgtDay)$") != nil }) else {
        throw lgtInvalid("Valuta der Handelsabrechnung fehlt.")
    }
    // The appendix with execution details may have its own order number.
    let block = lines[start...end].joined(separator: "\n")
    let buy = header[1] != "Verkauf"
    let title = try lgtOne(block, #"^Titel ([^\n]+)\n([^\n]+)$"#, "Wertpapiername")
    let isin = try lgtOne(block, "^ISIN (\(lgtISIN))$", "ISIN")[1]
    let wkn = try lgtOptional(block, #"^Wertpapierkennnummer ([A-Z0-9]{6})$"#, "Wertpapierkennnummer")?[1]
    let valor = try lgtOptional(block, #"^(Valorennummer [A-Z0-9]{5,9})$"#, "Valor")?[1]
    if (wkn == nil && !lgtMatches(block, #"^Wertpapierkennnummer\b"#).isEmpty)
        || (valor == nil && !lgtMatches(block, #"^Valorennummer\b"#).isEmpty) {
        throw lgtInvalid("Wertpapierkennnummer oder Valor ist ungültig.")
    }
    let shares = try lgtOne(block, "^Anzahl (\(lgtNumber)) Stück$", "Stückzahl")[1]
    let gross = try lgtOne(block, "^Kurswert ([A-Z]{3}) (\(lgtNumber))$", "Kurswert")
    let quote = try lgtOne(block, "^Kurs ([A-Z]{3}) (\(lgtNumber))$", "Kurs")
    let settlement = try lgtOne(
        block, "^(Belastung|Gutschrift) ([A-Z]{3}) .+ ([A-Z]{3}) (\(lgtNumber))$",
        "Kontobuchung")
    let currency = settlement[3]
    let amount = try lgtDecimal(settlement[4])
    let quantity = try lgtDecimal(shares, precision: 8)
    let value = try lgtDecimal(gross[2])
    let price = try lgtDecimal(quote[2], precision: 8)
    guard (settlement[1] == "Belastung") == buy, amount > 0, quantity > 0, price > 0,
          settlement[2] == currency, gross[1] == currency, quote[1] == currency,
          rounded(quantity * price) == value else {
        throw lgtInvalid("Stückzahl, Kurs, Handelsrichtung und Kontowährung stimmen nicht überein.")
    }
    let units = try lgtCosts(block, currency: currency, negative: !buy)
    let costs = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard amount == value + (buy ? costs : -costs) else {
        throw lgtInvalid("Kurswert, Gebühren und Steuern widersprechen der Kontobuchung.")
    }
    let date = try lgtTradeDate(block, subscription: header[1] == "Zeichnung")
    let valuta = try importDate(String(lines[end].dropFirst("Valuta ".count)))
    guard date.prefix(10) <= valuta.prefix(10) else { throw lgtInvalid("Handel liegt nach der Valuta.") }
    let notes = [try lgtOrderReference(block), valor].compactMap { $0 }
    let security = try lgtSecurity(
        name: title[1] + " " + title[2], isin: isin, wkn: wkn, currency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(amount),
        currency: currency, shares: decimalString(quantity), securityID: security.id, units: units,
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
}

private func lgtTradeDate(_ text: String, subscription: Bool) throws -> String {
    if let row = try lgtOptional(
        text, "^Abschlussdatum (\(lgtDay))(?: ([0-9]{2}:[0-9]{2}:[0-9]{2}))?$", "Abschlussdatum")
    {
        return try importDate(row[1] + (row[2].isEmpty ? "" : " " + row[2]))
    }
    guard subscription else { throw lgtInvalid("Abschlussdatum fehlt.") }
    let row = try lgtOne(text, "^Zeichnungstag(?: \\(NAV\\))? (\(lgtDay))$", "Zeichnungstag")
    return try importDate(row[1])
}

private func parseLGTIncome(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let position = try lgtOne(
        text, "^Stand Ihres Depots am (\(lgtWrittenDay)):\\n(\(lgtNumber)) ([^\\n]+)\\n([^\\n]+)\\nISIN: (\(lgtISIN)), Valoren-Nr\\.: ([A-Z0-9]{5,9})$",
        "Depotposition")
    let gross = try lgtOne(text, "^Betrag ([A-Z]{3}) (\(lgtNumber))$", "Bruttoausschüttung")
    let net = try lgtOne(text, "^Netto ([A-Z]{3}) (\(lgtNumber))$", "Nettoausschüttung")
    let settlement = try lgtOne(text, "^Zu Ihren Gunsten ([A-Z]{3}) (\(lgtNumber))$", "Kontogutschrift")
    let quote = try lgtOne(text, "^Ausschüttung ([A-Z]{3}) (\(lgtNumber))$", "Ausschüttung je Stück")
    let currency = net[1]
    let amount = try lgtDecimal(net[2])
    let quantity = try lgtDecimal(position[2], precision: 8)
    let value = try lgtDecimal(gross[2])
    let price = try lgtDecimal(quote[2], precision: 8)
    guard quantity > 0, amount > 0, price > 0, gross[1] == currency, settlement[1] == currency, quote[1] == currency,
          try lgtDecimal(settlement[2]) == amount, rounded(quantity * price) == value else {
        throw lgtInvalid("Stückausschüttung, Bruttowert und Gutschrift widersprechen einander.")
    }
    let units = try lgtCosts(text, currency: currency, negative: true, dividendGross: value)
    guard amount == value - units.reduce(.zero, { $0 + decimalValue($1.amount) }) else {
        throw lgtInvalid("Ausschüttung und Steuerabzug widersprechen der Gutschrift.")
    }
    let valuation = try lgtOne(text, "^Valuta (\(lgtWrittenDay))$", "Valuta")[1]
    let date = try lgtWrittenDate(valuation)
    let rawEx = try lgtOptional(text, "^Ex-Datum (\(lgtWrittenDay))$", "Ex-Tag")?[1]
    let exDate = try rawEx.map { try lgtWrittenDate($0) }
    guard try lgtWrittenDate(position[1]) <= date, (exDate ?? date) <= date else {
        throw lgtInvalid("Depotstichtag oder Ex-Tag liegt nach der Gutschrift.")
    }
    let incomeType = try lgtOptional(text, #"^Ausschüttungsart (.+)$"#, "Ausschüttungsart")?[1]
    let notes = [try lgtOrderReference(text), incomeType].compactMap { $0 }
    let security = try lgtSecurity(
        name: position[3] + " " + position[4], isin: position[5], wkn: position[6],
        currency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount),
        currency: currency, shares: decimalString(quantity), securityID: security.id, units: units,
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
    result.transactions[result.transactions.count - 1].exDate = exDate
}
