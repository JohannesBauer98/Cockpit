import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on UBSAGBankingAGPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let ubsBankSource = "UBS Switzerland AG"
let ubsDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let ubsNumber = #"(?:[0-9]{1,3}(?:[ '’][0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
let ubsISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let ubsTime = #"[0-9]{2}:[0-9]{2}:[0-9]{2}"#
private let ubsElectronicTrade = "^Abschluss (\(ubsDay)) +(\(ubsTime)) Börse (Kauf|Verkauf) Komptant (-?\(ubsNumber)) ([A-Z]{3}) (\(ubsNumber))$"
private let ubsTrade = #"^Ihr (Kauf|Verkauf)$"#
private let ubsSpecial = #"^(RÜCKZAHLUNG RESERVEN AUS KAPITALEINLAGEN|FUSION|FRAKTIONS-ABRECHNUNG)$"#
private let ubsDividend = #"^DIVIDENDENZAHLUNG$"#
private let ubsDepotFee = #"^Depotführungspreis Erstellt am "#

func isUBSBankDocument(_ raw: String) -> Bool {
    let text = ubsBankText(raw)
    if !ubsMatches(text, #"^(?:UBS )?UBS Switzerland AG(?:a Postfach.*)?$"#).isEmpty { return true }
    return !ubsMatches(text, #"^www\.ubs\.com$"#).isEmpty
        && !ubsMatches(text, #"^UBS Digital Banking Support\b"#).isEmpty
}

func parseUBSBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: ubsBankSource)
    do {
        let text = ubsBankText(raw)
        _ = try ubsOne(text, #"^.*(?:Depot|Portfolio)-Nr\.:? +.+$"#, "Depot- oder Portfoliokennung")
        let formats = [ubsElectronicTrade, ubsTrade, ubsSpecial, ubsDividend, ubsDepotFee]
            .filter { !ubsMatches(text, $0).isEmpty }
        guard formats.count == 1, let format = formats.first else {
            throw ubsInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        let header = try ubsOne(text, format, "Belegart")
        switch format {
        case ubsElectronicTrade: try parseUBSElectronic(text, header: header, context: context, result: &result)
        case ubsTrade: try parseUBSExchangeTrade(text, buy: header[1] == "Kauf", context: context, result: &result)
        case ubsSpecial: try parseUBSCorporateTrade(text, kind: header[1], context: context, result: &result)
        case ubsDividend: try parseUBSDividend(text, context: context, result: &result)
        default: try parseUBSDepotFee(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: ubsBankSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func ubsBankText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func ubsInvalid(_ message: String) -> PortfolioIOError {
    .invalid("UBS Switzerland AG: " + message)
}

func ubsMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func ubsOptional(_ text: String, _ pattern: String, _ field: String) throws -> [String]? {
    let rows = ubsMatches(text, pattern)
    guard rows.count <= 1 else { throw ubsInvalid("\(field) ist mehrdeutig.") }
    return rows.first
}

func ubsOne(_ text: String, _ pattern: String, _ field: String) throws -> [String] {
    guard let row = try ubsOptional(text, pattern, field) else { throw ubsInvalid("\(field) fehlt.") }
    return row
}

func ubsDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value.replacingOccurrences(of: "’", with: "'"), locale: "en", precision: precision))
}

func ubsPositiveShares(_ value: String) throws -> String {
    let shares = abs(try ubsDecimal(value, precision: 8))
    guard shares > 0 else { throw ubsInvalid("Stückzahl muss positiv sein.") }
    return decimalString(shares)
}

func ubsOrderNote(_ text: String) throws -> String? {
    try ubsOptional(text, #"^(Auftrags-Nr\. .+)$"#, "Auftragsnummer")?[1]
}

struct UBSBankPosition {
    let name: String
    let isin: String
    let valor: String
    let currency: String
    let ticker: String?
    let shares: String

    func existingSecurity(in securities: [Security]) throws -> Security? {
        let matches = securities.filter { $0.isin == isin || $0.wkn == valor }
        let active = matches.filter { $0.retired != true }
        let candidates = active.isEmpty ? matches : active
        guard candidates.count <= 1 else { throw ubsInvalid("ISIN oder Valor ist im Bestand mehrdeutig.") }
        return candidates.first
    }

    func security(
        context: ImportContext, result: inout ImportPreview, compatibleCurrency: String?
    ) throws -> Security {
        if let existing = try existingSecurity(in: context.existingSecurities + result.securities) {
            guard existing.currency == currency || existing.currency == compatibleCurrency,
                  existing.isin == nil || existing.isin == isin, existing.wkn == nil || existing.wkn == valor else {
                throw ubsInvalid("ISIN, Valor oder Wertpapierwährung widerspricht dem Bestand.")
            }
            return existing
        }
        // Schweizer Valoren werden wie in PP im WKN-Feld gespeichert.
        let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: currency,
                                isin: isin, wkn: valor, ticker: ticker, feed: "MANUAL")
        result.securities.append(security)
        return security
    }
}

struct UBSBankSettlement {
    let currency: String
    let amount: Decimal
    let day: String
}

func ubsSettlement(_ text: String, buy: Bool, uppercase: Bool = false) throws -> UBSBankSettlement {
    let pattern = uppercase
        ? "^GUTSCHRIFT KONTO .* VALUTA (\(ubsDay)) ([A-Z]{3}) (\(ubsNumber))$"
        : "^\(buy ? "Zulasten" : "Zugunsten") Konto .* Valuta (\(ubsDay)) ([A-Z]{3}) (\(ubsNumber))$"
    let row = try ubsOne(text, pattern, "Kontobuchung")
    let any = #"^(?:Zulasten Konto|Zugunsten Konto|GUTSCHRIFT KONTO).* [Vv][Aa][Ll][Uu][Tt][Aa] "#
    _ = try ubsOne(text, any, "Kontobuchung")
    let amount = try ubsDecimal(row[3])
    guard amount > 0 else { throw ubsInvalid("Kontobetrag muss positiv sein.") }
    return UBSBankSettlement(currency: row[2], amount: amount, day: row[1])
}

private func parseUBSElectronic(
    _ text: String, header: [String], context: ImportContext, result: inout ImportPreview
) throws {
    let row = try ubsOne(
        text, "^([A-Z]{3}) \(ubsNumber) (.+) ([A-Z0-9]{5,9})\\n(.+) (\(ubsISIN))$", "Wertpapier und Valor")
    let buy = header[3] == "Kauf"
    let shares = try ubsDecimal(header[4], precision: 8)
    guard buy ? shares > 0 : shares < 0 else {
        throw ubsInvalid("Stückzahl und Handelsrichtung widersprechen einander.")
    }
    let position = try UBSBankPosition(name: row[2] + " " + row[4], isin: row[5], valor: row[3],
                                       currency: row[1], ticker: nil, shares: ubsPositiveShares(header[4]))
    let net = try ubsOne(text, "^Abrechnungsbetrag ([A-Z]{3}) (-?\(ubsNumber))$", "Abrechnungsbetrag")
    let signed = try ubsDecimal(net[2])
    let rawGross = try ubsOne(text, "^Transaktionswert ([A-Z]{3}) (\(ubsNumber)) +(\(ubsNumber))$", "Handelsbrutto")
    let gross = try ubsDecimal(rawGross[2])
    let units = try ubsCharges(text, currency: net[1], foreign: nil, negative: true)
    let fee = ubsChargesTotal(units)
    let price = try ubsDecimal(header[6], precision: 8)
    guard net[1] == position.currency, rawGross[1] == net[1], header[5] == net[1],
          (buy ? signed < 0 : signed > 0), abs(rounded(abs(shares) * price) - gross) <= ubsCent,
          abs(signed) == gross + (buy ? fee : -fee) else {
        throw ubsInvalid("Handelswährung, Bruttowert oder Kosten widersprechen dem Abrechnungsbetrag.")
    }
    var valuation: TransactionUnit?
    if let alternative = try position.existingSecurity(in: context.existingSecurities + result.securities),
       alternative.currency != net[1] {
        let quote = try ubsOne(text, "^Abrechnungsdetails Bewertet in +([A-Z]{3})$", "Bewertungswährung")[1]
        let printedRate = try ubsOne(
            text, "^Buchung \(ubsDay) .+ (\(ubsNumber))$", "Bewertungskurs")[1]
        let rate = try ubsDecimal(printedRate, precision: 10)
        guard rate > 0, quote == alternative.currency,
              abs(rounded(gross * rate, scale: 0) - (try ubsDecimal(rawGross[3]))) <= ubsCent else {
            throw ubsInvalid("Die Bewertungswährung oder der Bewertungskurs passt nicht zum vorhandenen Titel.")
        }
        valuation = TransactionUnit(
            type: "GROSS_VALUE", amount: decimalString(gross), currency: net[1],
            forexAmount: decimalString(rounded(gross * rate)), forexCurrency: quote,
            exchangeRate: decimalString(rounded(1 / rate, scale: 10)))
    }
    try appendUBSTrade(&result, context: context, position: position, buy: buy,
                       date: importDate(header[1] + " " + header[2]), currency: net[1],
                       amount: abs(signed), units: units, note: ubsOrderNote(text), valuation: valuation)
}

func appendUBSTrade(
    _ result: inout ImportPreview, context: ImportContext, position: UBSBankPosition, buy: Bool,
    date: String, currency: String, amount: Decimal, units: [TransactionUnit], note: String?,
    valuation: TransactionUnit? = nil
) throws {
    let security = try position.security(
        context: context, result: &result, compatibleCurrency: valuation?.forexCurrency ?? currency)
    var effective = ubsUnitsForSecurity(units, securityCurrency: security.currency, accountCurrency: currency)
    if let valuation, valuation.forexCurrency == security.currency {
        effective.insert(valuation, at: 0)
    }
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(amount),
        currency: currency, shares: position.shares, securityID: security.id, units: effective, note: note)
}

func ubsUnitsForSecurity(
    _ units: [TransactionUnit], securityCurrency: String, accountCurrency: String
) -> [TransactionUnit] {
    guard securityCurrency == accountCurrency else { return units }
    return units.filter { $0.type != "GROSS_VALUE" }.map {
        TransactionUnit(type: $0.type, amount: $0.amount, currency: $0.currency)
    }
}
