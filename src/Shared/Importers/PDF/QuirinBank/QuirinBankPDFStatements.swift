import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements and quarterly reports based on QuirinBankAGPDFExtractor in PP 0.90.0.
import Foundation
import PortfolioCore

private struct QuirinStatementRow {
    let prefix: String
    let valueDate: String
    let amount: Decimal
    let currency: String
}

private struct QuirinStatementEntry {
    let rank: Int
    let type: String
    let note: String

    init(_ rank: Int, _ type: String, _ label: String, _ reference: String) {
        self.rank = rank
        self.type = type
        self.note = label + " | Ref.-Nr.: " + reference.trimmingCharacters(in: .whitespaces)
    }
}

private let quirinLooseDay = #"[0-9] ?[0-9] ?\. ?[0-9] ?[0-9] ?\. ?[0-9] ?[0-9] ?[0-9] ?[0-9]"#
private let quirinKnownStatementLabel =
    #"^(?:Kontoübertrag|Sammelgutschrift|Interne Buchung|Überweisungsgutschrift Inland|Rücküberweisung Inland|Überweisungsauftrag,|Steuerbuchung Abgeltungsteuer,|Steueroptimierung|Vermögensverwaltungshonorar|Flatrate,|Volumen Fee,|[0-9]+ Bestandsprovision,|Honorar,|Rückvergütung Bestand|Haben-Zinsen Kontoabschluss,)"#

func parseQuirinStatement(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let lines = text.components(separatedBy: "\n")
    let rowPattern = "^(.+?) +(\(quirinLooseDay)) +(\(quirinLooseDay)) +(-? *\(quirinNumber)) *([A-Z]{3})$"
    let rows: [(Int, QuirinStatementRow)] = try lines.enumerated().compactMap { index, line in
        guard let row = regexFirst(line, rowPattern) else {
            if regexFirst(line, quirinKnownStatementLabel) != nil {
                throw quirinInvalid("Eine Buchungszeile ist unvollständig.")
            }
            return nil
        }
        _ = try quirinStatementDate(row[2])
        return try (index, QuirinStatementRow(
            prefix: row[1], valueDate: quirinStatementDate(row[3]),
            amount: quirinDecimal(row[4]), currency: row[5]))
    }
    let opening = try quirinOne(text, "^letzter Auszug.*alter Saldo:? +(-? *\(quirinNumber)) *([A-Z]{3})$",
                                "Anfangssaldo")
    let closing = try quirinOne(text, "^Limit.* (?:neuer )?[Ss]aldo:? +(-? *\(quirinNumber)) *([A-Z]{3})$",
                                "Schlusssaldo")
    let currency = opening[2]
    guard closing[2] == currency, rows.allSatisfy({ $0.1.currency == currency }),
          context.accountCurrency == nil || context.accountCurrency == currency else {
        throw quirinInvalid("Kontowährung oder Zeilenwährung weicht ab.")
    }
    let initial = try quirinDecimal(opening[1])
    let final = try quirinDecimal(closing[1])
    var total: Decimal = 0
    var excluded = 0
    var parsed: [(Int, QuirinStatementRow, QuirinStatementEntry)] = []
    for (ordinal, indexed) in rows.enumerated() {
        try Task.checkCancellation()
        let (index, row) = indexed
        let next = ordinal + 1 < rows.count ? rows[ordinal + 1].0 : lines.endIndex
        let details = lines[(index + 1)..<min(index + 5, next)].joined(separator: "\n")
        total += row.amount
        if let item = try quirinStatementEntry(row, details: details) {
            parsed.append((index, row, item))
        } else {
            excluded += 1
        }
    }
    guard !parsed.isEmpty else { throw quirinInvalid("Kontoauszug enthält keine übernehmbaren Kontobuchungen.") }
    // The original parser processes transaction types in this order.
    for (_, row, item) in parsed.sorted(by: { ($0.2.rank, $0.0) < ($1.2.rank, $1.0) }) {
        try appendImportTransaction(
            &result, context, type: item.type, date: row.valueDate, amount: decimalString(abs(row.amount)),
            currency: currency, note: item.note)
    }
    if excluded > 0 {
        result.warnings.append("Quirin Privatbank AG: \(excluded) Umsatzzeilen benötigen Einzelabrechnungen oder eine manuelle Prüfung.")
    }
    if initial + total != final {
        result.warnings.append("Quirin Privatbank AG: Die erkannten Umsätze stimmen nicht mit den angegebenen Salden überein.")
    }
    let iban = Set(quirinMatches(text, #"^[^ \n]+ +(DE[0-9]{20})$"#).map { $0[1] })
    if iban.count > 1 {
        result.warnings.append("Quirin Privatbank AG: Mehrere Kontokennungen im Beleg. Bitte das Zielkonto prüfen.")
    }
}

private func quirinStatementDate(_ value: String) throws -> String {
    try importDate(value.replacingOccurrences(of: " ", with: ""))
}

private func quirinStatementEntry(_ row: QuirinStatementRow, details: String) throws -> QuirinStatementEntry? {
    let label = row.prefix
    let credit = row.amount > 0
    let debit = row.amount < 0
    let deposit = #"^(?:Kontoübertrag [0-9]+|Sammelgutschrift|Interne Buchung|Überweisungsgutschrift Inland)$"#
    if regexFirst(label, deposit) != nil, credit {
        return try QuirinStatementEntry(0, "DEPOSIT", label, quirinStandaloneReference(details))
    }
    if label == "Rücküberweisung Inland", debit {
        return try QuirinStatementEntry(1, "REMOVAL", label, quirinStandaloneReference(details))
    }
    if label == "Steueroptimierung", credit || debit {
        return try QuirinStatementEntry(
            credit ? 3 : 5, credit ? "TAX_REFUND" : "TAXES", label, quirinStandaloneReference(details))
    }
    if label.hasPrefix("Vermögensverwaltungshonorar"), debit {
        return try QuirinStatementEntry(6, "FEES", "Vermögensverwaltungshonorar", quirinStandaloneReference(details))
    }
    if let row = regexFirst(label, "^[0-9]+ Bestandsprovision, +(\(quirinDay) - \(quirinDay)),$"), credit {
        let isin = try quirinOne(details, "^(\(quirinISIN))(?: |$)", "ISIN der Bestandsprovision")[1]
        return try QuirinStatementEntry(
            9, "FEES_REFUND", "Bestandsprovision \(isin) \(row[1])", quirinStandaloneReference(details))
    }
    let inline = regexFirst(label, #"^(.+?), +R *ef: *(.+)$"#)
    if let inline {
        return try quirinInlineStatementEntry(inline[1], reference: inline[2], credit: credit, debit: debit, details: details)
    }
    if regexFirst(label, quirinKnownStatementLabel) != nil {
        throw quirinInvalid("Buchungsart, Referenz oder Vorzeichen ist uneindeutig.")
    }
    return nil
}

private func quirinStandaloneReference(_ details: String) throws -> String {
    try quirinOne(details, #"^Ref\.: +(.+)$"#, "Umsatzreferenz")[1]
}

private func quirinInlineStatementEntry(
    _ label: String, reference: String, credit: Bool, debit: Bool, details: String
) throws -> QuirinStatementEntry? {
    switch label {
    case "Überweisungsauftrag" where debit:
        return QuirinStatementEntry(1, "REMOVAL", label, reference)
    case "Steuerbuchung Abgeltungsteuer":
        // The remaining tax lines belong to a securities statement.
        guard credit || debit, !quirinMatches(details, #"^Steuern auf Kontoabschluss\b"#).isEmpty else { return nil }
        return QuirinStatementEntry(debit ? 2 : 4, debit ? "TAXES" : "TAX_REFUND", label, reference)
    case "Flatrate", "Volumen Fee":
        guard debit else { throw quirinInvalid("Kontogebühr hat ein ungültiges Vorzeichen.") }
        let period = try quirinOne(details, "^Gebühren.* (\(quirinDay) - \(quirinDay))(?: .*)?$", "Gebührenzeitraum")
        return QuirinStatementEntry(label == "Flatrate" ? 7 : 8, "FEES", label + " Gebühren " + period[1], reference)
    case "Honorar" where debit:
        let period = try quirinOne(details, #"^Honorar: *(.*?/[0-9]{4}) .*"#, "Honorarzeitraum")[1]
        return QuirinStatementEntry(10, "FEES", label + " " + period, reference)
    case "Haben-Zinsen Kontoabschluss" where credit:
        return QuirinStatementEntry(12, "INTEREST", label, reference)
    default:
        if label.hasPrefix("Rückvergütung Bestand"), credit {
            let isin = try quirinOne(details, "^Bestand (\(quirinISIN))(?: |$)", "ISIN der Rückvergütung")[1]
            return QuirinStatementEntry(11, "FEES_REFUND", String(label.dropFirst("Rückvergütung ".count)) + " " + isin, reference)
        }
        if regexFirst(label + ",", quirinKnownStatementLabel) != nil {
            throw quirinInvalid("Buchungsart und Vorzeichen widersprechen einander.")
        }
        return nil
    }
}

func parseQuirinQuarterly(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let lines = text.components(separatedBy: "\n")
    let rowStart = "^\(quirinISIN) .+ \(quirinDay) (?:Kauf|Verkauf)(?: |$)"
    let rowPattern = "^(\(quirinISIN)) (.+) (\(quirinDay)) (Kauf|Verkauf) (-?\(quirinNumber)) ST " +
        "\(quirinNumber) ([A-Z]{3}) (-?\(quirinNumber)) ([A-Z]{3}) (-?\(quirinNumber)) ([A-Z]{3}) " +
        "(-?\(quirinNumber)) ([A-Z]{3})$"
    let tailPattern = "^([A-Z]{3}) (.+) (\(quirinDay)) ([0-9]+) .+$"
    var skips: [ImportSkippedItem] = []
    var references: Set<String> = []
    var buyCount = 0
    var sellCount = 0
    var bought: Decimal = 0
    var sold: Decimal = 0
    var currencies: Set<String> = []
    var onTradePage = false
    for (index, line) in lines.enumerated() {
        if line.hasPrefix("Wertpapierumsätze Stammnummer ") { onTradePage = true }
        if line.hasPrefix("Erläuterungen siehe letzte Seite") || line.hasPrefix("Anzahl Kauf ") { onTradePage = false }
        guard onTradePage, regexFirst(line, rowStart) != nil else { continue }
        try Task.checkCancellation()
        guard index + 1 < lines.count, let row = regexFirst(line, rowPattern),
              let tail = regexFirst(lines[index + 1], tailPattern), references.insert(tail[4]).inserted
        else { throw quirinInvalid("Quartalsumsatz oder Referenz fehlt oder ist mehrdeutig.") }
        let buy = row[4] == "Kauf"
        let amount = try quirinDecimal(row[11])
        let gross = try quirinDecimal(row[7])
        let costs = try quirinDecimal(row[9])
        let shares = try quirinDecimal(row[5], precision: 8)
        let date = try importDate(row[3])
        let currency = row[12]
        guard buy ? shares > 0 && gross < 0 && amount < 0 : shares < 0 && gross > 0 && amount > 0 else {
            throw quirinInvalid("Vorzeichen des Quartalsumsatzes widersprechen der Geschäftsart.")
        }
        guard try importDate(tail[3]) >= date else { throw quirinInvalid("Valuta liegt vor dem Handelstag.") }
        currencies.insert(currency)
        if buy {
            buyCount += 1
            bought -= amount
        } else {
            sellCount += 1
            sold += amount
        }
        if costs != 0 {
            skips.append(ImportSkippedItem(
                reason: "Quirin Privatbank AG: Gebühren und Steuern sind zusammengefasst. Bitte die Wertpapierabrechnung verwenden.",
                date: date, amount: decimalString(abs(amount)), currency: currency,
                shares: decimalString(abs(shares)), isin: row[1]))
            continue
        }
        guard [row[6], row[8], row[10], tail[1]].allSatisfy({ $0 == currency }), amount == gross else {
            throw quirinInvalid("Quartalsumsatz hat abweichende Beträge oder Währungen. Bitte die Einzelabrechnung verwenden.")
        }
        let security = try importSecurity(
            &result, context, name: row[2] + " " + tail[2], isin: row[1], currency: currency)
        try appendImportTransaction(
            &result, context, type: buy ? "BUY" : "SELL", date: date,
            amount: decimalString(abs(amount)), currency: currency, shares: decimalString(abs(shares)),
            securityID: security.id, note: "Ref.-Nr.: " + tail[4])
    }
    guard !references.isEmpty, currencies.count == 1, let currency = currencies.first else {
        throw quirinInvalid("Quartalsbericht enthält keine eindeutigen Wertpapierumsätze einer Kontowährung.")
    }
    let buys = try quirinOne(text, "^Anzahl Kauf ([0-9]+) (\(quirinNumber)) Gegenwert Kauf \(currency)$", "Kaufsumme")
    let sells = try quirinOne(text, "^Anzahl Verkauf ([0-9]+) (\(quirinNumber)) Gegenwert Verkauf \(currency)$", "Verkaufssumme")
    let total = try quirinOne(text, #"^Anzahl Transaktionen ([0-9]+)$"#, "Gesamtanzahl")[1]
    guard Int(buys[1]) == buyCount, Int(sells[1]) == sellCount, Int(total) == references.count,
          try quirinDecimal(buys[2]) == bought, try quirinDecimal(sells[2]) == sold else {
        throw quirinInvalid("Quartalsumsätze stimmen nicht mit den ausgewiesenen Anzahlen und Summen überein.")
    }
    if !skips.isEmpty {
        result.skippedItems = skips
        result.warnings.append("Quirin Privatbank AG: \(skips.count) Quartalsumsätze benötigen Einzelabrechnungen für Gebühren und Steuern.")
    }
    let depots = Set(quirinMatches(text, #"^Depot-Nr\. ([0-9]+)$"#).map { $0[1] })
    if depots.count > 1 {
        result.warnings.append("Quirin Privatbank AG: Der Quartalsbericht nennt mehrere Depotkennungen. Bitte das Zieldepot prüfen.")
    }
}
