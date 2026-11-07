import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Securities trades and income based on SwissquotePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private struct SwissquoteExchange {
    let base: String
    let term: String
    let quote: Decimal

    func rate(to currency: String, from foreign: String) throws -> Decimal {
        guard base != term, quote > 0 else { throw swissquoteError("Wechselkurs ist ungültig.") }
        if currency == term, foreign == base { return quote }
        if currency == base, foreign == term { return rounded(1 / quote, scale: 10) }
        throw swissquoteError("Wechselkurs gehört zu anderen Währungen.")
    }
}

private func swissquoteIdentity(_ lines: [String]) throws -> [String] {
    try swissquoteRequired(lines, "^(.+?) ISIN: (" + swissquoteISIN + ").*$", label: "Wertpapierkennung")
}

private func swissquoteSecurity(
    name: String, isin: String? = nil, nkn: String? = nil, currency: String,
    alternatives: Set<String> = [], context: ImportContext, preview: inout ImportPreview
) throws -> Security {
    let count = preview.securities.count
    var security = try importSecurity(&preview, context, name: name, isin: isin, currency: currency)
    guard (isin == nil || security.isin == isin), security.currency == currency || alternatives.contains(security.currency),
          nkn == nil || security.wkn == nil || security.wkn == nkn else {
        throw swissquoteError("Kennung oder Währung widerspricht dem vorhandenen Wertpapier.")
    }
    if let nkn, preview.securities.count > count {
        // The original extractor stores the Swiss NKN in the WKN field, including identifiers longer than six characters.
        security.wkn = nkn
        preview.securities[count] = security
    }
    return security
}

private func swissquoteBitcoin(_ currency: String, context: ImportContext, preview: inout ImportPreview) throws -> Security {
    let matches = (context.existingSecurities + preview.securities).filter {
        $0.ticker?.caseInsensitiveCompare("BTC") == .orderedSame || ($0.ticker == nil && $0.name == "Bitcoin")
    }
    let eligible = matches.filter { $0.isin == nil && $0.wkn == nil && $0.currency == currency }
    let active = eligible.filter { $0.retired != true }
    let candidates = active.isEmpty ? eligible : active
    guard candidates.count <= 1, matches.isEmpty || !candidates.isEmpty else {
        throw swissquoteError("Bitcoin-Kennung oder Abrechnungswährung ist widersprüchlich.")
    }
    if let existing = candidates.first { return existing }
    let bitcoin = Security(id: UUID().uuidString.lowercased(), name: "Bitcoin", currency: currency, ticker: "BTC",
        feed: "COINGECKO", feedProperties: ["COINGECKOCOINID": "bitcoin"])
    preview.securities.append(bitcoin)
    return bitcoin
}

func swissquoteTrade(
    _ lines: [String], heading: String, context: ImportContext, preview: inout ImportPreview
) throws -> SwissquoteBooking {
    let sale = regexFirst(heading,
        #"^(?:(?:Börsen|Derivate)transaktion: |Stock-Exchange Transaction: )?(?:Verkauf|Sell)\b"#) != nil
    let crypto = lines.contains("Anzahl Währung Rate")
    if crypto && sale { throw swissquoteError("Kryptoverkäufe sind für dieses Layout noch nicht belegt.") }
    let derivative = lines.contains("Bezeichnung Anzahl Kontraktwährung Preis")
    let total = try swissquoteRequired(lines, "^Total " + swissquoteMoney + "$", label: "Handelsbruttobetrag")
    let settlement: [String]
    if crypto {
        settlement = total
    } else {
        let prefix = sale ? "(?:Zu Ihren Gunsten|Total gutgeschrieben|To your credit)"
            : "(?:Zu Ihren Lasten|Total belastet|To your debit)"
        settlement = try swissquoteRequired(lines, "^" + prefix + " " + swissquoteMoney + "$", label: "Zahlbetrag")
    }
    let currency = settlement[1]
    let amount = try swissquoteValue(settlement[2])
    if lines.contains(where: { $0.hasPrefix("Benutzter Trading Credit ") }) {
        throw swissquoteError("Der Trading Credit erfordert einen gesonderten Provisionsabgleich.")
    }
    if let credit = try swissquoteOptional(lines, "^Used Trading Credit (" + swissquoteNumber + ")$", label: "Trading Credit") {
        let commission = try swissquoteRequired(lines, "^Commission Swissquote Bank Ltd " + swissquoteMoney + "$",
            label: "Provision zum Trading Credit")
        guard commission[1] == currency, try swissquoteValue(credit[1]) == swissquoteValue(commission[2]) else {
            throw swissquoteError("Trading Credit und Provision stimmen nicht überein.")
        }
    }
    let tradeDate = "^(?:Gemäss Ihrem (?:Kauf|Verkaufs)auftrag vom|In accordance with your (?:buy|sell) order of|Am) (" +
        swissquoteDay + ")(?:[ ,:]|$)"
    let day = try swissquoteRequired(lines, tradeDate, label: "Handelsdatum")[1]
    let security: Security
    let shares: Decimal
    let gross: Decimal
    var time = ""
    var grossUnits: [TransactionUnit] = []
    if crypto {
        let token = try swissquoteRequired(lines, "^(" + swissquoteNumber + ") (BTC) " + swissquoteNumber + "$",
            label: "Bitcoin-Kennung und Menge")
        shares = try swissquoteValue(token[1], precision: 8)
        let bookedGross = try swissquoteRequired(lines, "^Bruttobetrag " + swissquoteMoney + "$", label: "Krypto-Bruttobetrag")
        guard bookedGross[1] == currency else { throw swissquoteError("Kryptowährungskurs hat eine abweichende Abrechnungswährung.") }
        gross = try swissquoteValue(bookedGross[2])
        security = try swissquoteBitcoin(currency, context: context, preview: &preview)
    } else if derivative {
        let row = try swissquoteRequired(lines, "^(.+?) (" + swissquoteNumber + ") " + swissquoteMoney + "$",
            label: "Kontraktbezeichnung und Anzahl")
        let multiplier = try swissquoteRequired(lines, "^" + swissquoteNumber + " (" + swissquoteNumber + ") " +
            swissquoteNumber + " " + swissquoteDay + " .+$", label: "Kontraktmultiplikator")
        shares = try swissquoteValue(row[2], precision: 8) * swissquoteValue(multiplier[1], precision: 8)
        guard total[1] == currency, row[3] == currency else { throw swissquoteError("Kontrakt und Buchung haben unterschiedliche Währungen.") }
        gross = try swissquoteValue(total[2])
        security = try swissquoteSecurity(name: row[1], currency: currency, context: context, preview: &preview)
    } else {
        let identity = try swissquoteIdentity(lines)
        let numericColumns = "(" + swissquoteNumber + ") " + swissquoteNumber + " " + swissquoteMoney
        let lot: [String]
        if lines.contains("Auftragsart Zeit Anzahl Preis Betrag") {
            let execution = try swissquoteRequired(lines, #"^.+? ([0-9]{2}:[0-9]{2}:[0-9]{2}) "# +
                numericColumns + "$", label: "Ausführungszeit und Anzahl")
            time = "T" + execution[1]
            lot = [execution[0], execution[2], execution[3], execution[4]]
        } else {
            lot = try swissquoteRequired(lines, "^" + numericColumns + "$", label: "Stückzahl und Handelsbetrag")
        }
        shares = try swissquoteValue(lot[1], precision: 8)
        let tradeCurrency = lot[2]
        let tradeAmount = try swissquoteValue(lot[3])
        guard total[1] == tradeCurrency, try swissquoteValue(total[2]) == tradeAmount else {
            throw swissquoteError("Handelsbetrag und Bruttosumme stimmen nicht überein.")
        }
        security = try swissquoteSecurity(name: identity[1], isin: identity[2], currency: tradeCurrency,
            alternatives: [currency], context: context, preview: &preview)
        if tradeCurrency == currency {
            gross = tradeAmount
        } else {
            let fxTotal = try swissquoteRequired(lines, "^" + currency + " (" + swissquoteNumber + ")$",
                label: "Bruttobetrag in Kontowährung")
            gross = try swissquoteValue(fxTotal[1])
            let quote = try swissquoteRequired(lines, "^Wechselkurs (" + swissquoteNumber + ")$", label: "Wechselkurs")
            let rate = try swissquoteValue(quote[1], precision: 12)
            guard rate > 0, tradeAmount > 0, gross > 0 else { throw swissquoteError("Wechselkurs oder Brutto ist ungültig.") }
            let printedRates = [rate, 1 / rate, rate / 100]
            guard printedRates.contains(where: { abs(tradeAmount * $0 - gross) <= gross / 10_000 + Decimal(1) / 100 }) else {
                throw swissquoteError("Bruttobeträge passen nicht zum ausgewiesenen Wechselkurs.")
            }
            if security.currency != currency {
                grossUnits.append(swissquoteUnit("GROSS_VALUE", amount: gross, currency: currency,
                    foreign: tradeAmount, foreignCurrency: tradeCurrency, rate: rounded(gross / tradeAmount, scale: 12)))
            }
        }
    }
    let units = try swissquoteCharges(lines, currency: currency, securityCurrency: security.currency)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard shares > 0, amount == gross + (sale ? -charges : charges) else {
        throw swissquoteError("Brutto, Provisionen, Steuern und Zahlbetrag stimmen nicht überein.")
    }
    return SwissquoteBooking(type: sale ? "SELL" : "BUY", date: try importDate(day + time), currency: currency,
        amount: amount, shares: decimalString(rounded(shares, scale: 8)), securityID: security.id,
        note: try swissquoteNote(heading), units: grossUnits + units)
}

func swissquoteDividend(
    _ lines: [String], heading: String, context: ImportContext, preview: inout ImportPreview
) throws -> SwissquoteBooking {
    let identity = try swissquoteIdentity(lines)
    let perShare = try swissquoteRequired(lines,
        "^(?:Dividende pro Aktie " + swissquoteMoney + "|(?:Dividende|Kapitalgewinn|Prämienanteil) " +
        swissquoteNumber + " ([A-Z]{3}))$", label: "Ertragswährung")
    let titleCurrency = perShare[1].isEmpty ? perShare[3] : perShare[1]
    let nkn: String?
    if !perShare[1].isEmpty || heading.hasPrefix("Option Premium") {
        nkn = try swissquoteOptional(lines, "^NKN: ([A-Z0-9]{5,9})$", label: "Schweizer NKN")?[1]
    } else {
        nkn = nil
    }
    let shares = try swissquoteRequired(lines, "^Anzahl (" + swissquoteNumber + ")$", label: "Stückzahl")
    let quantity = try swissquoteValue(shares[1], precision: 8)
    let date = try swissquoteRequired(lines, "^Valutadatum (" + swissquoteDay + ")$", label: "Valutadatum")
    let total = try swissquoteRequired(lines, "^Total " + swissquoteMoney + "(?: " + swissquoteMoney + ")?$",
        label: "Ertragszahlbetrag")
    let rawGross = try swissquoteRequired(lines, "^Betrag " + swissquoteMoney + "(?: " + swissquoteMoney + ")?$",
        label: "Bruttoertrag")
    let currency = total[1]
    let amount = try swissquoteValue(total[2])
    let printedGross = try swissquoteValue(rawGross[2])
    guard rawGross[1] == titleCurrency, quantity > 0, printedGross > 0 else {
        throw swissquoteError("Ertragsbetrag oder Wertpapierwährung ist nicht eindeutig.")
    }
    let rateRow = try swissquoteOptional(lines, "^Wechselkurs (?:([A-Z]{3}) / ([A-Z]{3}) : )?(" +
        swissquoteNumber + ")$", label: "Wechselkurs")
    let exchange = try rateRow.map { row in
        SwissquoteExchange(base: row[1].isEmpty ? rawGross[1] : row[1],
            term: row[2].isEmpty ? currency : row[2], quote: try swissquoteValue(row[3], precision: 12))
    }
    var alternatives: Set<String> = [currency]
    var gross = printedGross
    if let exchange {
        guard exchange.base == titleCurrency, exchange.term != titleCurrency, exchange.quote > 0,
              currency == exchange.base || currency == exchange.term else {
            throw swissquoteError("Ertragswährung und Wechselkurspaar sind widersprüchlich.")
        }
        alternatives.insert(exchange.term)
        let converted = rounded(printedGross * exchange.quote)
        if !rawGross[3].isEmpty {
            guard rawGross[3] == exchange.term, try swissquoteValue(rawGross[4]) == converted else {
                throw swissquoteError("Fremdwährungsbrutto und Wechselkurs stimmen nicht überein.")
            }
        }
        if currency == exchange.term { gross = converted }
    } else if !rawGross[3].isEmpty || currency != titleCurrency {
        throw swissquoteError("Fremdwährungsertrag benötigt einen ausgewiesenen Wechselkurs.")
    }
    let security = try swissquoteSecurity(name: identity[1], isin: identity[2], nkn: nkn, currency: titleCurrency,
        alternatives: alternatives, context: context, preview: &preview)
    var units: [TransactionUnit] = []
    if security.currency != currency {
        guard let exchange else { throw swissquoteError("Der vorhandenen Wertpapierwährung fehlt ein Wechselkurs.") }
        let rate = try exchange.rate(to: currency, from: security.currency)
        let foreign = security.currency == exchange.base ? printedGross : rounded(printedGross * exchange.quote)
        units.append(swissquoteUnit("GROSS_VALUE", amount: gross, currency: currency, foreign: foreign,
            foreignCurrency: security.currency, rate: rate))
    }
    let charges = try swissquoteCharges(lines, currency: currency, securityCurrency: security.currency, exchange: exchange)
    let deductions = charges.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross == amount + deductions else {
        throw swissquoteError("Ertragsbrutto, ausgewiesene Steuern und Zahlbetrag stimmen nicht überein.")
    }
    return SwissquoteBooking(type: "DIVIDENDS", date: try importDate(date[1]), currency: currency,
        amount: amount, shares: decimalString(quantity), securityID: security.id, note: try swissquoteNote(heading),
        units: units + charges)
}

private func swissquoteCharges(
    _ lines: [String], currency: String, securityCurrency: String, exchange: SwissquoteExchange? = nil
) throws -> [TransactionUnit] {
    let taxes = [#"Abgabe \(Eidg\. Stempelsteuer\)"#,
        "Quellensteuer " + swissquoteNumber + "% \\([^)]*\\)(?: " + swissquoteMoney + ")?",
        "Zusätzlicher Steuerrückbehalt " + swissquoteNumber + "%",
        "Verrechnungssteuer " + swissquoteNumber + "% \\([^)]*\\)", #"Tax \(Federal stamp duty\)"#]
    let fees = ["Kommission Swissquote Bank AG", "Börsengebühren", "Kommission", "Stock exchange fee", "Our commission"]
    var units: [TransactionUnit] = []
    for (type, labels) in [("TAX", taxes), ("FEE", fees)] {
        for label in labels {
            guard let row = try swissquoteOptional(lines, "^" + label + " " + swissquoteMoney + "(?: [A-Z]{3})?$",
                label: type == "TAX" ? "Steuer" : "Gebühr") else { continue }
            let chargeCurrency = row[row.count - 2]
            let charge = try swissquoteValue(row[row.count - 1])
            if chargeCurrency == currency {
                units.append(swissquoteUnit(type, amount: charge, currency: currency))
            } else {
                guard let exchange else { throw swissquoteError("Fremdwährungssteuer oder -gebühr hat keinen Wechselkurs.") }
                let rate = try exchange.rate(to: currency, from: chargeCurrency)
                let converted = rounded(charge * rate)
                units.append(securityCurrency == currency
                    ? swissquoteUnit(type, amount: converted, currency: currency)
                    : swissquoteUnit(type, amount: converted, currency: currency, foreign: charge,
                        foreignCurrency: chargeCurrency, rate: rate))
            }
        }
    }
    return units
}

private func swissquoteUnit(
    _ type: String, amount: Decimal, currency: String, foreign: Decimal? = nil,
    foreignCurrency: String? = nil, rate: Decimal? = nil
) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: currency, forexAmount: foreign.map(decimalString),
        forexCurrency: foreignCurrency, exchangeRate: rate.map(decimalString))
}
