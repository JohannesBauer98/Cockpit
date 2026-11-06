// SPDX-License-Identifier: EPL-1.0
// Layouts: Portfolio Performance 0.90.0, TradeRepublicPDFExtractor.
import Foundation
import PortfolioCore

let trNumber = "[+-]?[0-9][0-9.,]*"
let trISINPattern = "[A-Z]{2}[A-Z0-9]{9}[0-9]"

func trError(_ label: String) -> PortfolioIOError { .invalid("Trade Republic: " + label) }

func trOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    let rows = regexMatches(text, pattern, options: .anchorsMatchLines)
    guard rows.count == 1 else { throw trError(label + " fehlt oder ist mehrdeutig") }
    return rows[0]
}

func trDecimal(_ raw: String, locale: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: locale, precision: precision))
}

func trLocale(_ value: String) -> String { value.contains(",") ? "de" : "en" }

func trCostNumber(_ amount: Decimal, source: String) -> String {
    if amount == 0 && source.hasPrefix("-") { return "-0" }
    return decimalString(amount).replacingOccurrences(of: ".", with: ",")
}

func trText(_ raw: String) -> String {
    var input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if input.hasPrefix("`PDF Autor:"), input.hasSuffix("`") { input = String(input.dropFirst().dropLast()) }
    return input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        .components(separatedBy: .newlines)
        .map {
            $0.replacingOccurrences(of: "[\\t\\u00A0\\u202F ]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

func trContains(_ text: String, _ pattern: String) -> Bool {
    regexFirst(text, pattern, options: .anchorsMatchLines) != nil
}

private let trForeignTradeTitle = "^(?:RELEVÉ DE TRANSACTION|CONFIRMATION DE L.INVESTISSEMENT PROGRAMMÉ|CONFIRMATION D.EXÉCUTION|REGOLAMENTO TITOLI(?: SAVEBACK| ROUND UP)?|PIANO D.INVESTIMENTO PER IL REGOLAMENTO DEI TITOLI|LIQUIDACIÓN DE VALORES(?: DEL PLAN DE INVERSIÓN| EN SAVEBACK)?|SECURITIES SETTLEMENT SAVEBACK)$"
private let trCryptoTitle = "^ABRECHNUNG CRYPTO(?:GESCHÄFT| SPARPLAN| SAVEBACK)$"
let trSettlementHeader = "(?:VERRECHNUNGSKONTO (?:VALUTA|WERTSTELLUNG|DATUM DER ZAHLUNG)(?: (?:GESAMT)?BETRAG)?|COMPTE-ESPÈCES DATE DE VALEUR MONTANT|CONTO DI TRANSITO DATA VALUTA IMPORTO|CUENTA DE EFECTIVO FECHA VALOR IMPORTE|CLEARING ACCOUNT VALUE DATE AMOUNT)"
private let trCashTitle = "^(?:ABRECHNUNG EINZAHLUNG|RÈGLEMENT DU VERSEMENT|ÜBERWEISUNGSBESTÄTIGUNG|PAIEMENTS PAR CARTE TRADE REPUBLIC)$"

func parseTradeRepublicExtended(_ raw: String, context: ImportContext) throws -> ImportPreview? {
    let text = trText(raw)
    let crypto = trContains(text, trCryptoTitle)
    let ipo = trContains(text, "^WERTPAPIERABRECHNUNG$") && trContains(text, "^Ausführung der Zeichnungsorder am ")
    let trade = trContains(text, trForeignTradeTitle) || ipo
    let cash = trContains(text, trCashTitle)
    let statement = trIsStatement(text)
    let corporate = trIsCorporate(text)
    let advisory = trIsCostAdvisory(text)
    let formats = [crypto, trade, cash, statement, corporate, advisory].filter { $0 }.count
    guard formats > 0 else { return nil }
    guard formats == 1 else { throw trError("Mehrere Dokumentarten in einem Beleg") }
    guard trContains(text, "^TRADE REPUBLIC BANK GMBH(?:(?:, (?:BRANCH [A-Z]+|SUCURSAL EN ESPAÑA))? .+)?$")
        || (statement && trIsStatementLetterhead(text)) else { throw trError("Absenderkopf fehlt") }
    guard regexFirst(text, "Storno|Stornierung|Reklassifizierung|Annulation|Annullamento|Cancelación", options: .caseInsensitive) == nil
        else { throw trError("Storno/Reklassifizierung benötigt die ursprüngliche Buchung") }
    var result = ImportPreview(source: "Trade Republic")
    if crypto || trade { try trAppendTrade(text, crypto: crypto, ipo: ipo, context: context, result: &result) }
    else if cash { try trAppendCashDocument(text, context: context, result: &result) }
    else if statement { try trAppendStatement(text, context: context, result: &result) }
    else if corporate { try trAppendCorporate(text, context: context, result: &result) }
    else if advisory { try trAppendCostAdvisory(text, result: &result) }
    return result
}

func trSettlement(_ text: String) throws -> (date: String, rawAmount: String, currency: String) {
    let row = try trOne(text, "^" + trSettlementHeader + "\\n.+? (" + pdfDay + "|" + "[0-9]{2}/[0-9]{2}/[0-9]{4}) (" + trNumber + ") ([A-Z]{3}|€)$", "Kontobuchung")
    return (try importDate(row[1].replacingOccurrences(of: "/", with: ".")), row[2], row[3] == "€" ? "EUR" : try importCurrency(row[3]))
}

private func trCryptoSecurity(_ result: inout ImportPreview, _ context: ImportContext, name: String, ticker: String, currency: String) throws -> Security {
    let securities = context.existingSecurities + result.securities
    let tickers = securities.filter { $0.ticker?.caseInsensitiveCompare(ticker) == .orderedSame }
    let matches = tickers.isEmpty ? securities.filter { $0.name == name && $0.ticker == nil } : tickers
    let active = matches.filter { $0.retired != true }, candidates = active.isEmpty ? matches : active
    if let existing = candidates.first {
        guard candidates.count == 1, existing.currency == currency, existing.isin == nil, existing.wkn == nil
            else { throw trError("Kryptowert ist einer widersprüchlichen Kennung zugeordnet") }
        return existing
    }
    let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: currency, ticker: ticker, feed: "MANUAL")
    result.securities.append(security)
    return security
}

private func trAppendTrade(_ text: String, crypto: Bool, ipo: Bool, context: ImportContext, result: inout ImportPreview) throws {
    let confirmation = trContains(text, "^CONFIRMATION D.EXÉCUTION$")
    let spanish = trContains(text, "^LIQUIDACIÓN DE VALORES")
    let booking = confirmation ? nil : try trSettlement(text)
    let execution = try trOne(text, "^(?:(?:Market|Limit|Stop-Market)-Order\\s*)?(Verkauf|Kauf|Ausführung der Zeichnungsorder|Sparplanausführung|Saveback Ausführung|Buy|Sell|Saveback execution|Achat|Vente|Exécution de l.investissement programmé|Acquisto|Vendita|Esecuzione Saveback|Esecuzione Round Up|Esecuzione del piano d.accumulo|Compra|Venta|Ejecución del plan de inversión|Ejecución del Saveback)(?: avec le numéro d.ordre [^ ]+ a été exécuté)? (?:am|on|le|il|del|el día|a día|el) ([0-9]{2}[./][0-9]{2}[./][0-9]{4})(?:(?:,? (?:um|at|à|alle|a las)) ([0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?(?: .*)?$", "Handelsausführung")
    let isSale = ["Verkauf", "Vente", "Vendita", "Venta", "Sell"].contains(execution[1])
    if isSale || ["Kauf", "Buy", "Achat", "Acquisto", "Compra", "Ausführung der Zeichnungsorder"].contains(execution[1]) {
        guard !execution[3].isEmpty else { throw trError("Uhrzeit der Handelsausführung fehlt") }
    }
    let date = try importDate(execution[2].replacingOccurrences(of: "/", with: ".") + (execution[3].isEmpty ? "" : " " + execution[3]))
    let quantity = crypto ? " Stk\\." : "(?: (?:titre\\(s\\)|Pz\\.|Pcs\\.|tít\\.|Stk\\.))?"
    let identity = crypto ? " \\(([A-Z0-9]{1,5}(?:[-/][A-Z0-9]{1,5})?)\\)" : ""
    let position = try trOne(text, "^(.+?)" + identity + " (" + trNumber + ")" + quantity + " " + trNumber + " ([A-Z]{3}) (" + trNumber + ") \\" + (crypto ? "4" : "3") + "$", "Handelsposition")
    let quantityIndex = crypto ? 3 : 2, code = try importCurrency(position[quantityIndex + 1])
    let locale = trLocale(booking?.rawAmount ?? position[quantityIndex + 2])
    let shares = decimalString(try trDecimal(position[quantityIndex], locale: locale, precision: 8))
    let gross = rounded(try trDecimal(position[quantityIndex + 2], locale: locale, precision: confirmation ? 12 : 2))
    guard gross > 0 else { throw trError("Handelsbrutto muss positiv sein") }
    let security: Security
    if crypto {
        guard !trContains(text, "(?:^| )ISIN *:") else { throw trError("Kryptobeleg enthält zusätzlich eine ISIN") }
        security = try trCryptoSecurity(&result, context, name: position[1], ticker: position[2], currency: code)
    } else {
        let isin = try pdfISIN(text)
        let section = try trOne(text, "^" + NSRegularExpression.escapedPattern(for: position[0]) + "\\n(?:([^\\n]+)\\n)?ISIN *: *(" + trISINPattern + ")$", "ISIN der Handelsposition")
        guard section[2] == isin else { throw trError("ISIN gehört nicht zur Handelsposition") }
        // Bei spanischen Altbelegen verwendet PP die Fortsetzungszeile nicht.
        // Ein dadurch erzeugtes abschließendes Leerzeichen ist kein Namensbestandteil im XML.
        let name = spanish ? position[1] : [position[1], section[1]].filter { !$0.isEmpty }.joined(separator: " ")
        security = try importSecurity(&result, context, name: name, isin: isin, currency: code)
    }
    let note = tradeRepublicTradeNote(text)
    if confirmation {
        let money = regexMatches(text, "^.* " + trNumber + " [A-Z]{3}$", options: .anchorsMatchLines)
        guard isSale, money.map({ $0[0] }) == [position[0]],
            trContains(text, "^TITRE QUANTITÉ PRIX ESTIMATION DU MONTANT DE VENTE$")
            else { throw trError("Ausführungsbestätigung enthält weitere Geldzeilen oder keine eindeutige Verkaufsposition") }
        result.warnings.append("Die Ausführungsbestätigung enthält keinen separaten Zahlungsabschnitt. Der Verkauf erzeugt eine Gegenbuchung. Bei der späteren Abrechnung auf Doppelimport achten.")
        try appendImportTransaction(&result, context, type: "SELL", date: date, amount: decimalString(gross), currency: code, shares: shares, securityID: security.id, note: note)
        return
    }
    guard let booking, booking.currency == code else { throw trError("Abrechnung und Handelsposition haben verschiedene Währungen") }
    let signed = try trDecimal(booking.rawAmount, locale: locale)
    let totals = regexMatches(text, "^(?:GESAMT|TOTAL|TOTALE) (" + trNumber + ") ([A-Z]{3})$", options: .anchorsMatchLines)
    guard (1...2).contains(totals.count), totals.allSatisfy({ $0[2] == code }),
        try trDecimal(totals[0][1], locale: locale) == gross,
        try abs(trDecimal(totals.last![1], locale: locale)) == abs(signed),
        isSale ? signed > 0 : signed < 0,
        try (totals.count == 1 || trDecimal(totals.last![1], locale: locale) == signed)
        else { throw trError("Handelsbrutto, Netto und Kontobuchung stimmen nicht überein") }
    let moneyLines = text.components(separatedBy: "\n").drop { $0 != position[0] }.dropFirst().prefix { regexFirst($0, "^" + trSettlementHeader + "$") == nil }
    var chargeLines: [String] = []
    for line in moneyLines {
        guard let item = regexFirst(line, "^(.+) (" + trNumber + ") ([A-Z]{3})$") else { continue }
        if ["TOTAL", "TOTALE", "GESAMT"].contains(item[1]) { continue }
        let label = ["Frais externes", "Supplemento spese di terzi", "Tarifa plana por costes del servicio de ejecución de terceros", "External cost surcharge"].contains(item[1]) ? "Fremdkostenzuschlag" : item[1]
        let amount = try trDecimal(item[2], locale: locale)
        guard regexFirst(label, "^(?:Fremdkostenzuschlag|Abwicklungskostenpauschale|Abwicklungspauschale|Fremde Spesen|Quellensteuer(?: .+)?|Kapitalertrags?steuer|Solidaritätszuschlag|Kirchensteuer|Zinssteuer|.*Finanztransaktionssteuer)$") != nil,
            item[3] == code, amount <= 0 else { throw trError("Nicht zugeordnete Steuer-/Kostenzeile: " + item[1]) }
        chargeLines.append(label + " " + trCostNumber(amount, source: item[2]) + " " + code)
    }
    let units = try tradeRepublicUnits(chargeLines.joined(separator: "\n"), currency: code)
    let charges = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard gross + (isSale ? -charges : charges) == abs(signed) else { throw trError("Abrechnung nicht vollständig aufgelöst: Brutto, Netto und Kosten passen nicht zusammen") }
    try appendImportTransaction(&result, context, type: isSale ? "SELL" : "BUY", date: date, amount: decimalString(abs(signed)), currency: code, shares: shares, securityID: security.id, units: units, note: note)
}

private func trAppendCashDocument(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    if trContains(text, "^ÜBERWEISUNGSBESTÄTIGUNG$") {
        let row = try trOne(text, "^BETRAG (?:GEBÜHR )?STATUS ÜBERWEISUNGSDATUM TYP REFERENZ\\n(" + trNumber + ") €(?: (" + trNumber + ") €)? Ausgeführt (" + pdfDay + ") (SEPA Überweisung)(?: .*)?$", "Ausgeführte Überweisung")
        let sender = trContains(text, "^ANGABEN ZUM SENDER$"), recipient = trContains(text, "^ANGABEN ZUM EMPFÄNGER$")
        guard sender != recipient, try (row[2].isEmpty || trDecimal(row[2], locale: "de") == 0) else { throw trError("Überweisungsrichtung oder Gebühr ist nicht eindeutig") }
        let amount = try trDecimal(row[1], locale: "de")
        guard amount > 0 else { throw trError("Überweisungsbetrag muss positiv sein") }
        try appendImportTransaction(&result, context, type: sender ? "DEPOSIT" : "REMOVAL", date: try importDate(row[3]), amount: decimalString(amount), currency: "EUR", note: row[4])
    } else if trContains(text, "^PAIEMENTS PAR CARTE TRADE REPUBLIC$") {
        let row = try trOne(text, "^Carte Trade Republic (" + pdfDay + ") 1$", "Bestelltag der Karte")
        let fee = try trOne(text, "^Frais (" + trNumber + ") €$", "Kartengebühr")
        let total = try trOne(text, "^Total (" + trNumber + ") €$", "Kartengebührensumme")
        let amount = try trDecimal(fee[1], locale: "de")
        guard amount < 0, try trDecimal(total[1], locale: "de") == amount else { throw trError("Kartengebühr und Summe stimmen nicht überein") }
        try appendImportTransaction(&result, context, type: "FEES", date: try importDate(row[1]), amount: decimalString(-amount), currency: "EUR")
    } else {
        let booking = try trSettlement(text), locale = trLocale(booking.rawAmount)
        let amount = try trDecimal(booking.rawAmount, locale: locale)
        let code = booking.currency == "EUR" ? "(?:EUR|€)" : booking.currency
        let original = try trOne(text, "^(?:Gesamtbetrag|Montant total) (" + trNumber + ") " + code + "$", "Einzahlungsbetrag")
        let fee = try trOne(text, "^(?:Gebühr für Einzahlung via Lastschrift|Frais de paiements par carte de crédit) (" + trNumber + ") " + code + "$", "Einzahlungsgebühr")
        let totals = regexMatches(text, "^(?:GESAMT|TOTAL) (" + trNumber + ") ([A-Z]{3}|€)$", options: .anchorsMatchLines)
        guard amount > 0, try trDecimal(original[1], locale: locale) == amount, try trDecimal(fee[1], locale: locale) == 0,
            totals.count == 2, try totals.allSatisfy({ try trDecimal($0[1], locale: locale) == amount && ($0[2] == booking.currency || ($0[2] == "€" && booking.currency == "EUR")) })
            else { throw trError("Einzahlungsgebühren oder widersprüchliche Beträge werden nicht übernommen") }
        try appendImportTransaction(&result, context, type: "DEPOSIT", date: booking.date, amount: decimalString(amount), currency: booking.currency)
    }
}
