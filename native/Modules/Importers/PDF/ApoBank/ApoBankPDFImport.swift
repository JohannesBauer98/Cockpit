import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement variants based on ApoBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let apoSource = "apoBank - Deutsche Apotheker- und Ärztebank eG"
private let apoDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
private let apoNumber = #"(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)(?:,[0-9]+)?"#
private let apoISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#

func isApoBankDocument(_ raw: String) -> Bool {
    guard raw.contains("apoBank") else { return false }
    let text = apoText(raw)
    return !apoMatches(text, #"^apoBank \| 40540 Düsseldorf(?: |$)"#).isEmpty
        || (!apoMatches(text, #"^www\.apobank\.de$"#).isEmpty
            && !apoMatches(text, #"^Deutsche Apotheker- und Ärztebank eG(?: |$)"#).isEmpty)
}

func parseApoBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: apoSource)
    do {
        let text = apoText(raw)
        _ = try apoOne(text, #"^Zentrale Postanschrift$"#, "Bankanschrift")
        let trade = try apoOptional(text, #"^Wertpapierabrechnung$"#, "Wertpapierabrechnung")
        let income = try apoOptional(text, #"^Bardividende$"#, "Bardividende")
        guard (trade != nil) != (income != nil) else {
            throw apoInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        let note = try apoReference(text)
        if trade != nil {
            try parseApoTrade(text, note: note, context: context, result: &result)
        } else {
            try parseApoDividend(text, note: note, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: apoSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func apoText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

private func apoInvalid(_ message: String) -> PortfolioIOError {
    .invalid("apoBank: " + message)
}

private func apoMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

private func apoOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = apoMatches(text, pattern)
    guard rows.count <= 1 else { throw apoInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

private func apoOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try apoOptional(text, pattern, label) else {
        throw apoInvalid("\(label) fehlt.")
    }
    return row
}

private func apoDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

private func apoReference(_ text: String) throws -> String? {
    let rows = apoMatches(
        text, "^[0-9]+ +[0-9]+ +/ +(?:\\S+ +)?([0-9]+) +\(apoDay) +([0-9]+) */ *[0-9]+$")
    let firstPage = rows.filter { $0[2] == "1" }
    guard firstPage.count <= 1 else { throw apoInvalid("Referenz der ersten Seite ist mehrdeutig.") }
    return (firstPage.first ?? rows.first).map { "Ref.-Nr.: " + $0[1] }
}

private func apoSecurity(
    _ text: String, dividend: Bool, currency: String, accountCurrency: String,
    context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let delimiter = dividend ? " " : ": "
    let identity = try apoOne(
        text, "^ISIN\(delimiter)(\(apoISIN))\\nWKN\(delimiter)([A-Z0-9]{6})$", "ISIN und WKN")
    let before = text.components(separatedBy: identity[0])[0]
    let title = try apoOne(before, "^Wertpapierbezeichnung\(delimiter)([^\\n]+)$", "Wertpapiername")[1]
    let name: String
    if dividend {
        let lines = before.components(separatedBy: "\n")
        guard let index = lines.firstIndex(of: "Wertpapierbezeichnung " + title) else {
            throw apoInvalid("Wertpapiername ist unvollständig.")
        }
        let continuation = lines.dropFirst(index + 1).first(where: { !$0.isEmpty })
        name = [title, continuation].compactMap { $0 }.joined(separator: " ")
    } else {
        name = title
    }
    let security = try importSecurity(&result, context, name: name, isin: identity[1], wkn: identity[2], currency: currency)
    guard security.isin == nil || security.isin == identity[1],
          security.currency == currency || security.currency == accountCurrency else {
        throw apoInvalid("ISIN oder Wertpapierwährung widerspricht dem Bestand.")
    }
    return security
}

private func parseApoTrade(
    _ text: String, note: String?, context: ImportContext, result: inout ImportPreview
) throws {
    let buy = try apoOne(text, #"^Transaktion: (Kauf|Verkauf)$"#, "Handelsrichtung")[1] == "Kauf"
    let quantity = try apoOne(text, "^Nominal / Stück: (\(apoNumber))$", "Stückzahl")[1]
    let shares = try apoDecimal(quantity, precision: 8)
    let quote = try apoOne(text, "^Ausführungspreis: ([A-Z]{3}) (\(apoNumber))$", "Ausführungskurs")
    let gross = try apoOne(text, "^Kurswert: ([A-Z]{3}) (-?\(apoNumber))$", "Kurswert")
    let total = try apoOne(text, "^Ausmachender Betrag: ([A-Z]{3}) (-?\(apoNumber))$", "Abrechnungsbetrag")
    let cash = try apoOne(
        text, "^(Gutschrift|Belastung) - ([A-Z]{3}) .+ ([A-Z]{3}) (-?\(apoNumber))$",
        "Kontogutschrift oder -belastung")
    let price = try apoDecimal(quote[2], precision: 8)
    let signedGross = try apoDecimal(gross[2])
    // The printed unit price may be rounded. Use market value, settlement, and account amounts as the authority.
    let pricePlaces = quote[2].split(separator: ",").dropFirst().first?.count ?? 0
    let priceTolerance = Decimal(sign: .plus, exponent: -pricePlaces - 1, significand: 5)
    let totalTolerance = shares * priceTolerance + Decimal(string: "0.005")!
    let signedTotal = try apoDecimal(total[2])
    let signedNet = try apoDecimal(cash[4])
    let currency = cash[3]
    guard shares > 0, price > 0, (cash[1] == "Belastung") == buy, cash[2] == currency,
          gross[1] == quote[1], total[1] == gross[1], signedGross == signedTotal,
          (buy ? signedGross < 0 && signedNet < 0 : signedGross > 0 && signedNet > 0),
          abs(shares * price - abs(signedGross)) <= totalTolerance else {
        throw apoInvalid("Ausführungskurs, Kurswert oder Abrechnungsbeträge widersprechen einander.")
    }
    let fx = try apoOptional(text, "^Devisenkurs: ([A-Z]{3})/([A-Z]{3}) (\(apoNumber))$", "Devisenkurs")
    let security = try apoSecurity(
        text, dividend: false, currency: gross[1], accountCurrency: currency, context: context, result: &result)
    var units: [TransactionUnit] = []
    if currency != gross[1] {
        guard !buy, let fx, fx[1] == currency, fx[2] == gross[1] else {
            throw apoInvalid("Fremdwährungsabrechnung ohne eindeutig unterstützte Kursangabe.")
        }
        let rate = try apoDecimal(fx[3], precision: 10)
        let forexGross = rounded(signedNet * rate)
        guard rate > 0, rounded(signedGross / rate) == signedNet,
              abs(forexGross - signedGross) <= Decimal(string: "0.01")! else {
            throw apoInvalid("Devisenkurs widerspricht dem Abrechnungsbetrag.")
        }
        if security.currency != currency {
            units.append(TransactionUnit(
                type: "GROSS_VALUE", amount: decimalString(signedNet), currency: currency,
                forexAmount: decimalString(forexGross), forexCurrency: gross[1],
                exchangeRate: decimalString(rounded(1 / rate, scale: 10))))
        }
    } else if fx != nil || signedNet != signedTotal {
        throw apoInvalid("Abrechnungsbetrag und Kontoausweis widersprechen einander.")
    }
    let day = try apoOne(text, "^Schlusstag: (\(apoDay))$", "Schlusstag")[1]
    let value = try apoOne(text, "^Valuta: (\(apoDay))$", "Valuta")[1]
    let date = try importDate(day)
    if let execution = try apoOptional(
        text, "^Am (\(apoDay)) haben wir für Sie folgende Transaktion ausgeführt:$", "Ausführungstag"),
       execution[1] != day {
        throw apoInvalid("Ausführungstag und Schlusstag widersprechen einander.")
    }
    guard try importDate(value) >= date else { throw apoInvalid("Valuta liegt vor dem Schlusstag.") }
    try appendImportTransaction(
        &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(abs(signedNet)),
        currency: currency, shares: decimalString(shares), securityID: security.id, units: units, note: note)
}

private func parseApoDividend(
    _ text: String, note: String?, context: ImportContext, result: inout ImportPreview
) throws {
    let shares = try apoOne(text, "^Nominal/Stück (\(apoNumber)) ST$", "Stückzahl")[1]
    let quantity = try apoDecimal(shares, precision: 8)
    let currency = try apoOne(text, #"^Währung ([A-Z]{3})$"#, "Ausschüttungswährung")[1]
    let distribution = try apoOne(text, "^Ausschüttung \(currency) (\(apoNumber)) pro Stück$", "Stückdividende")[1]
    let gross = try apoOne(text, "^Bruttobetrag \(currency) (\(apoNumber))$", "Bruttoausschüttung")[1]
    let net = try apoOne(text, "^Netto-Betrag \(currency) (\(apoNumber))$", "Nettoausschüttung")[1]
    let booked = try apoOne(text, "^Ausmachender Betrag \(currency) (\(apoNumber))$", "Abrechnungsbetrag")[1]
    let amount = try apoDecimal(booked)
    let value = try apoDecimal(gross)
    let price = try apoDecimal(distribution, precision: 8)
    let units = try apoDividendTaxes(text, currency: currency)
    let tax = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard quantity > 0, price > 0, amount > 0, rounded(quantity * price) == value,
          try apoDecimal(net) == amount, value - tax == amount else {
        throw apoInvalid("Stückdividende, Steuerabzug und Abrechnungsbetrag widersprechen einander.")
    }
    let day = try apoOne(text, "^Zahlungsdatum (\(apoDay))$", "Zahlungsdatum")[1]
    let valueDate = try apoOne(
        text, "^Der Abrechnungsbetrag wird mit Valuta (\(apoDay)) .* gebucht\\.$", "Valuta")[1]
    let rawEx = try apoOptional(text, "^Ex-Tag (\(apoDay))$", "Ex-Tag")?[1]
    let exDate = try rawEx.map { try importDate($0) }
    let date = try importDate(day)
    guard valueDate == day, (exDate ?? date) <= date else {
        throw apoInvalid("Zahlungsdatum, Valuta und Ex-Tag widersprechen einander.")
    }
    let security = try apoSecurity(
        text, dividend: true, currency: currency, accountCurrency: currency, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: date, amount: decimalString(amount),
        currency: currency, shares: decimalString(quantity), securityID: security.id, units: units, note: note)
    result.transactions[result.transactions.count - 1].exDate = exDate
}

private func apoDividendTaxes(_ text: String, currency: String) throws -> [TransactionUnit] {
    try ["Kapitalertragss?teuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap { label in
        guard !apoMatches(text, "^\(label) ").isEmpty else { return nil }
        let row = try apoOne(text, "^\(label) ([A-Z]{3}) (-?\(apoNumber))$", label)
        let signed = try apoDecimal(row[2])
        guard signed <= 0, row[1] == currency else {
            throw apoInvalid("Steuerposition hat eine abweichende Währung oder ein ungültiges Vorzeichen.")
        }
        return TransactionUnit(type: "TAX", amount: decimalString(abs(signed)), currency: currency)
    }
}
