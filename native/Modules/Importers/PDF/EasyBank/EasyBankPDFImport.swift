import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on EasyBankAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let easyBankDay = #"[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}"#
let easyBankNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,(?:[0-9]+|--))?"#
let easyBankISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#

func isEasyBankDocument(_ raw: String) -> Bool {
    let text = easyBankText(raw)
    if !easyBankMatches(text, #"^(?:Ihre easybank AG|(?:Ihr )?easybank Service Center(?:[ |].*)?)$"#).isEmpty {
        return true
    }
    return !easyBankMatches(text, #"^BAWAG, Bereich Treasury Service, A-1018 Wien$"#).isEmpty
        && !easyBankMatches(text, #"^Geschäftsart:"#).isEmpty
}

func parseEasyBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "easybank AG")
    do {
        let text = easyBankText(raw)
        if !easyBankMatches(text, #"^easybank Service Center\s+KONTOAUSZUG$"#).isEmpty {
            try parseEasyBankStatement(text, context: context, result: &result)
            return result
        }
        let heading = "^Wir haben für Sie am \(easyBankDay) (?:unten angeführtes Geschäft abgerechnet:|das Geschäft mit der Ausführungsnummer.*)$"
        _ = try easyBankOne(text, heading, "Abrechnungskopf")
        let categories = easyBankMatches(text, #"^Geschäftsart:\s+(.+)$"#)
        guard let category = categories.first?[1] else { throw easyBankInvalid("Geschäftsart fehlt.") }
        if category.hasPrefix("Kapitalmaßnahme wegen Entflechtung")
            || category.hasPrefix("Ausbuchung wegen Titelumtausch") || category.hasPrefix("Umtausch/Bezug")
        {
            throw easyBankInvalid("Titelumtausch, Entflechtung und zugehöriger Barausgleich müssen als Kapitalmaßnahme manuell geprüft werden.")
        }
        guard categories.count == 1 else { throw easyBankInvalid("Geschäftsart ist mehrdeutig.") }
        if category.hasPrefix("Ertrag - STORNO") || category.hasPrefix("Dividende - STORNO") {
            throw easyBankInvalid("Dividendenstorno muss manuell geprüft und erfasst werden.")
        } else if category.hasPrefix("Steuerkorrektur")
            || category.hasPrefix("Dividende/Steueranteil") || category.hasPrefix("Ertrag/Steueranteil")
        {
            try parseEasyBankTax(text, category: category, context: context, result: &result)
        } else if category == "Ertrag" || category == "Dividende" {
            try parseEasyBankIncome(text, context: context, result: &result)
        } else if regexFirst(category, #"^(Kauf(?: aus Dauerauftrag)?|Verkauf|Tilgung|Spitze Verkauf)(?:\s|$)"#) != nil {
            try parseEasyBankTrade(text, category: category, context: context, result: &result)
        } else {
            throw easyBankInvalid("Geschäftsart kann nicht importiert werden.")
        }
    } catch {
        result.transactions = []
        result.securities = []
        result.warnings = []
        result.skippedItems = nil
        result.errors = [error.localizedDescription]
    }
    return result
}

private func easyBankText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func easyBankInvalid(_ message: String) -> PortfolioIOError {
    .invalid("easybank AG: " + message)
}

func easyBankMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func easyBankOne(_ text: String, _ pattern: String, _ field: String) throws -> [String] {
    guard let row = try easyBankOptional(text, pattern, field) else {
        throw easyBankInvalid("\(field) fehlt.")
    }
    return row
}

func easyBankOptional(_ text: String, _ pattern: String, _ field: String) throws -> [String]? {
    let rows = easyBankMatches(text, pattern)
    guard rows.count <= 1 else { throw easyBankInvalid("\(field) ist mehrdeutig.") }
    return rows.first
}

func easyBankDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    let normalized = value.replacingOccurrences(of: ",--", with: ",00")
    return decimalValue(try importNumber(normalized, locale: "de", precision: precision))
}

func easyBankDate(_ value: String, time: String? = nil) throws -> String {
    let parts = try easyBankOne(value, #"^([0-9]{1,2})\.([0-9]{1,2})\.([0-9]{4})$"#, "Datum")
    let day = String(repeating: "0", count: 2 - parts[1].count) + parts[1]
    let month = String(repeating: "0", count: 2 - parts[2].count) + parts[2]
    return try importDate("\(parts[3])-\(month)-\(day)" + (time.map { "T" + $0 } ?? ""))
}

struct EasyBankSettlement {
    let amount: Decimal
    let currency: String
    let debit: Bool
    let valueDate: String?
}

func easyBankSettlement(_ text: String) throws -> EasyBankSettlement {
    let row = try easyBankOne(
        text, "^Zu (Lasten|Gunsten) +([^\n]+?) +(-?\(easyBankNumber)) +([A-Z]{3})$",
        "Kontobelastung oder Gutschrift")
    let number = row[3]
    let debit = row[1] == "Lasten"
    guard debit == number.hasPrefix("-") else {
        throw easyBankInvalid("Abrechnungsrichtung und Vorzeichen widersprechen einander.")
    }
    let standalone = try easyBankOptional(text, "^Valuta (\(easyBankDay))$", "Valuta")?[1]
    let inline = try easyBankOptional(row[2], "(?:^| )Valuta (\(easyBankDay))(?: |$)", "Valuta")?[1]
    let standaloneDate = try standalone.map { try easyBankDate($0) }
    let inlineDate = try inline.map { try easyBankDate($0) }
    if let standaloneDate, let inlineDate, standaloneDate != inlineDate {
        throw easyBankInvalid("Valutadaten widersprechen einander.")
    }
    return try EasyBankSettlement(
        amount: abs(easyBankDecimal(number)), currency: row[4], debit: debit,
        valueDate: standaloneDate ?? inlineDate)
}

struct EasyBankSecurityFields {
    let isin: String
    let name: String
    let currency: String
}

func easyBankTitle(_ text: String, currency: String) throws -> EasyBankSecurityFields {
    let title = try easyBankOne(
        text, "^Titel: +(" + easyBankISIN + ") +([^\n]+)\n([^\n]+)", "Wertpapier")
    let suffix = title[3]
    let name = suffix.hasPrefix("Kurs") || suffix.hasPrefix("Kup.") ? title[2] : title[2] + " " + suffix
    return EasyBankSecurityFields(isin: title[1], name: name, currency: currency)
}

func easyBankSecurity(
    _ fields: EasyBankSecurityFields, context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(
        &result, context, name: fields.name, isin: fields.isin, currency: fields.currency)
    guard security.currency == fields.currency else {
        throw easyBankInvalid("Wertpapierwährung widerspricht dem vorhandenen Titel.")
    }
    return security
}

func easyBankShares(_ text: String, isIncome: Bool) throws -> String {
    let row: [String]
    var nominal = false
    if isIncome {
        if let balance = try easyBankOptional(text, "^Bestand: +Stk +(\(easyBankNumber))$", "Bestand") {
            row = balance
        } else {
            row = try easyBankOne(
                text, "^(\(easyBankNumber)) +(Stk|[A-Z]{3})\nTitel:", "Bestand vor Wertpapiertitel")
            nominal = row[2] != "Stk"
        }
    } else if let pieces = try easyBankOptional(
        text, "^(?:Zugang|Abgang): +(?:- Teilausführung )?Stk +(\(easyBankNumber))$", "Stückzahl")
    {
        row = pieces
    } else if let pieces = try easyBankOptional(
        text, "^(?:Zugang|Abgang): +(\(easyBankNumber)) +Stk$", "Stückzahl")
    {
        row = pieces
    } else {
        row = try easyBankOne(text, "^(?:Zugang|Abgang): +Nom\\. +(\(easyBankNumber))$", "Nominale")
        _ = try easyBankOne(text, "^Kurs: +(\(easyBankNumber)) *%$", "Prozentkurs")
        nominal = true
    }
    let quantity = try easyBankDecimal(row[1], precision: 8)
    guard quantity > 0 else { throw easyBankInvalid("Stückzahl muss positiv sein.") }
    return decimalString(nominal ? rounded(quantity / 100, scale: 8) : quantity)
}

func easyBankValueDate(_ settlement: EasyBankSettlement) throws -> String {
    guard let date = settlement.valueDate else { throw easyBankInvalid("Valuta fehlt.") }
    return date
}

func addEasyBankSkipped(
    _ result: inout ImportPreview, reason: String, date: String, amount: Decimal, currency: String,
    shares: String, isin: String
) {
    result.skippedItems = [
        ImportSkippedItem(reason: reason, date: date, amount: decimalString(amount),
                          currency: currency, shares: shares, isin: isin)
    ]
    result.warnings.append(reason)
}
