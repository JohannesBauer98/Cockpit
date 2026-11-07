import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Individual statements based on DADATBankenhausPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let dadatSource = "DADAT / Bankhaus Schelhammer & Schattera AG"
let dadatISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let dadatNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,(?:[0-9]+|--))?"#
let dadatShortDay = #"[0-9]{1,2}\.[0-9]{1,2}"#
let dadatDay = dadatShortDay + #"\.[0-9]{4}"#
private let dadatIssuer = #"^\h*(?:DADAT\h*-\h*Bank(?:haus)?\b|Schelhammer Capital Bank AG\b)"#

struct DADATBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    var shares = "0"
    var securityID: String? = nil
    var note: String? = nil
    var exDate: String? = nil
    var units: [TransactionUnit] = []

    func append(to preview: inout ImportPreview, context: ImportContext) throws {
        guard amount > 0 else { throw dadatError("Buchungsbetrag muss positiv sein.") }
        try appendImportTransaction(&preview, context, type: type, date: date, amount: decimalString(amount),
            currency: currency, shares: shares, securityID: securityID, units: units, note: note)
        if let exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
    }
}

func isDADATDocument(_ raw: String) -> Bool {
    regexFirst(raw, dadatIssuer, options: .anchorsMatchLines) != nil
}

func parseDADATPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isDADATDocument(raw) else { throw dadatError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        let normalized = lines.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if normalized.contains(where: { regexFirst($0, #"(?i)^STORNO\b"#) != nil }) {
            throw dadatError("Stornobelege benötigen die ursprüngliche Buchung.")
        }
        var preview = ImportPreview(source: dadatSource)
        if normalized.contains(where: { $0.contains("KONTOAUSZUG") }) {
            try parseDADATStatement(normalized, context: context, preview: &preview)
        } else {
            let booking: DADATBooking
            if normalized.contains("Geschäftsart: Ertrag"), normalized.contains("Abrechnung Ereignis") {
                booking = try dadatDividend(lines, context: context, preview: &preview)
            } else if normalized.contains("Geschäftsart: Kauf") || normalized.contains("Buchungsbestätigung") {
                booking = try dadatPurchase(lines, context: context, preview: &preview)
            } else {
                throw dadatError("Dieser Belegtyp ist noch nicht belegt.")
            }
            try booking.append(to: &preview, context: context)
        }
        guard !preview.transactions.isEmpty else { throw dadatError("Der Beleg enthält keine unterstützten Buchungen.") }
        return preview
    } catch {
        var preview = ImportPreview(source: dadatSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func dadatError(_ message: String) -> PortfolioIOError { .invalid("DADAT: " + message) }

func dadatValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw.replacingOccurrences(of: ",--", with: ",00"), locale: "de", precision: precision))
}

func dadatDate(_ raw: String, time: String? = nil) throws -> String {
    let fields = raw.split(separator: ".")
    guard fields.count == 3, let day = Int(fields[0]), let month = Int(fields[1]), let year = Int(fields[2]) else {
        throw dadatError("Buchungsdatum ist unvollständig.")
    }
    return try importDate(String(format: "%04d-%02d-%02d", year, month, day) + (time.map { "T" + $0 } ?? ""))
}

func dadatOptional(_ lines: [String], _ pattern: String, label: String) throws -> [String]? {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count <= 1 else { throw dadatError(label + " ist nicht eindeutig.") }
    return rows.first
}

func dadatRequired(_ lines: [String], _ pattern: String, label: String) throws -> [String] {
    guard let row = try dadatOptional(lines, pattern, label: label) else { throw dadatError(label + " fehlt.") }
    return row
}

func dadatSecurity(
    name: String, isin: String, listed: String, settlement: String, context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: listed)
    guard security.isin == isin, security.currency == listed || security.currency == settlement else {
        throw dadatError("Wertpapierkennung oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    return security
}

private func dadatTitledSecurity(_ lines: [String]) throws -> (name: String, isin: String) {
    let title = try dadatRequired(lines, "^Titel: (" + dadatISIN + ") +(.+)$", label: "Wertpapier")
    guard let index = lines.firstIndex(of: title[0]), index + 1 < lines.count else {
        throw dadatError("Wertpapierbezeichnung ist unvollständig.")
    }
    let suffix = lines[index + 1]
    return (suffix.hasPrefix("Kurs") ? title[2] : title[2] + " " + suffix, title[1])
}

private func dadatPurchase(_ raw: [String], context: ImportContext, preview: inout ImportPreview) throws -> DADATBooking {
    let lines = raw.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let identity: (name: String, isin: String)
    let gross: [String]
    let amount: Decimal
    let date: String
    let shares: String
    let note: String?
    let currency: String
    if lines.contains("Buchungsbestätigung") {
        guard lines.contains(where: { $0.hasPrefix("Kauf Depot ") }) else { throw dadatError("Kaufbuchung fehlt.") }
        let security = try dadatRequired(lines, "^ISIN (" + dadatISIN + ") (.+?) (" + dadatNumber + ") STK$", label: "Wertpapier")
        identity = (security[2], security[1])
        shares = decimalString(try dadatValue(security[3], precision: 8))
        gross = try dadatRequired(lines, "^Kurs .* Kurswert -(" + dadatNumber + ") ([A-Z]{3})$", label: "Kurswert")
        let payment = try dadatRequired(lines, "^Betrag in ([A-Z]{3}) -(" + dadatNumber + ")(?: |$)", label: "Belastung")
        currency = payment[1]
        amount = try dadatValue(payment[2])
        date = try dadatDate(dadatRequired(lines, "^Buchungsdatum: (" + dadatDay + ")$", label: "Buchungsdatum")[1])
        note = nil
    } else {
        identity = try dadatTitledSecurity(raw)
        shares = decimalString(try dadatValue(dadatRequired(lines, "^Zugang: (" + dadatNumber + ") Stk$",
            label: "Stückzahl")[1], precision: 8))
        gross = try dadatRequired(lines, "^Kurswert: -(" + dadatNumber + ") ([A-Z]{3})$", label: "Kurswert")
        let payment = try dadatRequired(lines, "^Zu Lasten .+ -(" + dadatNumber + ") ([A-Z]{3})$", label: "Belastung")
        currency = payment[2]
        amount = try dadatValue(payment[1])
        let trade = try dadatRequired(lines, "^Handelszeit: (" + dadatDay + ") um ([0-9]{2}:[0-9]{2}:[0-9]{2}) Uhr$",
            label: "Handelszeit")
        date = try dadatDate(trade[1], time: trade[2])
        note = try dadatOptional(lines, "^(Auftrags-Nr\\.: [0-9]+)-" + dadatDay + "$", label: "Auftragsnummer")?[1]
    }
    let security = try dadatSecurity(name: identity.name, isin: identity.isin, listed: gross[2], settlement: currency,
        context: context, preview: &preview)
    let units = try dadatCharges(lines, settlement: currency, securityCurrency: security.currency)
    guard gross[2] == currency, try dadatValue(gross[1]) + dadatUnitTotal(units) == amount else {
        throw dadatError("Kurswert, Handelskosten und Belastung stimmen nicht überein.")
    }
    return DADATBooking(type: "BUY", date: date, currency: currency, amount: amount, shares: shares,
        securityID: security.id, note: note, units: units)
}

private func dadatDividend(_ raw: [String], context: ImportContext, preview: inout ImportPreview) throws -> DADATBooking {
    let lines = raw.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    let identity = try dadatTitledSecurity(raw)
    let shares = decimalString(try dadatValue(dadatRequired(lines, "^(" + dadatNumber + ") Stk$",
        label: "Stückzahl")[1], precision: 8))
    let title = try dadatRequired(lines, "^Dividende: " + dadatNumber + " ([A-Z]{3})$", label: "Wertpapierwährung")[1]
    let payment = try dadatRequired(lines, "^Zu Gunsten .+ (" + dadatNumber + ") ([A-Z]{3})$", label: "Gutschrift")
    let amount = try dadatValue(payment[1])
    let currency = payment[2]
    let gross = try dadatRequired(lines, "^Ertrag: (" + dadatNumber + ") ([A-Z]{3})$", label: "Bruttoertrag")
    let localGross = try dadatValue(gross[1])
    let titleGross = try dadatRequired(lines, "^(?:ZINSERTRAG|Zinsen/Dividenden): (" + dadatNumber + ") ([A-Z]{3})$",
        label: "Ertrag in Wertpapierwährung")
    let quoted = try dadatOptional(lines, "^Devisenkurs: (" + dadatNumber + ") \\(" + dadatDay + "\\) (" +
        dadatNumber + ") ([A-Z]{3})$", label: "Devisenkurs")
    let fx = try quoted.map { try DADATExchange(quoted: $0[1], foreign: title, local: currency) }
    guard gross[2] == currency, titleGross[2] == title else { throw dadatError("Ertragswährung ist widersprüchlich.") }
    if let quoted {
        guard quoted[3] == currency, try dadatValue(quoted[2]) == amount else {
            throw dadatError("Ausgewiesene Umrechnung widerspricht dem Zahlbetrag.")
        }
    }
    let security = try dadatSecurity(name: identity.name, isin: identity.isin, listed: title, settlement: currency,
        context: context, preview: &preview)
    let charges = try dadatCharges(lines, settlement: currency, securityCurrency: security.currency, fx: fx)
    guard amount + dadatUnitTotal(charges) == localGross else {
        throw dadatError("Ertragsbrutto, Steuern und Zahlbetrag stimmen nicht überein.")
    }
    var units = charges
    if security.currency != currency {
        guard let fx else { throw dadatError("Fremdwährungsertrag benötigt einen Devisenkurs.") }
        let converted = rounded(localGross * fx.quote)
        guard try dadatValue(titleGross[1]) == converted else {
            throw dadatError("Ausgewiesener Fremdwährungsertrag weicht vom rückgerechneten Referenzwert ab.")
        }
        units.insert(fx.unit("GROSS_VALUE", localAmount: localGross, foreignAmount: converted), at: 0)
    }
    let date = try dadatDate(dadatRequired(lines, "^Valuta (" + dadatDay + ")$", label: "Valuta")[1])
    let exDate = try dadatOptional(lines, "^Extag: (" + dadatDay + ")$", label: "Ex-Tag").map { try dadatDate($0[1]) }
    let reference = try dadatOptional(lines, "^([0-9]+)-" + dadatDay + "$", label: "Referenznummer")?[1]
    return DADATBooking(type: "DIVIDENDS", date: date, currency: currency, amount: amount, shares: shares,
        securityID: security.id, note: reference.map { "R.-Nr.: " + $0 }, exDate: exDate, units: units)
}
