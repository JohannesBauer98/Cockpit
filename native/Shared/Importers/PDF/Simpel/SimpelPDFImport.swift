import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement formats based on SimpelPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let simpelNumber = #"(?:[0-9]+|[0-9]{1,3}(?:['’][0-9]{3})+)(?:\.[0-9]+)?"#
private let simpelDate = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let simpelISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let simpelIssuer = #"^Simpel S\.A\., .+\bLuxemburg\b"#

func isSimpelDocument(_ raw: String) -> Bool {
    raw.contains("Simpel") && regexFirst(simpelText(raw), simpelIssuer, options: .anchorsMatchLines) != nil
}

func parseSimpelPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    let source = "Simpel S.A."
    do {
        let text = simpelText(raw)
        guard regexFirst(text, simpelIssuer, options: .anchorsMatchLines) != nil else {
            throw simpelError("Absender fehlt.")
        }
        guard regexFirst(text, #"^(?:Storno|Stornierung|Korrektur)\b"#,
            options: [.anchorsMatchLines, .caseInsensitive]) == nil
        else { throw simpelError("Korrekturbelege benötigen die ursprüngliche Buchung.") }
        guard !context.accountId.isEmpty, context.accountCurrency == nil || context.accountCurrency == "EUR" else {
            throw simpelError("Wähle ein Verrechnungskonto in EUR.")
        }
        let headings = regexMatches(text, #"^.*\b(Fondsabrechnung|Ausschüttungsanzeige)$"#,
            options: .anchorsMatchLines)
        guard headings.count == 1, let title = headings.first?[1] else {
            throw simpelError("Die Abrechnungsart ist nicht eindeutig.")
        }
        var preview = ImportPreview(source: source)
        if title == "Fondsabrechnung" {
            try simpelTrade(text, context: context, preview: &preview)
        } else {
            try simpelDividend(text, context: context, preview: &preview)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: source)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func simpelText(_ raw: String) -> String {
    raw.components(separatedBy: .newlines)
        .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

private func simpelError(_ message: String) -> PortfolioIOError { .invalid("Simpel: " + message) }

private func simpelOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count == 1 else { throw simpelError(label + " fehlt oder ist mehrdeutig.") }
    return rows[0]
}

private func simpelDecimal(_ amount: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(amount.replacingOccurrences(of: "’", with: "'"),
        locale: "en", precision: precision))
}

private func simpelOptional(
    _ text: String, prefix: String, suffix: String, label: String
) throws -> [String]? {
    let lines = regexMatches(text, "^" + prefix + "(?: |$).*$", options: [.anchorsMatchLines, .caseInsensitive])
    guard !lines.isEmpty else { return nil }
    guard lines.count == 1, let row = regexFirst(lines[0][0], "^" + prefix + suffix + "$", options: .caseInsensitive)
    else { throw simpelError(label + " ist widersprüchlich.") }
    return row
}

private func simpelSecurity(
    _ name: String, isin: String, context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: "EUR")
    guard security.currency == "EUR" else {
        throw simpelError("Die vorhandene Wertpapierwährung widerspricht der EUR-Abrechnung.")
    }
    return security
}

private func simpelTax(_ text: String, dividend: Bool) throws -> [TransactionUnit] {
    let prefix = dividend ? "Kapitalertragssteuer \\(KESt\\) gesamt:" : "abgeführte Kapitalertragssteuer:"
    let suffix = " (" + simpelNumber + ")" + (dividend ? "" : " €")
    guard let row = try simpelOptional(text, prefix: prefix, suffix: suffix, label: "Kapitalertragssteuer")
    else { return [] }
    return [TransactionUnit(type: "TAX", amount: decimalString(try simpelDecimal(row[1])), currency: "EUR")]
}

private func simpelTrade(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
    let trade = try simpelOne(text, "^(Kauf|Verkauf) (.+?) (" + simpelNumber + ") € (" +
        simpelNumber + ") € (" + simpelNumber + ")\\n(" + simpelISIN + ") (" +
        simpelDate + ") " + simpelNumber + "$", "Fondsposition")
    let purchase = trade[1] == "Kauf"
    let gross = try simpelDecimal(trade[3])
    let price = try simpelDecimal(trade[4], precision: 8)
    let shares = try simpelDecimal(trade[5], precision: 8)
    let shareDigits = trade[5].split(separator: ".").dropFirst().first?.count ?? 0
    let shareStep = Decimal(sign: .plus, exponent: -shareDigits, significand: 1)
    let amountTolerance = price * shareStep / 2 + Decimal(sign: .plus, exponent: -3, significand: 5)
    guard gross > 0, price > 0, shares > 0, abs(shares * price - gross) <= amountTolerance else {
        throw simpelError("Preis, Stückzahl und Positionsbetrag stimmen nicht überein.")
    }
    let payment = try simpelOne(text, "^(Abrechnungsbetrag|Auszahlungsbetrag): (" +
        simpelNumber + ") €$", "Abrechnungsbetrag")
    guard payment[1] == (purchase ? "Abrechnungsbetrag" : "Auszahlungsbetrag") else {
        throw simpelError("Abrechnungsart und Zahlung passen nicht zusammen.")
    }
    let net = try simpelDecimal(payment[2])
    let units = try simpelTax(text, dividend: false)
    let tax = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard net > 0, net == (purchase ? gross + tax : gross - tax) else {
        throw simpelError("Positionsbetrag, Steuern und Zahlung stimmen nicht überein.")
    }
    if let commission = try simpelOptional(text,
        prefix: "(?:Ausgabeaufschlag|Rücknahmeabschlag)/Provision:", suffix: " ([0-9]+(?:[,.][0-9]+)?)%",
        label: "Provision") {
        let percent = try importNumber(commission[1], precision: 6)
        guard decimalValue(percent) == 0 else {
            throw simpelError("Eine nichtnullige Provision ist für dieses Layout noch nicht belegt.")
        }
    }
    let note = try simpelOptional(text, prefix: "Auftrags-Nummer:", suffix: " [0-9]+",
        label: "Auftragsnummer")?[0]
    let security = try simpelSecurity(trade[2], isin: trade[6], context: context, preview: &preview)
    try appendImportTransaction(&preview, context, type: purchase ? "BUY" : "SELL", date: try importDate(trade[7]),
        amount: decimalString(net), currency: "EUR", shares: decimalString(shares), securityID: security.id,
        units: units, note: note)
}

private func simpelDividend(_ text: String, context: ImportContext, preview: inout ImportPreview) throws {
    let fund = try simpelOne(text, "^Fondsname: (.+?) Datum des Ertrags: (" + simpelDate + ")$",
        "Fondsname und Ertragsdatum")
    let identifier = try simpelOne(text, "^WKN / ISIN: (" + simpelISIN + ")(?: (Turnus: .+))?$",
        "Wertpapierkennung")
    let grossRow = try simpelOne(text, "^Ausschüttung gesamt: (" + simpelNumber + ")$", "Bruttoausschüttung")
    let priceRow = try simpelOne(text, "^Ausschüttung je Anteil: (" + simpelNumber + ")$", "Ausschüttung je Anteil")
    let netRow = try simpelOne(text, "^Zur (?:Wiederveranlagung|Wiederanlage/Auszahlung) zur Verfügung stehend: (" +
        simpelNumber + ")$", "Nettoausschüttung")
    let gross = try simpelDecimal(grossRow[1])
    let perShare = try simpelDecimal(priceRow[1])
    let net = try simpelDecimal(netRow[1])
    let units = try simpelTax(text, dividend: true)
    let tax = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross > 0, perShare > 0, net + tax == gross else {
        throw simpelError("Brutto, Steuer und Netto der Ausschüttung stimmen nicht überein.")
    }
    // The statement omits the share count. PP divides gross by the price per share and rounds to eight decimal places.
    let shares = rounded(gross / perShare, scale: 8)
    guard shares > 0 else { throw simpelError("Die berechnete Stückzahl ist ungültig.") }
    let security = try simpelSecurity(fund[1], isin: identifier[1], context: context, preview: &preview)
    try appendImportTransaction(&preview, context, type: "DIVIDENDS", date: try importDate(fund[2]),
        amount: decimalString(net), currency: "EUR", shares: decimalString(shares), securityID: security.id,
        units: units, note: identifier[2].isEmpty ? nil : identifier[2])
}
