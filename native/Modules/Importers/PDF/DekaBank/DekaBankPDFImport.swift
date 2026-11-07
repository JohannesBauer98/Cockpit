import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Daily statements based on DekaBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let dekaBankSource = "DekaBank Deutsche Girozentrale"
let dekaNumber = #"[0-9][0-9.,]*"#
let dekaDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let dekaISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let dekaIssuer = #"^\h*DekaBank(?:\h+Depot(?:service)?\b[^\r\n]*)?\h*$"#
private let dekaHeading = #"^(LASTSCHRIFTEINZUG|KAUF AUS ERTRAG|KAUF|VERKAUF|TAUSCH/KAUF|TAUSCH/VERKAUF|ERTRAGSAUSSCHÜTTUNG|ERTRAGSABRECHNUNG|AUSLIEFERUNG)(?: |$)"#

private enum DekaDayOrder: Int {
    case trade, swapPurchase, swapSale, reinvestment, dividend, refund
}

private struct DekaDayBooking {
    let order: DekaDayOrder
    let type: String
    let date: String
    let amount: Decimal
    let currency: String
    let shares: String
    let fund: DekaDayFund
    let units: [TransactionUnit]
    let note: String?
}

private struct DekaDayFund {
    let name: String
    let isin: String
    let currency: String
}

func isDekaBankDocument(_ raw: String) -> Bool {
    raw.contains("Deutsche Girozentrale") && regexFirst(raw, dekaIssuer, options: .anchorsMatchLines) != nil
}

func parseDekaBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isDekaBankDocument(raw) else { throw dekaError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
            .filter { !$0.isEmpty }
        if lines.contains(where: { $0.contains("Quartalsbericht") || $0.contains("Jahresdepotauszug per ") ||
            $0.contains("Umsatz-Jahresübersicht") || $0.contains("Depot-Auszug per ") }) {
            return try parseDekaBankReport(lines, context: context)
        }
        guard lines.contains("Depot-Tagesauszug") else { throw dekaError("Kein unterstützter Auszug erkannt.") }
        if lines.contains(where: { regexFirst($0, #"^(?:STORNO|STORNIERUNG|KORREKTUR)\b"#) != nil }) {
            throw dekaError("Korrekturbelege benötigen die ursprüngliche Buchung.")
        }
        let starts = lines.indices.compactMap { index in
            regexFirst(lines[index], dekaHeading).map { (index: index, heading: $0[1]) }
        }
        let settlementLines = lines.filter { $0.contains("Abrechnungstag:") }
        guard !starts.isEmpty, starts.count == settlementLines.count else {
            throw dekaError("Der Tagesauszug enthält nicht eindeutig zugeordnete Abrechnungen.")
        }
        var bookings: [DekaDayBooking] = []
        var usedPrintedPriceForFee = false
        for (offset, start) in starts.enumerated() {
            try Task.checkCancellation()
            let end = offset + 1 < starts.count ? starts[offset + 1].index : lines.count
            let block = Array(lines[start.index..<end])
            switch start.heading {
            case "AUSLIEFERUNG":
                throw dekaError("Auslieferungen ohne belegten Einstand bleiben gesperrt, wie im Original.")
            case "ERTRAGSAUSSCHÜTTUNG", "ERTRAGSABRECHNUNG":
                bookings += try dekaDividend(block)
            default:
                let (booking, priceFee) = try dekaTrade(block, heading: start.heading)
                bookings.append(booking)
                usedPrintedPriceForFee = usedPrintedPriceForFee || priceFee
            }
        }
        guard !bookings.isEmpty else { throw dekaError("Der Auszug enthält keine Buchungen.") }
        var preview = ImportPreview(source: dekaBankSource)
        if usedPrintedPriceForFee {
            preview.warnings.append("Der Ausgabeaufschlag ist wie in PP aus dem ausgewiesenen Anteilpreis berechnet.")
        }
        for booking in bookings.enumerated().sorted(by: {
            ($0.element.order.rawValue, $0.offset) < ($1.element.order.rawValue, $1.offset)
        }).map(\.element) {
            let security = try dekaSecurity(booking.fund.name, isin: booking.fund.isin,
                currency: booking.fund.currency, context: context, preview: &preview)
            try appendImportTransaction(&preview, context, type: booking.type, date: booking.date,
                amount: decimalString(booking.amount), currency: booking.currency, shares: booking.shares,
                securityID: security.id, units: booking.units, note: booking.note)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: dekaBankSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func dekaError(_ message: String) -> PortfolioIOError { .invalid("DekaBank: " + message) }

func dekaAmount(_ value: String) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: 2))
}

func dekaRequired(_ lines: [String], _ pattern: String, _ label: String) throws -> [String] {
    let rows = lines.compactMap { regexFirst($0, pattern) }
    guard rows.count == 1 else { throw dekaError(label + " fehlt oder ist mehrdeutig.") }
    return rows[0]
}

func dekaSecurity(
    _ name: String, isin: String, currency: String, context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard security.isin == isin, security.currency == currency else {
        throw dekaError("ISIN oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    return security
}

private func dekaBookingDate(_ lines: [String]) throws -> String {
    let row = try dekaRequired(lines, "^.*Abrechnungstag: ([0-9 .]+)$", "Abrechnungstag")
    return try importDate(row[1].replacingOccurrences(of: " ", with: ""))
}

private func dekaBookingNote(_ lines: [String]) throws -> String? {
    let notes = Set(lines.compactMap { regexFirst($0, #"^.*\b(Auftragsnummer: .+)$"#)?[1] })
    guard notes.count <= 1 else { throw dekaError("Mehrere Auftragsnummern in derselben Buchung.") }
    return notes.first
}

private func dekaFund(_ block: [String], currency: String, target: String? = nil) throws -> DekaDayFund {
    let fundLines: [String]
    if let target {
        guard let offset = block.firstIndex(of: target) else { throw dekaError("Tauschseite fehlt.") }
        fundLines = Array(block.dropFirst(offset + 1).prefix { $0 != "zu Lasten" && $0 != "zu Gunsten" })
    } else {
        fundLines = block
    }
    guard let title = fundLines.firstIndex(where: { regexFirst($0, "^(?:Bezeichnung|Fondsbezeichnung): .+$") != nil }),
          title + 1 < fundLines.count,
          let name = regexFirst(fundLines[title], "^(?:Bezeichnung|Fondsbezeichnung): (.+)$"),
          let isin = regexFirst(fundLines[title + 1], "^ISIN: (" + dekaISIN + ")(?: |$)")
    else { throw dekaError("Fondsname und ISIN sind nicht eindeutig belegt.") }
    return DekaDayFund(name: name[1], isin: isin[1], currency: currency)
}

private func dekaTax(_ lines: [String], currency: String) throws -> (direction: String, amount: Decimal)? {
    let rows = lines.compactMap {
        regexFirst($0, "^([+-]) *Verrechnete Steuern ([A-Z]{3}) (" + dekaNumber + ")(?: |$)")
    }
    guard rows.count <= 1 else { throw dekaError("Mehrere Steuerbeträge in derselben Buchung.") }
    guard let row = rows.first else { return nil }
    guard row[2] == currency else { throw dekaError("Steuerwährung widerspricht der Kontowährung.") }
    return (row[1], try dekaAmount(row[3]))
}

private func dekaTrade(_ lines: [String], heading: String) throws -> (DekaDayBooking, Bool) {
    let swap = heading.hasPrefix("TAUSCH/")
    let sale = heading.hasSuffix("VERKAUF")
    let date = try dekaBookingDate(lines)
    let paymentPattern = "^(?:= *)?(Einzugsbetrag|Auszahlungsbetrag|Abrechnungsbetrag) ([A-Z]{3}) (" +
        dekaNumber + ")(?: |$)"
    let payments = lines.compactMap { regexFirst($0, paymentPattern) }
    guard let payment = payments.first else { throw dekaError("Kontobetrag fehlt.") }
    let currency = try importCurrency(payment[2])
    let amount = try dekaAmount(payment[3])
    guard amount > 0, sale ? payment[1] != "Einzugsbetrag" : payment[1] != "Auszahlungsbetrag" else {
        throw dekaError("Zahlungsart und Betrag passen nicht zur Buchung.")
    }
    let shares = try dekaRequired(lines, "^.*Anteilumsatz: (-?)(" + dekaNumber + ")$", "Anteilumsatz")
    guard sale == (shares[1] == "-"), decimalValue(try importNumber(shares[2], locale: "de")) > 0 else {
        throw dekaError("Vorzeichen oder Stückzahl passt nicht zur Buchungsart.")
    }
    let pricePattern = "([A-Z]{3}) (" + dekaNumber + ") Anteilumsatz: -?" + dekaNumber + "$"
    let priceRow = lines.compactMap { regexFirst($0, pricePattern) }.first
    let standalonePrices = lines.indices.compactMap { index -> [String]? in
        guard index + 1 < lines.count,
              regexFirst(lines[index], #"^Kurs(?:/Kaufpreis)?(?: Bestand alt: .+)?$"#) != nil else { return nil }
        return regexFirst(lines[index + 1], "^([A-Z]{3}) (" + dekaNumber + ")(?: |$)")
    }
    let standalonePrice = standalonePrices.count == 1 ? standalonePrices.first : nil
    guard let securityCurrency = (priceRow ?? standalonePrice)?[1] else {
        throw dekaError("Wertpapierwährung fehlt.")
    }
    let fund = try dekaFund(lines, currency: securityCurrency, target: swap ? (sale ? "zu Lasten" : "zu Gunsten") : nil)
    let tax = try dekaTax(lines, currency: currency)
    var units: [TransactionUnit] = []
    if let tax {
        guard tax.amount <= amount else { throw dekaError("Steuerbetrag übersteigt den Kontobetrag.") }
        units.append(TransactionUnit(type: "TAX", amount: decimalString(tax.amount), currency: currency))
    }
    var priceFee = false
    if let fee = lines.compactMap({ regexFirst($0, "^Ausgabeaufschlag: (" + dekaNumber + ")%$") }).first {
        guard let priceRow, priceRow[1] == currency, !swap else {
            throw dekaError("Der Ausgabeaufschlag hat keine belegte Preisgrundlage.")
        }
        let percent = decimalValue(try importNumber(fee[1], locale: "de", precision: 8))
        let price = decimalValue(try importNumber(priceRow[2], locale: "de", precision: 8))
        let charge = rounded(price * percent / (100 + percent))
        guard charge <= amount else { throw dekaError("Der Ausgabeaufschlag übersteigt den Kontobetrag.") }
        if percent > 0 {
            priceFee = true
            units.append(TransactionUnit(type: "FEE", amount: decimalString(charge), currency: currency))
        }
    }
    if securityCurrency != currency {
        guard swap, !sale, units.isEmpty else { throw dekaError("Dieser Fremdwährungsfall ist nicht eindeutig belegt.") }
        let fx = try dekaRequired(lines, "^Abrechnungsbetrag " + currency + " (" + dekaNumber + ") " +
            securityCurrency + " (" + dekaNumber + ")(?: |$)", "Fremdwährungsbrutto")
        guard let fxIndex = lines.firstIndex(where: { $0.hasPrefix("Devisenkurs") }), fxIndex + 1 < lines.count,
              let quote = regexFirst(lines[fxIndex + 1], "^" + securityCurrency + " (" + dekaNumber + ")$") else {
            throw dekaError("Der zur Abrechnung gehörende Devisenkurs fehlt.")
        }
        let factor = decimalValue(try importNumber(quote[1], locale: "de", precision: 10))
        let foreign = try dekaAmount(fx[2])
        guard factor > 0, try dekaAmount(fx[1]) == amount, rounded(foreign / factor) == amount else {
            throw dekaError("Fremdwährungsbrutto und Wechselkurs stimmen nicht überein.")
        }
        units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(amount), currency: currency,
            forexAmount: decimalString(foreign), forexCurrency: securityCurrency,
            exchangeRate: decimalString(rounded(1 / factor, scale: 10))), at: 0)
    }
    let order: DekaDayOrder = swap ? (sale ? .swapSale : .swapPurchase) : .trade
    return (DekaDayBooking(order: order, type: sale ? "SELL" : "BUY", date: date, amount: amount,
        currency: currency, shares: try importNumber(shares[2], locale: "de"),
        fund: fund, units: units, note: try dekaBookingNote(lines)), priceFee)
}

private func dekaDividend(_ lines: [String]) throws -> [DekaDayBooking] {
    let payout = try dekaRequired(lines, "^Ausschüttung ([A-Z]{3}) (" + dekaNumber + ")(?: |$)", "Bruttoausschüttung")
    let currency = try importCurrency(payout[1])
    let gross = try dekaAmount(payout[2])
    let date = try dekaBookingDate(lines)
    let quantity = lines.compactMap { regexFirst($0, "^Anteilbestand am Ertragstermin: (" + dekaNumber + ")$") }
    let shares = try (quantity.isEmpty
        ? dekaRequired(lines, "^.* Bestand alt: (" + dekaNumber + ")$", "Ausschüttungsbestand")
        : dekaRequired(lines, "^Anteilbestand am Ertragstermin: (" + dekaNumber + ")$", "Ausschüttungsbestand"))[1]
    let units = try importNumber(shares, locale: "de")
    let fund = try dekaFund(lines, currency: currency)
    let tax = try dekaTax(lines, currency: currency)
    let withheld = tax?.direction == "-" ? tax?.amount ?? 0 : 0
    let refunded = tax?.direction == "+" ? tax?.amount ?? 0 : 0
    let net = gross - withheld
    guard net >= 0 else { throw dekaError("Die Steuer übersteigt die Ausschüttung.") }
    let note = try dekaBookingNote(lines)
    var bookings = [DekaDayBooking(order: .dividend, type: "DIVIDENDS", date: date, amount: net, currency: currency,
        shares: units, fund: fund, units: withheld == 0 ? [] : [
            TransactionUnit(type: "TAX", amount: decimalString(withheld), currency: currency),
        ], note: note)]
    if refunded > 0 {
        bookings.append(DekaDayBooking(order: .refund, type: "TAX_REFUND", date: date, amount: refunded,
            currency: currency, shares: units, fund: fund, units: [], note: note))
    }
    let reinvest = lines.compactMap { regexFirst($0, "^(?:= *)?Wiederanlagebetrag ([A-Z]{3}) (" +
        dekaNumber + ")(?: |$)") }
    guard reinvest.count <= 1 else { throw dekaError("Die Wiederanlage ist nicht eindeutig.") }
    if let row = reinvest.first {
        let amount = try dekaAmount(row[2])
        guard row[1] == currency, amount == net + refunded else {
            throw dekaError("Wiederanlage, Ausschüttung und Steuern stimmen nicht überein.")
        }
        if amount > 0 {
            let purchased = try dekaRequired(lines, "^.*Anteilumsatz: (" + dekaNumber + ")$", "Anteile der Wiederanlage")
            let purchaseNote = note.map { $0 + " | Wiederanlage" } ?? "Wiederanlage"
            bookings.append(DekaDayBooking(order: .reinvestment, type: "BUY", date: date, amount: amount,
                currency: currency, shares: try importNumber(purchased[1], locale: "de"), fund: fund,
                units: [], note: purchaseNote))
        }
    }
    return bookings
}
