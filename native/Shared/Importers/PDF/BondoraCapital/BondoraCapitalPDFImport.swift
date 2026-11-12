import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statements based on BondoraCapitalPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let bondoraSource = "Bondora Capital"
private let bondoraHeaders: Set<String> = [
    "Datum Zahlungsart Eingänge Ausgänge Guthaben",
    "Date Payment type In Out Balance",
]
private let bondoraNumber = #"-?[0-9](?:[0-9.,' ]*[0-9])?"#
private let bondoraDateToken = #"(?:[0-9]{1,2}[./-][0-9]{1,2}[./-][0-9]{4}|[0-9]{4}[./-][0-9]{1,2}[./-][0-9]{1,2})"#
private let bondoraTypes = [
    "Überweisen": "DEPOSIT", "SEPA-Banküberweisung": "DEPOSIT", "Transfer": "DEPOSIT",
    "Abheben": "REMOVAL", "Abheben auf Bankkonto": "REMOVAL", "Withdrawal": "REMOVAL",
    "SEPA payment": "REMOVAL", "Go & Grow Zinsen": "INTEREST", "Go & Grow returns": "INTEREST",
]
private let bondoraLabels = bondoraTypes.keys.sorted { $0.count > $1.count }
    .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")

private enum BondoraNumberStyle: Hashable {
    case german, english, swiss
}

private func bondoraLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "’", with: "'")
        .components(separatedBy: .newlines)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        .filter { !$0.isEmpty }
}

func isBondoraCapitalDocument(_ raw: String) -> Bool {
    guard raw.contains("Zusammenfassung") || raw.contains("Summary") else { return false }
    let lines = bondoraLines(raw)
    return lines.contains(where: bondoraHeaders.contains)
        && lines.contains(where: { $0 == "Zusammenfassung" || $0 == "Summary" })
        && lines.contains { line in
            line.contains("Go & Grow") || line.contains("Go&Grow") || line.contains("Bondora")
                || regexFirst(line, #"^(?:Referenznummer|Account reference number) GG"#) != nil
        }
}

func parseBondoraCapitalPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: bondoraSource)
    do {
        guard isBondoraCapitalDocument(raw) else { throw bondoraInvalid("Auszugstyp ist nicht eindeutig.") }
        let lines = bondoraLines(raw)
        let tables = lines.indices.filter { bondoraHeaders.contains(lines[$0]) }
        guard tables.count == 1,
            lines.filter({ $0 == "Zusammenfassung" || $0 == "Summary" }).count == 1
        else { throw bondoraInvalid("Zusammengesetzte Auszüge sind nicht unterstützt.") }
        let table = tables[0]
        let header = lines[..<table]
        let openingText = try bondoraSummary(header, "Zu Beginn|Opening")
        let creditText = try bondoraSummary(header, "Einzahlungen|Payments in")
        let debitText = try bondoraSummary(header, "Auszahlungen|Payments out")
        let closingText = try bondoraSummary(header, "Ergebnis|Closing")
        let german = header.contains("Zusammenfassung")
        let defaults = [openingText, creditText, debitText] + (german ? [closingText] : [])
        let styles = Set(defaults.compactMap(bondoraNumberStyle))
        let summaryStyle = styles.count == 1 ? styles.first : nil
        let summaryFallback = summaryStyle ?? (german ? .german : .english)
        let opening = try bondoraAmount(openingText, fallback: summaryFallback)
        let credits = try bondoraAmount(creditText, fallback: summaryFallback)
        let debits = abs(try bondoraAmount(debitText, fallback: summaryFallback))
        let closing = try bondoraAmount(closingText, fallback: summaryFallback)

        let totals = lines[(table + 1)...].indices.filter {
            regexFirst(lines[$0], #"^(?:Gesamt|Total)(?: |$)"#) != nil
        }
        guard totals.count == 1 else { throw bondoraInvalid("Tabellen-Endsumme fehlt oder ist mehrdeutig.") }
        let totalIndex = totals[0]
        let totalLine = lines[totalIndex]
        let totalText: String
        if totalLine == "Gesamt" || totalLine == "Total" {
            guard totalIndex + 2 == lines.count else { throw bondoraInvalid("Getrennte Endsumme ist unvollständig.") }
            totalText = lines[totalIndex + 1]
        } else {
            guard totalIndex + 1 == lines.count else { throw bondoraInvalid("Weitere Zeilen folgen auf die Endsumme.") }
            totalText = String(totalLine.drop(while: { !$0.isWhitespace })).trimmingCharacters(in: .whitespaces)
        }
        let total = try bondoraAmount(
            bondoraSingleEuro(totalText), fallback: summaryFallback)

        var ledgerBalance = opening
        var positive = Decimal.zero
        var negative = Decimal.zero
        var differences = opening + credits - debits != closing || total != closing
        var ignoredInternal = 0
        var index = table + 1
        while index < totalIndex {
            try Task.checkCancellation()
            let line = lines[index]
            index += 1
            if let detail = regexFirst(
                line, #"^(?:Bis zu [0-9.,]+ %\* Rendite p\. a\.|Up to [0-9.,]+%\* p\.a\. returns) (.+)$"#)
            {
                try bondoraCheckEuroColumns(detail[1], fallback: summaryFallback)
                continue
            }
            guard let row = regexFirst(line, "^(\(bondoraDateToken)) (.+)$") else {
                throw bondoraInvalid("Unbekannte oder unvollständige Tabellenzeile.")
            }
            let date = try bondoraDate(row[1])
            let details = row[2]
            if let automatic = regexFirst(details, #"^Automatische Überweisung (.+)$"#) {
                try bondoraCheckEuroColumns(automatic[1], fallback: summaryFallback)
                ignoredInternal += 1
                continue
            }
            if details == "Nicht zugeordneter Saldo -" {
                guard index < totalIndex, let continuation = regexFirst(lines[index], #"^Reserve (.+)$"#) else {
                    throw bondoraInvalid("Fortsetzung des nicht zugeordneten Saldos fehlt.")
                }
                let (amount, balance) = try bondoraEuroPair(continuation[1])
                _ = try bondoraAmount(amount, fallback: summaryFallback)
                _ = try bondoraAmount(balance, fallback: summaryFallback)
                index += 1
                ignoredInternal += 1
                continue
            }
            guard let booking = regexFirst(details, "^(\(bondoraLabels)) (.+)$"),
                let type = bondoraTypes[booking[1]]
            else { throw bondoraInvalid("Unbekannte Zahlungsart.") }
            let (amountText, balanceText) = try bondoraEuroPair(booking[2])
            let slash = row[1].contains("/")
            let amountStyle: BondoraNumberStyle
            if row[1].contains("-") {
                amountStyle = .german
            } else {
                amountStyle = bondoraNumberStyle(amountText)
                    ?? (slash ? bondoraNumberStyle(balanceText) : nil)
                    ?? summaryStyle ?? (slash ? .english : .german)
            }
            let amount = try bondoraAmount(amountText, fallback: amountStyle, force: row[1].contains("-"))
            let printedBalance = try bondoraAmount(balanceText, fallback: amountStyle)
            guard amount > 0 || (type == "REMOVAL" && amount < 0) else {
                throw bondoraInvalid("Betrag und Zahlungsart passen nicht zusammen.")
            }
            let magnitude = abs(amount)
            if type == "REMOVAL" { negative += magnitude } else { positive += magnitude }
            ledgerBalance += type == "REMOVAL" ? -magnitude : magnitude
            if printedBalance != ledgerBalance { differences = true }
            try appendImportTransaction(
                &result, context, type: type, date: date, amount: decimalString(magnitude),
                currency: "EUR", note: booking[1])
        }
        guard !result.transactions.isEmpty else { throw bondoraInvalid("Keine unterstützten Buchungen gefunden.") }
        if ignoredInternal > 0 {
            result.warnings.append("Automatische Überweisungen und nicht zugeordnete Salden wurden wie in Portfolio Performance ausgelassen.")
        }
        if differences || positive != credits || negative != debits || ledgerBalance != closing {
            result.warnings.append("Die erkannten Buchungen stimmen nicht mit allen gedruckten Salden und Summen überein. Prüfe, ob der Auszug nur einen Teil der Buchungen enthält.")
        }
    } catch {
        result = ImportPreview(source: bondoraSource)
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func bondoraDate(_ raw: String) throws -> String {
    let separators = raw.filter { "./-".contains($0) }
    let parts = raw.split(whereSeparator: { "./-".contains($0) })
    guard separators.count == 2, separators.first == separators.last, parts.count == 3,
        let first = Int(parts[0]), let second = Int(parts[1]), let third = Int(parts[2])
    else { throw bondoraInvalid("Ungültiges Datum.") }
    let yearFirst = parts[0].count == 4
    let slash = raw.contains("/")
    let year = yearFirst ? first : third
    let month = yearFirst ? second : (slash ? first : second)
    let day = yearFirst ? third : (slash ? second : first)
    return try importDate(String(format: "%04d-%02d-%02d", year, month, day))
}

private func bondoraNumberStyle(_ raw: String) -> BondoraNumberStyle? {
    let value = raw.replacingOccurrences(of: " ", with: "")
    if value.contains("'") { return .swiss }
    let dots = value.indices.filter { value[$0] == "." }
    let commas = value.indices.filter { value[$0] == "," }
    if let dot = dots.last, let comma = commas.last { return dot > comma ? .english : .german }
    if dots.count > 1 { return .german }
    if commas.count > 1 { return .english }
    if let dot = dots.last, value.distance(from: value.index(after: dot), to: value.endIndex) != 3 {
        return .english
    }
    if let comma = commas.last, value.distance(from: value.index(after: comma), to: value.endIndex) != 3 {
        return .german
    }
    return nil
}

private func bondoraAmount(
    _ raw: String, fallback: BondoraNumberStyle, force: Bool = false
) throws -> Decimal {
    let style = force ? fallback : bondoraNumberStyle(raw) ?? fallback
    let locale = style == .german || (style == .swiss && raw.contains(",")) ? "de" : "en"
    return decimalValue(try importNumber(raw, locale: locale, precision: 2))
}

private func bondoraSingleEuro(_ text: String) throws -> String {
    if let prefix = regexFirst(text, "^€ *(\(bondoraNumber))$") { return prefix[1] }
    if let suffix = regexFirst(text, "^(\(bondoraNumber)) *€$") { return suffix[1] }
    throw bondoraInvalid("EUR-Betrag ist nicht eindeutig.")
}

private func bondoraEuroPair(_ text: String) throws -> (String, String) {
    let suffix = "^(\(bondoraNumber)) *€ *(\(bondoraNumber)) *€$"
    let prefix = "^€ *(\(bondoraNumber)) *€ *(\(bondoraNumber))$"
    guard let pair = regexFirst(text, suffix) ?? regexFirst(text, prefix) else {
        throw bondoraInvalid("Betrag und Zeilensaldo sind nicht eindeutig in EUR angegeben.")
    }
    return (pair[1], pair[2])
}

private func bondoraCheckEuroColumns(_ text: String, fallback: BondoraNumberStyle) throws {
    let (amount, balance): (String, String?)
    if let pair = try? bondoraEuroPair(text) {
        (amount, balance) = (pair.0, pair.1)
    } else {
        (amount, balance) = (try bondoraSingleEuro(text), nil)
    }
    _ = try bondoraAmount(amount, fallback: balance.flatMap(bondoraNumberStyle) ?? fallback)
    if let balance { _ = try bondoraAmount(balance, fallback: fallback) }
}

private func bondoraSummary(_ lines: ArraySlice<String>, _ labels: String) throws -> String {
    let values = lines.compactMap { regexFirst($0, "(?:^| )(?:\(labels)) (.+)$")?[1] }
    guard values.count == 1 else { throw bondoraInvalid("Auszugssumme fehlt oder ist mehrdeutig.") }
    return try bondoraSingleEuro(values[0])
}

private func bondoraInvalid(_ reason: String) -> PortfolioIOError {
    .invalid(bondoraSource + ": " + reason)
}
