import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on QuirinBankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let quirinDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let quirinNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,[0-9]+)?"#
let quirinISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let quirinModernIncome = #"^(?:Dividendenabrechnung|Ausschüttungsabrechnung|Ertrag aus Investments)$"#

func isQuirinBankDocument(_ raw: String) -> Bool {
    !quirinMatches(quirinText(raw), #"^(?:quirin bank AG|Quirin Privatbank AG)(?:[ ;|].*)?$"#).isEmpty
}

func parseQuirinBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Quirin Privatbank AG")
    do {
        let text = quirinText(raw)
        let quarterly = !quirinMatches(text, #"^Wertpapierumsätze Stammnummer "#).isEmpty
        let statement = !quirinMatches(text, #"^Kontoauszug$"#).isEmpty
        let noteTitle = #"^(?:Wertpapierbezeichnung |Abrechnungskonditionen\b)"#
        if quarterly || statement {
            guard !(quarterly && statement), quirinMatches(text, noteTitle).isEmpty else {
                throw quirinInvalid("Mehrere Belegarten sind vermischt.")
            }
        }
        if quarterly {
            try parseQuirinQuarterly(text, context: context, result: &result)
        } else if statement {
            try parseQuirinStatement(text, context: context, result: &result)
        } else {
            let document = try quirinSingleNote(text)
            switch document.format {
            case .separateTrade, .combinedTrade:
                try parseQuirinTrade(document.text, modern: document.format == .combinedTrade,
                                     context: context, result: &result)
            case .separateIncome, .combinedIncome:
                try parseQuirinIncome(document.text, modern: document.format == .combinedIncome,
                                      context: context, result: &result)
            }
        }
    } catch {
        result = ImportPreview(source: "Quirin Privatbank AG")
        result.errors = [error.localizedDescription]
    }
    return result
}

private enum QuirinNoteFormat {
    case separateTrade, combinedTrade, separateIncome, combinedIncome
}

private func quirinSingleNote(_ text: String) throws -> (format: QuirinNoteFormat, text: String) {
    let lines = text.components(separatedBy: "\n")
    let separate = !quirinMatches(text, #"^Wertpapierbezeichnung "#).isEmpty
    let combined = !quirinMatches(text, #"^Nominal/Stück [^0-9]"#).isEmpty
    guard separate != combined else { throw quirinInvalid("Belegstruktur fehlt oder ist mehrdeutig.") }
    if separate {
        _ = try quirinOne(text, #"^Wertpapierbezeichnung .+$"#, "Wertpapierposition")
        let titles = lines.indices.filter { lines[$0] == "Wertpapierabrechnung" || lines[$0] == "Erträgnisabrechnung" }
        guard let first = titles.first, titles.count <= 2, titles.allSatisfy({ lines[$0] == lines[first] }) else {
            throw quirinInvalid("Abrechnungstitel fehlt oder ist mehrdeutig.")
        }
        let end = titles.dropFirst().first ?? lines.endIndex
        let note = lines[first..<end].joined(separator: "\n")
        return (lines[first] == "Wertpapierabrechnung" ? .separateTrade : .separateIncome, note)
    }
    _ = try quirinOne(text, #"^Nominal/Stück [^0-9].+$"#, "Wertpapierposition")
    _ = try quirinOne(text, #"^Abrechnungskonditionen\b"#, "Abrechnungskonditionen")
    let income = try quirinOptional(text, quirinModernIncome, "Ertragsart")
    let trade = try quirinOptional(text, #"^(?:Kauf|Verkauf)$"#, "Handelsrichtung")
    guard (income != nil) != (trade != nil) else { throw quirinInvalid("Geschäftsart fehlt oder ist mehrdeutig.") }
    return (income == nil ? .combinedTrade : .combinedIncome, text)
}

private func quirinText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func quirinInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Quirin Privatbank AG: " + message)
}

func quirinMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func quirinOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = quirinMatches(text, pattern)
    guard rows.count <= 1 else { throw quirinInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

func quirinOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try quirinOptional(text, pattern, label) else { throw quirinInvalid("\(label) fehlt.") }
    return row
}

func quirinDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

struct QuirinMoney {
    let amount: Decimal
    let currency: String

    init(_ amount: String, _ currency: String) throws {
        self.amount = try quirinDecimal(amount)
        self.currency = currency
    }
}

struct QuirinQuote {
    let name: String
    let isin: String
    let wkn: String?
    let shares: String
    let currency: String

    func security(_ context: ImportContext, result: inout ImportPreview) throws -> Security {
        let security = try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, currency: currency)
        guard security.currency == currency else {
            throw quirinInvalid("Wertpapierwährung widerspricht dem vorhandenen Titel.")
        }
        return security
    }
}

func quirinQuote(_ text: String, currency: String, modern: Bool) throws -> QuirinQuote {
    let name: String
    let isin: String
    let wkn: String?
    let shares: String
    if modern {
        let row = try quirinOne(
            text, "^Nominal/Stück (.+)\\nST (\(quirinNumber)) ISIN (\(quirinISIN))(?: WKN ([A-Z0-9]{6}))?$",
            "Wertpapier und Stückzahl")
        name = row[1]
        shares = row[2]
        isin = row[3]
        wkn = row[4].isEmpty ? nil : row[4]
    } else {
        name = try quirinOne(text, #"^Wertpapierbezeichnung (.+)$"#, "Wertpapier")[1]
        isin = try quirinOne(text, "^ISIN (\(quirinISIN))$", "ISIN")[1]
        wkn = try quirinOne(text, #"^WKN ([A-Z0-9]{6})$"#, "WKN")[1]
        shares = try quirinOne(text, "^Nominal */ *Stück (\(quirinNumber)) ST$", "Stückzahl")[1]
    }
    let quantity = try importNumber(shares, locale: "de")
    guard decimalValue(quantity) > 0 else { throw quirinInvalid("Stückzahl muss positiv sein.") }
    return QuirinQuote(name: name, isin: isin, wkn: wkn, shares: quantity, currency: currency)
}

func quirinReference(_ text: String) throws -> String? {
    try quirinOptional(text, #"^Referenz(?:-Nr)? (.+)$"#, "Abrechnungsreferenz")?[1]
}

func quirinMatchedMoney(_ text: String, firstCurrency: Bool) throws -> [QuirinMoney] {
    let pattern = firstCurrency
        ? "([A-Z]{3}) +(-? *\(quirinNumber))(?![0-9.,])"
        : "(?<![0-9.,])(-? *\(quirinNumber)) *([A-Z]{3})(?![A-Z])"
    return try regexMatches(text, pattern).map { row in
        try QuirinMoney(row[firstCurrency ? 2 : 1], row[firstCurrency ? 1 : 2])
    }
}
