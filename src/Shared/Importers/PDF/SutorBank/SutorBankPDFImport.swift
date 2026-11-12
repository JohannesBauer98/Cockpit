import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statements based on SutorBankGmbHPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let sutorSource = "Sutor Bank GmbH / justTRADE"
let sutorISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let sutorNumber = #"[0-9][0-9.,]*"#
let sutorDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let sutorTradeHeading = #"^(?:ABRECHNUNG KRYPTOHANDEL|WERTPAPIERABRECHNUNG|Wertpapier Abrechnung (?:Kauf|Verkauf)|Fälligkeit/Verfall)$"#
private let sutorNamedDay = #"[0-9]{1,2}\.? [A-Za-zäöüÄÖÜ]+ [0-9]{4}"#

struct SutorFund {
    let name: String
    var isin: String? = nil
    var wkn: String? = nil
    var currency = "EUR"
    var ticker: String? = nil
    var coinID: String? = nil
}

struct SutorBooking {
    let type: String
    let date: String
    let amount: String
    var currency = "EUR"
    var shares = "0"
    var fund: SutorFund? = nil
    var note: String? = nil
    var exDate: String? = nil
    var units: [TransactionUnit] = []

    func append(to preview: inout ImportPreview, context: ImportContext) throws {
        let security = try fund.map { try sutorSecurity($0, context: context, preview: &preview) }
        try appendImportTransaction(&preview, context, type: type, date: date, amount: amount, currency: currency,
            shares: shares, securityID: security?.id, units: units, note: note)
        if let exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
    }
}

func isSutorBankDocument(_ raw: String) -> Bool {
    regexFirst(raw, #"^\h*(?:(?:Herr |Frau )?justTRADE\h*$|SUTOR BANK\b|Sutor Bank\b|Sutor fairriester 2\.0\b)"#,
        options: .anchorsMatchLines) != nil
}

func parseSutorBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        guard isSutorBankDocument(raw) else { throw sutorError("Absender fehlt.") }
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping }
            .filter { !$0.isEmpty }
        if lines.contains(where: { regexFirst($0, #"^(?:Kapitalveränderung|Übernahme|Fusion|Storno|Korrektur)\b"#) != nil }) {
            throw sutorError("Kapitalmaßnahmen und Korrekturbelege benötigen eine Zuordnung zum ursprünglichen Bestand.")
        }
        let starts = lines.indices.filter { regexFirst(lines[$0], sutorTradeHeading) != nil }
        let bookings: [SutorBooking]
        if !starts.isEmpty {
            let settlements = lines.filter { $0.hasPrefix("Ausmachender Betrag") }
            guard starts.count == settlements.count else { throw sutorError("Abrechnungsbeträge sind nicht eindeutig zugeordnet.") }
            bookings = try starts.enumerated().map { offset, start in
                let end = offset + 1 < starts.count ? starts[offset + 1] : lines.count
                return try sutorTrade(Array(lines[start..<end]))
            }
        } else if lines.contains(where: { $0.hasPrefix("Abrechnung Vorabpauschale") }) {
            bookings = [try sutorAdvanceTax(lines)]
        } else if lines.contains(where: { $0.hasPrefix("Steuerausgleich nach") }) {
            bookings = [try sutorTaxAdjustment(lines)]
        } else if lines.contains(where: { $0.hasPrefix("Dividende - ") }) {
            bookings = [try sutorDividend(lines)]
        } else if lines.contains(where: { $0.contains("Umsätze ") || $0.hasPrefix("Sutor fairriester 2.0") }) {
            bookings = try parseSutorBankStatement(lines)
        } else {
            throw sutorError("Dieser Belegtyp ist noch nicht belegt.")
        }
        guard !bookings.isEmpty else { throw sutorError("Der Beleg enthält keine unterstützten Buchungen.") }
        var preview = ImportPreview(source: sutorSource)
        for booking in bookings {
            try Task.checkCancellation()
            try booking.append(to: &preview, context: context)
        }
        return preview
    } catch {
        var preview = ImportPreview(source: sutorSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

func sutorError(_ message: String) -> PortfolioIOError { .invalid("Sutor Bank: " + message) }

func sutorAmount(_ value: String) throws -> String {
    try importNumber(value, locale: "de", precision: 2)
}

private func sutorOptional(_ lines: [String], _ pattern: String, label: String) throws -> [String]? {
    let matches = lines.compactMap { regexFirst($0, pattern) }
    guard matches.count <= 1 else { throw sutorError(label + " ist nicht eindeutig.") }
    return matches.first
}

private func sutorRequired(_ lines: [String], _ pattern: String, label: String) throws -> [String] {
    guard let row = try sutorOptional(lines, pattern, label: label) else { throw sutorError(label + " fehlt.") }
    return row
}

private func sutorSecurity(_ fund: SutorFund, context: ImportContext, preview: inout ImportPreview) throws -> Security {
    if let ticker = fund.ticker, let coinID = fund.coinID {
        let matches = (context.existingSecurities + preview.securities).filter {
            $0.ticker?.caseInsensitiveCompare(ticker) == .orderedSame || ($0.ticker == nil && $0.name == fund.name)
        }
        let eligible = matches.filter { $0.currency == fund.currency && $0.isin == nil && $0.wkn == nil }
        let active = eligible.filter { $0.retired != true }
        let candidates = active.isEmpty ? eligible : active
        guard candidates.count <= 1, matches.isEmpty || !candidates.isEmpty else {
            throw sutorError("Kryptokennung oder Währung ist widersprüchlich.")
        }
        if let existing = candidates.first { return existing }
        let security = Security(id: UUID().uuidString.lowercased(), name: fund.name, currency: fund.currency,
            ticker: ticker, feed: "COINGECKO", feedProperties: ["COINGECKOCOINID": coinID])
        preview.securities.append(security)
        return security
    }
    let security = try importSecurity(&preview, context, name: fund.name, isin: fund.isin, wkn: fund.wkn,
        currency: fund.currency)
    guard security.currency == fund.currency, fund.isin == nil || security.isin == fund.isin,
          fund.wkn == nil || security.wkn == nil || security.wkn == fund.wkn else {
        throw sutorError("Wertpapierkennung oder Währung ist widersprüchlich.")
    }
    return security
}

private func sutorDate(_ value: String, time: String? = nil) throws -> String {
    let suffix = time.map { "T" + $0 } ?? ""
    if let named = regexFirst(value, #"^([0-9]{1,2})\.? ([A-Za-zäöüÄÖÜ]+) ([0-9]{4})$"#) {
        let months = [["jan", "januar"], ["feb", "februar"], ["mar", "mär", "märz", "mrz"], ["apr", "april"],
            ["mai", "may"], ["jun", "juni"], ["jul", "juli"], ["aug", "august"], ["sep", "sept", "september"],
            ["okt", "oct", "oktober"], ["nov", "november"], ["dez", "dec", "dezember"]]
        guard let month = months.firstIndex(where: { $0.contains(named[2].lowercased()) }), let day = Int(named[1]) else {
            throw sutorError("Unbekannter Monat im Buchungsdatum.")
        }
        return try importDate(String(format: "%@-%02d-%02d", named[3], month + 1, day) + suffix)
    }
    return try importDate(value.replacingOccurrences(of: " ", with: "") + suffix)
}

private func sutorProduct(_ lines: [String], currency: String) throws -> SutorFund {
    let product = try sutorRequired(lines, #"^Produktbezeichnung - (.+)$"#, label: "Produktbezeichnung")[1]
    let name = product.hasSuffix(":") ? String(product.dropLast()) : product
    let isin = try sutorRequired(lines, #"^Internationale Wertpapierkennnummer(?: \(ISIN\):)? ("# +
        sutorISIN + ")$", label: "ISIN")[1]
    return SutorFund(name: name, isin: isin, currency: currency)
}

private func sutorTrade(_ lines: [String]) throws -> SutorBooking {
    guard let heading = lines.first else { throw sutorError("Handelsart fehlt.") }
    let crypto = heading == "ABRECHNUNG KRYPTOHANDEL"
    let maturity = heading == "Fälligkeit/Verfall"
    let direction: String
    if maturity {
        direction = "Verkauf"
    } else {
        direction = try sutorRequired(lines, #"^(?:Transaktionsart: |Wertpapier Abrechnung )(Kauf|Verkauf)$"#,
            label: "Handelsart")[1]
    }
    let fund: SutorFund
    if crypto {
        let ticker = try sutorRequired(lines, #"^Kennung: ([A-Z0-9]+)$"#, label: "Kryptokennung")[1]
        let name = try sutorRequired(lines, #"^Produktbezeichnung - (.+)$"#, label: "Kryptowert")[1]
        let currency = try sutorRequired(lines, #"^Währung: ([A-Z]{3})$"#, label: "Handelswährung")[1]
        guard let coin = ["BTC": ("bitcoin", "Bitcoin"), "XLM": ("stellar", "Stellar")][ticker], name == coin.1 else {
            throw sutorError("Kryptokennung und Produktbezeichnung sind nicht belegt.")
        }
        fund = SutorFund(name: name, currency: currency, ticker: ticker, coinID: coin.0)
    } else if heading.hasPrefix("Wertpapier Abrechnung ") {
        let identity = "^Stück " + sutorNumber + " (.+) (" + sutorISIN + #") \(([A-Z0-9]{6})\)$"#
        let position = try sutorRequired(lines, identity, label: "Wertpapier")
        guard let index = lines.firstIndex(of: position[0]), index + 1 < lines.count else {
            throw sutorError("Wertpapierbezeichnung ist unvollständig.")
        }
        let continuation = lines[index + 1]
        let currency = try sutorRequired(lines, "^Ausführungskurs " + sutorNumber + " ([A-Z]{3})$",
            label: "Handelswährung")[1]
        let name = continuation.hasPrefix("Handels-/Ausführungsplatz") ? position[1] : position[1] + " " + continuation
        fund = SutorFund(name: name, isin: position[2], wkn: position[3], currency: currency)
    } else {
        let pattern = maturity ? "^Rückzahlungskurs ([A-Z]{3}) " + sutorNumber + "$" : "^Währung: ([A-Z]{3})$"
        let currency = try sutorRequired(lines, pattern, label: "Handelswährung")[1]
        fund = try sutorProduct(lines, currency: currency)
    }
    let shares = try sutorRequired(lines, #"^(?:Stück|Anzahl)(?:\s*/\s*Nominale:?)? ("# + sutorNumber +
        ")(?: |$)", label: "Stückzahl")[1]
    let date: String
    if maturity {
        date = try sutorDate(sutorRequired(lines, "^Valutadatum (" + sutorNamedDay + ")$", label: "Valutadatum")[1])
    } else {
        let day = #"[0-9]{2}\. *[0-9]{2}\. *[0-9]{4}"#
        let pattern = #"^(?:Orderausführung Datum */ *Zeit:|Schlusstag/-Zeit) ("# + day + "|" + sutorNamedDay +
            #") ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: |$)"#
        let row = try sutorRequired(lines, pattern, label: "Ausführungszeit")
        date = try sutorDate(row[1], time: row[2])
    }
    let payment = try sutorSettlement(lines)
    let note = try sutorOptional(lines, #"^((?:Handelsreferenz:|Referenz) .+)$"#, label: "Handelsreferenz")?[1]
    let units = try sutorCharges(lines, currency: payment.currency)
    return SutorBooking(type: direction == "Verkauf" ? "SELL" : "BUY", date: date, amount: payment.amount,
        currency: payment.currency, shares: try importNumber(shares, locale: "de"), fund: fund, note: note, units: units)
}

private func sutorSettlement(_ lines: [String]) throws -> (currency: String, amount: String) {
    let pattern = "^Ausmachender Betrag(?:: (€)(" + sutorNumber + ")| ([A-Z]{3}) (" + sutorNumber +
        ")| (" + sutorNumber + ")-? ([A-Z]{3}))$"
    let row = try sutorRequired(lines, pattern, label: "Abrechnungsbetrag")
    if !row[1].isEmpty { return ("EUR", try sutorAmount(row[2])) }
    if !row[3].isEmpty { return (row[3], try sutorAmount(row[4])) }
    return (row[6], try sutorAmount(row[5]))
}

private func sutorCharges(_ lines: [String], currency: String) throws -> [TransactionUnit] {
    func charge(_ label: String) throws -> String? {
        let pattern = "^.*?" + label + "(?:: ?(€)(" + sutorNumber + ")| : ([A-Z]{3}) (" + sutorNumber +
            ")|:? ([A-Z]{3}) (" + sutorNumber + "))-?$"
        guard let row = try sutorOptional(lines, pattern, label: label) else { return nil }
        let code = row[1].isEmpty ? (row[3].isEmpty ? row[5] : row[3]) : "EUR"
        guard code == currency else { throw sutorError("Gebühr oder Steuer hat eine abweichende Währung.") }
        return try sutorAmount(row[2].isEmpty ? (row[4].isEmpty ? row[6] : row[4]) : row[2])
    }
    var taxes = try ["Kapitalertragssteuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap(charge)
    let withheld = try charge("Einbehaltende Quellensteuer")
    let creditable = try charge("Anrechenbare Quellensteuer")
    if let tax = withheld ?? creditable { taxes.append(tax) }
    var fees = try ["Zahlungsprovision", "Tradinggebühren", "WP-Kommission"].compactMap(charge)
    let orderFee = try charge("Orderprovision")
    let discount = try sutorOptional(lines, #"^Rabatt \(inkl\. Rückvergütung\): - €("# + sutorNumber + ")$",
        label: "Gebührenrabatt")
    if let discount {
        guard let orderFee, currency == "EUR" else { throw sutorError("Gebührenrabatt hat keine zugeordnete Provision.") }
        let net = decimalValue(orderFee) - decimalValue(try sutorAmount(discount[1]))
        guard net >= 0 else { throw sutorError("Gebührenrabatt übersteigt die Provision.") }
        if net > 0 { fees.insert(decimalString(net), at: 0) }
    } else if let orderFee {
        fees.append(orderFee)
    }
    return [("TAX", taxes), ("FEE", fees)].flatMap { type, values in
        values.filter { decimalValue($0) > 0 }.map { TransactionUnit(type: type, amount: $0, currency: currency) }
    }
}

private func sutorDividend(_ lines: [String]) throws -> SutorBooking {
    let fund = try sutorProduct(lines, currency: "EUR")
    let shares = try sutorRequired(lines, "^Anzahl/Nominale (" + sutorNumber + ")$", label: "Stückzahl")[1]
    let date = try sutorDate(sutorRequired(lines, "^Valutadatum (" + sutorNamedDay + ")$", label: "Valutadatum")[1])
    let ex = try sutorOptional(lines, "^Ex Datum - Tag (" + sutorNamedDay + ")$", label: "Ex-Tag")
    let note = try sutorRequired(lines, #"^Dividende - (Vierteljährlich|Jährlich|Monatlich|Interim)$"#,
        label: "Ausschüttungsart")[1]
    let payment = try sutorSettlement(lines)
    let units = try sutorCharges(lines, currency: payment.currency)
    let gross = try sutorRequired(lines, "^Dividendengutschrift ([A-Z]{3}) (" + sutorNumber + ")$",
        label: "Bruttoausschüttung")
    let deductions = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross[1] == payment.currency, try decimalValue(sutorAmount(gross[2])) == decimalValue(payment.amount) + deductions else {
        throw sutorError("Ausschüttung, Steuern und Zahlbetrag stimmen nicht überein.")
    }
    return SutorBooking(type: "DIVIDENDS", date: date, amount: payment.amount, currency: payment.currency,
        shares: try importNumber(shares, locale: "de"), fund: fund, note: note,
        exDate: try ex.map { try sutorDate($0[1]) }, units: units)
}

private func sutorAdvanceTax(_ lines: [String]) throws -> SutorBooking {
    let name = try sutorRequired(lines, "^Name (.+)$", label: "Wertpapierbezeichnung")
    let isin = try sutorRequired(lines, "^ISIN (" + sutorISIN + ")$", label: "ISIN")
    guard let start = lines.firstIndex(of: name[0]), let end = lines.firstIndex(of: isin[0]), (1...2).contains(end - start) else {
        throw sutorError("Name und ISIN der Vorabpauschale sind nicht eindeutig zugeordnet.")
    }
    let title = ([name[1]] + lines[(start + 1)..<end]).joined(separator: " ")
    let currency = try sutorRequired(lines, "^Monat .* Vorabpauschale in ([A-Z]{3})$", label: "Währung")[1]
    let balance = try sutorOptional(lines, "^Jahresnettobestand (" + sutorNumber + ") .+$", label: "Jahresnettobestand")
    let shares = try balance?[1] ?? sutorRequired(lines,
        "^(?:Januar|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember) (" +
        sutorNumber + ") " + sutorNumber + " " + sutorNumber + "$", label: "Monatsbestand")[1]
    let date = try sutorDate(sutorRequired(lines, "^Tag des Zuflusses (" + sutorNamedDay + ")$", label: "Zuflussdatum")[1])
    let amount = try sutorRequired(lines, "^Aufgrund nachstehender Abrechnung buchen wir zu Ihren Lasten €(" +
        sutorNumber + ")$", label: "Steuerbetrag")[1]
    guard currency == "EUR" else { throw sutorError("Vorabpauschale hat eine abweichende Währung.") }
    return SutorBooking(type: "TAXES", date: date, amount: try sutorAmount(amount),
        shares: try importNumber(shares, locale: "de"), fund: SutorFund(name: title, isin: isin[1]))
}

private func sutorTaxAdjustment(_ lines: [String]) throws -> SutorBooking {
    let note = try sutorRequired(lines, #"^(Steuerausgleich nach §43a EstG)$"#, label: "Steuerausgleich")[1]
    let payment = try sutorSettlement(lines)
    let date = try sutorDate(sutorRequired(lines, "^Valutatag Datum: (" + sutorDay + ")$", label: "Valutadatum")[1])
    let pattern = "^(Aktienverlusttopf|Verlusttopf Sonstige|Freistellungsauftrag|Quellensteuertopf): €(" +
        sutorNumber + ") €(" + sutorNumber + ")$"
    let pots = lines.compactMap { regexFirst($0, pattern) }
    let reduced = try pots.contains { try decimalValue(sutorAmount($0[2])) > decimalValue(sutorAmount($0[3])) }
    guard pots.count == 4, Set(pots.map { $0[1] }).count == pots.count, reduced else {
        throw sutorError("Der Steuerausgleich ist keine belegte Erstattung.")
    }
    return SutorBooking(type: "TAX_REFUND", date: date, amount: payment.amount, currency: payment.currency, note: note)
}
