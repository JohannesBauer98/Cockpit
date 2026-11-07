import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Individual statements based on MorganStanleyPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let morganSource = "Morgan Stanley Smith Barney LLC"
let morganNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let morganNamedDate = #"[0-9]{2}-[A-Za-z]{3}-[0-9]{4}"#
private let morganTicker = #"[A-Za-z0-9]{1,6}(?:\.[A-Za-z]{1,4})?"#
let morganDollar = "\\$(" + morganNumber + ")"

struct MorganBooking {
    let type: String
    let date: String
    let amount: Decimal
    var shares: Decimal = 0
    var securityID: String? = nil
    var note: String? = nil
    var taxes: [Decimal] = []
}

func isMorganStanleyDocument(_ raw: String) -> Bool {
    (raw.contains(morganSource) || raw.contains("StockPlan Connect")) &&
        ["Account Summary", "Summary for Release", "Dividend Reinvestment", "SHARE PURCHASE AND HOLDINGS"].contains {
            raw.contains($0)
        }
}

func parseMorganStanleyPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isMorganStanleyDocument(raw) else { throw morganError("Absender fehlt.") }
        let lines = raw.replacingOccurrences(of: "\u{200B}", with: " ").components(separatedBy: .newlines).map {
            $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
        if lines.contains(where: { $0 == "Account Summary" || $0.hasSuffix(" Account Summary") }) {
            throw morganError("Die Kontoübersicht benötigt für jede Buchung einen Einzelbeleg.")
        }
        let release = lines.filter { $0 == "Summary for Release" }
        let reinvestment = lines.filter { $0 == "Dividend Reinvestment" }
        let quarterly = lines.filter { $0 == "SHARE PURCHASE AND HOLDINGS" }
        guard release.count + reinvestment.count + quarterly.count == 1 else {
            throw morganError("Belegtyp fehlt oder Buchungsabschnitte sind nicht eindeutig getrennt.")
        }
        var preview = ImportPreview(source: morganSource)
        let bookings: [MorganBooking]
        if !release.isEmpty {
            bookings = try morganRelease(lines, context: context, preview: &preview)
        } else if !reinvestment.isEmpty {
            bookings = try morganReinvestment(lines, context: context, preview: &preview)
        } else {
            bookings = try morganQuarterly(lines, context: context, preview: &preview)
        }
        guard !bookings.isEmpty || !(preview.skippedItems ?? []).isEmpty else {
            throw morganError("Der Beleg enthält keine unterstützten Buchungen.")
        }
        for booking in bookings {
            try Task.checkCancellation()
            guard booking.amount > 0 else { throw morganError("Buchungsbetrag muss positiv sein.") }
            let units = booking.taxes.map { TransactionUnit(type: "TAX", amount: decimalString($0), currency: "USD") }
            try appendImportTransaction(&preview, context, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: "USD", shares: decimalString(booking.shares),
                securityID: booking.securityID, units: units, note: booking.note)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: morganSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func morganError(_ message: String) -> PortfolioIOError { .invalid("Morgan Stanley: " + message) }

func morganValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

func morganOptional(_ lines: [String], _ pattern: String, label: String) throws -> [String]? {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count <= 1 else { throw morganError(label + " ist nicht eindeutig.") }
    return rows.first
}

func morganRequired(_ lines: [String], _ pattern: String, label: String) throws -> [String] {
    guard let row = try morganOptional(lines, pattern, label: label) else { throw morganError(label + " fehlt.") }
    return row
}

func morganSecurity(
    name: String, ticker: String? = nil, cusip: String? = nil, context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let known = context.existingSecurities + preview.securities
    let matches = known.filter { security in
        if let cusip { return security.wkn == cusip }
        return ticker == nil && security.name == name
    }
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    guard candidates.count <= 1 else { throw morganError("Wertpapierkennung ist mehreren Wertpapieren zugeordnet.") }
    let start = preview.securities.count
    var security: Security
    if let existing = candidates.first {
        security = existing
    } else {
        security = try importSecurity(&preview, context, name: name, ticker: ticker, currency: "USD")
    }
    guard security.currency == "USD", ticker == nil || security.ticker?.lowercased() == ticker?.lowercased(),
          cusip == nil || security.wkn == nil || security.wkn == cusip else {
        throw morganError("Ticker, CUSIP oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    if let cusip, preview.securities.count > start {
        // PP stores the nine-character CUSIP in the existing WKN field.
        security.wkn = cusip
        preview.securities[start] = security
    }
    return security
}

private func morganDate(_ raw: String) throws -> String {
    let fields = raw.split(separator: "-")
    let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    guard fields.count == 3, let day = Int(fields[0]), let month = months.firstIndex(of: fields[1].lowercased()),
          let year = Int(fields[2]) else { throw morganError("Ungültiges Buchungsdatum.") }
    return try importDate(String(format: "%04d-%02d-%02d", year, month + 1, day))
}

private func morganReinvestment(_ lines: [String], context: ImportContext, preview: inout ImportPreview) throws -> [MorganBooking] {
    let trade = try morganRequired(lines, "^You Bought (" + morganNumber + ") shares at " + morganDollar +
        " on Trade Date (" + morganNamedDate + ")$", label: "Wiederanlagekauf")
    let gross = try morganRequired(lines, "^Security Name: (.+?) Gross Proceeds: " + morganDollar + "$",
        label: "Wertpapiername und Bruttoertrag")
    let ticker = try morganRequired(lines, "^Trading Symbol: (" + morganTicker + ") Less Transaction Expense: " +
        morganDollar + "$", label: "Ticker und Transaktionskosten")
    let cusip = try morganOptional(lines, "^CUSIP: ([A-Z0-9]{9})(?: |$)", label: "CUSIP")?[1]
    let note = try morganOptional(lines, #"^.* (Order Reference #: .+)$"#, label: "Auftragsnummer")?[1]
    let shares = try morganValue(trade[1], precision: 8)
    let price = try morganValue(trade[2], precision: 12)
    let date = try morganDate(trade[3])
    let net = try morganValue(morganRequired(lines, "^Net Proceeds: " + morganDollar + "$", label: "Nettobetrag")[1])
    let earned = try morganValue(morganRequired(lines, "^Dividend Earned: " + morganDollar + "$", label: "Dividende")[1])
    let previous = try morganValue(morganRequired(lines, "^Current Share Balance: (" + morganNumber + ")$",
        label: "Ausschüttungsbestand")[1], precision: 8)
    let taxes = try lines.compactMap { regexFirst($0, "^IRS .+ Withholding: " + morganDollar + "$") }
        .map { try morganValue($0[1]) }
    let costs = try morganValue(ticker[2])
    let precision = trade[1].split(separator: ".").dropFirst().first?.count ?? 0
    let roundingAllowance = price / (2 * pow(Decimal(10), precision)) + Decimal(5) / 1000
    guard shares > 0, previous > 0, price > 0, net > 0, try morganValue(gross[2]) == earned,
          earned - costs == net, taxes.reduce(0, +) == costs, abs(shares * price - net) <= roundingAllowance else {
        throw morganError("Ausschüttung, Steuern und Wiederanlagebetrag stimmen nicht überein.")
    }
    let security = try morganSecurity(name: gross[1], ticker: ticker[1], cusip: cusip, context: context, preview: &preview)
    return [
        MorganBooking(type: "DIVIDENDS", date: date, amount: net, shares: previous, securityID: security.id, taxes: taxes),
        MorganBooking(type: "BUY", date: date, amount: net, shares: shares, securityID: security.id, note: note),
    ]
}

private func morganRelease(_ lines: [String], context: ImportContext, preview: inout ImportPreview) throws -> [MorganBooking] {
    guard let summary = lines.firstIndex(of: "Summary for Release"), let details = lines.firstIndex(of: "Transaction Detail"),
          summary < details else { throw morganError("Übersicht und Freigabedetails fehlen.") }
    let header = Array(lines[(summary + 1)..<details])
    let rows = Array(lines.dropFirst(details + 1))
    let identifier = try morganRequired(rows, "^Security Name: (.+?) Withheld Quantity: (" + morganNumber + ")$",
        label: "Wertpapier und einbehaltene Stückzahl")
    let ticker = try morganRequired(rows, "^Trading Symbol: (" + morganTicker + ")(?: |$)", label: "Ticker")[1]
    let cusip = try morganOptional(rows, "^CUSIP: ([A-Z0-9]{9})(?: |$)", label: "CUSIP")?[1]
    let award = try morganOptional(rows, #"^(Award ID: [A-Z0-9]+)(?: |$)"#, label: "Zuteilungsnummer")?[1]
    let dateRow = try morganRequired(rows, "^Release Date: (" + morganNamedDate + ")(?: |$)", label: "Freigabedatum")
    let date = try morganDate(dateRow[1])
    let released = try morganQuantity(rows, label: "Quantity Released")
    let withheld = try morganQuantity(rows, label: "Quantity Withheld", allowParentheses: true)
    let netShares = try morganQuantity(rows, label: "Net Quantity")
    let fmv = try morganValue(morganRequired(rows, "^\\*FMV @ Vest(?: / FMV Date)?: " + morganDollar + "(?: / " +
        morganNamedDate + ")?(?: .+)?$", label: "Fair Market Value")[1], precision: 8)
    let gain = try morganValue(morganRequired(rows, "^Total Gain \\(FMV x Quantity Released\\): " +
        morganDollar + "$", label: "Einlieferungswert")[1])
    let proceeds = try morganValue(morganRequired(rows, "^.* Withheld Quantity Value: " + morganDollar + "$",
        label: "Verkaufserlös")[1])
    let tax = try morganValue(morganRequired(rows, "^Total Tax Amount(?: Due)?: " + morganDollar + "$",
        label: "Steuerentnahme")[1])
    let payment = try morganValue(morganRequired(rows, "^Primary Payment Method: WTC " + morganDollar + "$",
        label: "Zahlung aus einbehaltenen Anteilen")[1])
    let awardPrice = try morganValue(morganRequired(rows, "^Total Aggregate Award Price: " + morganDollar + "$",
        label: "Ausübungspreis")[1])
    guard released > withheld, withheld > 0, netShares == released - withheld, fmv > 0, tax > 0, awardPrice == 0,
          rounded(released * fmv) == gain, rounded(withheld * fmv) == proceeds, payment == proceeds,
          try morganValue(identifier[2], precision: 8) == withheld,
          try morganQuantity(header, label: "Quantity Released") == released,
          try morganQuantity(header, label: "Quantity Withheld to Pay for Release") == withheld,
          try morganQuantity(header, label: "Net Quantity") == netShares else {
        throw morganError("Freigabe, einbehaltene Anteile und Beträge stimmen nicht überein.")
    }
    let residual = try morganRequired(rows, #"^\*{2,3}Residual Balance: (\()?"# + morganDollar + #"(\))?$"#,
        label: "Restbetrag")
    let remainder = try morganValue(residual[2]) * (residual[1].isEmpty ? 1 : -1)
    guard residual[1].isEmpty == residual[3].isEmpty, abs(proceeds - tax - remainder) <= Decimal(1) / 100 else {
        throw morganError("Verkaufserlös, Steuerentnahme und Restbetrag stimmen nicht überein.")
    }
    let security = try morganSecurity(name: identifier[1], ticker: ticker, cusip: cusip, context: context, preview: &preview)
    let taxNote = award.map { "Tax withheld to cover | " + $0 } ?? "Tax withheld to cover"
    return [
        MorganBooking(type: "DELIVERY_INBOUND", date: date, amount: gain, shares: released, securityID: security.id, note: award),
        MorganBooking(type: "SELL", date: date, amount: proceeds, shares: withheld, securityID: security.id, note: award),
        MorganBooking(type: "REMOVAL", date: date, amount: tax, note: taxNote),
    ]
}

private func morganQuantity(_ lines: [String], label: String, allowParentheses: Bool = false) throws -> Decimal {
    let amount = "(" + morganNumber + ")"
    let pattern = "^" + label + ": " + (allowParentheses ? "(\\()?" + amount + "(\\))?" : amount) + "$"
    let row = try morganRequired(lines, pattern, label: label)
    if allowParentheses && row[1].isEmpty != row[3].isEmpty { throw morganError("Stückzahl ist nicht eindeutig.") }
    return try morganValue(row[allowParentheses ? 2 : 1], precision: 8)
}
