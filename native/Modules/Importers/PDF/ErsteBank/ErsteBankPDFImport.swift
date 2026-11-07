import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on ErsteBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let ersteDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let ersteLongDay = #"[0-9]{2}\. [[:alpha:]]+ [0-9]{4}"#
let ersteNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
let ersteCents = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
let ersteISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let ersteLegacyTrade = #"^(?:IHR )?(KAUF|VERKAUF)$"#
private let ersteModernTrade = #"^W *E *R *T *P *A *P *I *E *R$"#
let ersteModernDividend = #"^(Ausschüttung|Quartalsdividende|Dividende|Kapitalrückzahlung)$"#
private let ersteLegacyDividend = #"^(BARDIVIDENDE|BARAUSSCHÜTTUNG|AUSSCHÜTTUNG|FONDS(?: *- *)?AUSSCH[Üü]TTUNG|LIQUIDATIONSZAHLUNG|KAPITALAUSSCHÜTTUNG)$"#
private let ersteCertificate = "BESCHEINIGUNG ÜBER DEN VERLUSTAUSGLEICH"
private let erstePlan = "^für den Zeitraum von \(ersteDay) - \(ersteDay)$"

func isErsteBankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(8_192))
    let issuer = #"BROKERJET|Brokerjet Bank AG|ERSTE BANK GRUPPE|ERSTE BANK [0-9]{4}|Erste Bank der oesterreichischen|www\.(?:sparkasse|erstebank|kspk)\.at|Sparkasse Bank AG|Kärntner Sparkasse|3910 Zwettl, Sparkassenplatz 3"#
    let layout = #"(?m)^ *(?:WERTPAPIERBESTÄTIGUNG|W *E *R *T *P *A *P *I *E *R *$|BARDIVIDENDE|(?:[A-Z]+(?: *- *)?)?AUSSCH[Üü]TTUNG *$|LIQUIDATIONSZAHLUNG|ERTRAGS- UND TILGUNGSBELEG|BESCHEINIGUNG ÜBER DEN VERLUSTAUSGLEICH|s Fonds Plan|(?:Ausschüttung|Quartalsdividende|Dividende|Kapitalrückzahlung) *$)"#
    return regexFirst(head, issuer) != nil && regexFirst(head, layout) != nil
}

func parseErsteBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Erste Bank / Sparkasse / Brokerjet")
    do {
        let input = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let lines = input.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw ersteError("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }

        let trade = ersteMatches(lines, ersteLegacyTrade)
        let modern = ersteMatches(lines, ersteModernTrade)
        let legacyDividends = ersteMatches(lines, ersteLegacyDividend)
        let dividends = ersteMatches(lines, ersteModernDividend)
        let certificate = lines.filter { $0 == ersteCertificate }
        let plan = ersteMatches(lines, erstePlan)
        let isDividend = !legacyDividends.isEmpty || !dividends.isEmpty
        guard trade.count + modern.count + (isDividend ? 1 : 0) + certificate.count + plan.count == 1,
            legacyDividends.count <= 1, dividends.count <= 1
        else { throw ersteError("Die Belegart ist unbekannt oder mehrfach ausgewiesen.") }

        if let title = trade.first {
            try parseErsteLegacyTrade(lines, buy: title.fields[1] == "KAUF", context: context, result: &result)
        } else if let title = modern.first {
            try parseErsteModernTrade(Array(lines.dropFirst(title.index + 1)), context: context, result: &result)
        } else if !legacyDividends.isEmpty {
            try parseErsteLegacyDividend(lines, context: context, result: &result)
        } else if let title = dividends.first {
            try parseErsteModernDividend(Array(lines.dropFirst(title.index + 1)), title: title.fields[1],
                indented: input[title.index].first?.isWhitespace == true, context: context, result: &result)
        } else if !plan.isEmpty {
            try parseErstePlan(lines, context: context, result: &result)
        } else {
            throw ersteError("Die Verlustausgleichsbescheinigung nennt eine Gutschrift. Portfolio Performance behandelt sie als Belastung.")
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

func ersteMatches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

func ersteField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = ersteMatches(lines, pattern)
    guard matches.count == 1 else { throw ersteError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

func ersteOptional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = ersteMatches(lines, pattern)
    guard matches.count <= 1 else { throw ersteError("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func ersteDecimal(_ value: String, locale: String = "de", precision: Int = 8) throws -> Decimal {
    decimalValue(try importNumber(value, locale: locale, precision: precision))
}

func ersteDate(_ value: String, time: String? = nil) throws -> String {
    let date: String
    if let parts = regexFirst(value, #"^([0-9]{2})\. ([[:alpha:]]+) ([0-9]{4})$"#) {
        let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        guard let month = months.firstIndex(of: parts[2]) else { throw ersteError("Unbekannter Monat.") }
        date = String(format: "%@.%02d.%@", parts[1], month + 1, parts[3])
    } else { date = value }
    guard let time else { return try importDate(date) }
    let clock = time.split(separator: ":").compactMap { Int($0) }
    guard clock.count == 3 else { throw ersteError("Ungültige Ausführungszeit.") }
    return try importDate(date + " " + String(format: "%02d:%02d:%02d", clock[0], clock[1], clock[2]))
}

func ersteRate(_ quote: Decimal, inverse: Bool) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw ersteError("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    guard inverse else { return quote }
    let converted = 1 / quote
    let down = rounded(converted, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return converted - down > half ? down + half * 2 : down
}

func ersteUnit(_ type: String, _ amount: Decimal, foreign: Decimal? = nil, currency: String? = nil,
    rate: Decimal? = nil) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: "EUR",
        forexAmount: foreign.map { decimalString($0) }, forexCurrency: currency, exchangeRate: rate.map { decimalString($0) })
}

func ersteReference(_ lines: [String], pattern: String = #"^(?:.* )?Referenz(?: Nr\.?)?: ([A-Za-z0-9/-]+)$"#) throws -> String {
    "Ref.-Nr.: " + (try ersteField(lines, pattern, "Referenznummer").fields[1])
}

func ersteAppend(_ result: inout ImportPreview, _ context: ImportContext, type: String, date: String,
    amount: Decimal, shares: Decimal, name: String, isin: String, securityCurrency: String, units: [TransactionUnit],
    note: String? = nil, exDate: String? = nil) throws {
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
    guard security.currency == securityCurrency || security.currency == "EUR" else {
        throw ersteError("Die vorhandene Wertpapierwährung passt nicht zum Beleg.")
    }
    // For EUR securities, omit only the gross value's conversion metadata.
    let bookingUnits = security.currency == "EUR" ? units.filter { $0.type != "GROSS_VALUE" } : units
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
        currency: "EUR", shares: decimalString(shares), securityID: security.id, units: bookingUnits, note: note)
    if let exDate { result.transactions[result.transactions.count - 1].exDate = exDate }
}

func ersteError(_ reason: String) -> PortfolioIOError {
    .invalid("Erste Bank: " + reason)
}
