// SPDX-License-Identifier: EPL-1.0
// Belegvarianten nach ArkeaDirectBankPDFExtractor aus Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let arkeaBankSource = "Arkéa Direct Bank"
let arkeaMoney = #"[0-9]+(?: +[0-9]{3})*,[0-9]{2}"#
let arkeaShares = #"[0-9]+(?: +[0-9]{3})*(?:,[0-9]+)?"#
let arkeaISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
let arkeaNumericDay = #"[0-9]{2}[-/][0-9]{2}[-/][0-9]{4}"#
private let arkeaTradeHeader = #"^AVIS D['’]OPÉRATIONS(?: |$)"#
private let arkeaIncomeHeader = #"^AVIS D['’]ENCAISSEMENT COUPON(?: |$)"#
private let arkeaTaxHeader = #"^AVIS RECAPITULATIF DE LA TAXE SUR LES(?: |$)"#
private let arkeaSubscriptionHeader = #"^RESULTAT D['’]OST(?: |$)"#
private let arkeaCashHeader = #"^LIQUIDITES sur PEA(?: |$)"#

func isArkeaDirectBankDocument(_ raw: String) -> Bool {
    !arkeaMatches(arkeaText(raw), #"^Fortuneo est une marque commerciale d['’]Arkéa Direct Bank\."#).isEmpty
}

func parseArkeaDirectBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: arkeaBankSource)
    do {
        let text = arkeaText(raw)
        let formats = [arkeaTradeHeader, arkeaIncomeHeader, arkeaTaxHeader, arkeaSubscriptionHeader, arkeaCashHeader]
            .filter { !arkeaMatches(text, $0).isEmpty }
        guard formats.count == 1, let format = formats.first else {
            throw arkeaInvalid("Belegart fehlt oder mehrere Belegarten sind vermischt.")
        }
        switch format {
        case arkeaTradeHeader:
            try parseArkeaTrades(text, context: context, result: &result)
        case arkeaIncomeHeader:
            _ = try arkeaOne(text, arkeaIncomeHeader, "Ertragsabrechnung")
            try parseArkeaIncome(text, context: context, result: &result)
        case arkeaTaxHeader:
            _ = try arkeaOne(text, arkeaTaxHeader, "Steuerübersicht")
            try parseArkeaTax(text, context: context, result: &result)
        case arkeaSubscriptionHeader:
            _ = try arkeaOne(text, arkeaSubscriptionHeader, "Bezugsabrechnung")
            try parseArkeaSubscription(text, context: context, result: &result)
        default:
            try parseArkeaCash(text, context: context, result: &result)
        }
    } catch {
        result = ImportPreview(source: arkeaBankSource)
        result.errors = [error.localizedDescription]
    }
    return result
}

private func arkeaText(_ raw: String) -> String {
    raw.precomposedStringWithCanonicalMapping
        .replacingOccurrences(of: "\u{00a0}", with: " ")
        .replacingOccurrences(of: "\u{202f}", with: " ")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
}

func arkeaInvalid(_ message: String) -> PortfolioIOError {
    .invalid("Arkéa Direct Bank: " + message)
}

func arkeaMatches(_ text: String, _ pattern: String) -> [[String]] {
    regexMatches(text, pattern, options: .anchorsMatchLines)
}

func arkeaOptional(_ text: String, _ pattern: String, _ label: String) throws -> [String]? {
    let rows = arkeaMatches(text, pattern)
    guard rows.count <= 1 else { throw arkeaInvalid("\(label) ist mehrdeutig.") }
    return rows.first
}

func arkeaOne(_ text: String, _ pattern: String, _ label: String) throws -> [String] {
    guard let row = try arkeaOptional(text, pattern, label) else {
        throw arkeaInvalid("\(label) fehlt.")
    }
    return row
}

func arkeaDecimal(_ input: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(input, locale: "de", precision: precision))
}

func arkeaDate(_ value: String, time: String? = nil) throws -> String {
    let parts = try arkeaOne(value, #"^([0-9]{2})([-/])([0-9]{2})\2([0-9]{4})$"#, "Datum")
    return try importDate("\(parts[4])-\(parts[3])-\(parts[1])" + (time.map { "T" + $0 } ?? ""))
}

func arkeaSecurity(
    _ fields: [String], context: ImportContext, result: inout ImportPreview
) throws -> Security {
    let security = try importSecurity(&result, context, name: fields[1], isin: fields[2], currency: "EUR")
    guard security.currency == "EUR" else { throw arkeaInvalid("Wertpapierwährung widerspricht dem vorhandenen Titel.") }
    return security
}

func arkeaPositiveShares(_ value: String) throws -> String {
    let amount = try arkeaDecimal(value, precision: 8)
    guard amount > 0 else { throw arkeaInvalid("Stückzahl muss positiv sein.") }
    return decimalString(amount)
}

private struct ArkeaTradeBlock {
    let security: [String]
    let header: [String]
    let text: String
}

private func arkeaTradeBlocks(_ text: String) throws -> [ArkeaTradeBlock] {
    let lines = text.components(separatedBy: "\n")
    let heading = "^(\(arkeaNumericDay)) (Référence .+)$"
    let title = "^(?:.+? )?(?:ACTION|TRACKER|OPCVM) *: *(.*) \\((\(arkeaISIN))\\)$"
    var security: [String]?
    var index = 0
    var blocks: [ArkeaTradeBlock] = []
    while index < lines.count {
        let line = lines[index]
        index += 1
        if let parsed = regexFirst(line, title) {
            security = parsed
        } else if let header = regexFirst(line, heading) {
            guard let security, let end = lines[index...].firstIndex(where: {
                $0.hasPrefix("Montant NET ") || regexFirst($0, heading) != nil || regexFirst($0, title) != nil
            }), lines[end].hasPrefix("Montant NET ") else {
                throw arkeaInvalid("Eine Handelsausführung ist unvollständig oder hat keinen eindeutigen Titel.")
            }
            blocks.append(ArkeaTradeBlock(security: security, header: header, text: lines[index...end].joined(separator: "\n")))
            index = end + 1
        }
    }
    guard !blocks.isEmpty, blocks.count == arkeaMatches(text, #"^Montant NET "#).count else {
        throw arkeaInvalid("Handelsausführungen und Nettobeträge passen nicht zusammen.")
    }
    return blocks
}

private func parseArkeaTrades(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    var executionKeys: Set<String> = []
    for block in try arkeaTradeBlocks(text) {
        try Task.checkCancellation()
        let direction = try arkeaOne(
            block.text, #"^(?:([0-9]{2}:[0-9]{2}:[0-9]{2}) +)?Sens (Achat|Vente|Souscription)(?: .*)?$"#, "Geschäftsart")
        let time = direction[1].isEmpty ? nil : direction[1]
        let buy = direction[2] != "Vente"
        let quantity = try arkeaOne(
            block.text, "^Quantité (\(arkeaShares)) (?:Cours|Val\\. Liquidative) (\(arkeaShares)) €$", "Stückzahl und Kurs")
        let gross = try arkeaOne(block.text, "^Montant Brut (\(arkeaMoney)) €$", "Bruttobetrag")
        let net = try arkeaOne(block.text, "^Montant NET (\(arkeaMoney)) € (\(arkeaMoney)) €$", "Nettobetrag")
        let amount = try arkeaDecimal(net[1])
        let fees = try arkeaUnits(block.text, type: "FEE", labels: ["Courtage et Commission", "Droits entrée/sortie"])
        let fee = fees.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let beforeFees = try arkeaDecimal(gross[1])
        let listedGross = try rounded(arkeaDecimal(quantity[1], precision: 8) * arkeaDecimal(quantity[2], precision: 8))
        guard amount > 0, try arkeaDecimal(net[2]) == amount,
              abs(listedGross - beforeFees) <= Decimal(string: "0.01")!,
              beforeFees + (buy ? fee : -fee) == amount else {
            throw arkeaInvalid("Kurs, Bruttobetrag, Gebühren und Nettobeträge widersprechen einander.")
        }
        let date = try arkeaDate(block.header[1], time: time)
        let key = "\(block.security[2])|\(block.header[2])|\(date)"
        guard executionKeys.insert(key).inserted else { throw arkeaInvalid("Handelsausführung ist doppelt vorhanden.") }
        let security = try arkeaSecurity(block.security, context: context, result: &result)
        try appendImportTransaction(
            &result, context, type: buy ? "BUY" : "SELL", date: date, amount: decimalString(amount),
            currency: "EUR", shares: arkeaPositiveShares(quantity[1]), securityID: security.id,
            units: fees, note: block.header[2])
    }
}

private func parseArkeaSubscription(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try arkeaOne(text, #"^Objet : Souscription (?:à titre réductible|avec droits)$"#, "Bezugsart")
    let row = try arkeaOne(
        text, "^.*la souscription de (\(arkeaShares)) titre\\(s\\) (.+?) \\((\(arkeaISIN))\\).*$", "Bezugsposition")
    let date = try arkeaOne(
        text, #"^Au ([0-9]{1,2}) ([a-zéû]+) ([0-9]{4})(?: |$)"#, "Bezugsdatum")
    let months = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet",
                  "août", "septembre", "octobre", "novembre", "décembre"]
    guard let month = months.firstIndex(of: date[2]), let day = Int(date[1]) else {
        throw arkeaInvalid("Bezugsdatum ist ungültig.")
    }
    let timestamp = try importDate(String(format: "%@-%02d-%02d", date[3], month + 1, day))
    let money = try arkeaOne(text, "^montant net de *: *- (\(arkeaMoney)) EUR$", "Bezugsbetrag")
    let amount = try arkeaDecimal(money[1])
    guard amount > 0 else { throw arkeaInvalid("Bezugsbetrag muss positiv sein.") }
    let security = try arkeaSecurity(["", row[2], row[3]], context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "BUY", date: timestamp, amount: decimalString(amount),
        currency: "EUR", shares: arkeaPositiveShares(row[1]), securityID: security.id)
    if !arkeaMatches(text, #"présentation de [0-9]+ droit\(s\)"#).isEmpty {
        result.warnings.append("Arkéa Direct Bank: Ausgebuchte Bezugsrechte werden wie in PP nicht als eigene Buchung übernommen.")
    }
}

private func parseArkeaIncome(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let title = try arkeaOne(text, "^(?:.+? )?(?:ACTION|OPCVM) +(.+) \\((\(arkeaISIN))\\)+$", "Wertpapier")
    let quantity = try arkeaOne(text, "^(?:\(arkeaNumericDay) )?Quantité (\(arkeaShares))$", "Stückzahl")[1]
    let date = try arkeaOne(text, "^(\(arkeaNumericDay))(?: Quantité .*)?$", "Zahlungstag")[1]
    let net = try arkeaOne(text, "^Montant Net (\(arkeaMoney)) €(?: (\(arkeaMoney)) €)?$", "Ertragsgutschrift")
    let amount = try arkeaDecimal(net[1])
    if !net[2].isEmpty, try arkeaDecimal(net[2]) != amount {
        throw arkeaInvalid("Ausgewiesene Ertragsbeträge widersprechen einander.")
    }
    let taxes = try arkeaUnits(text, type: "TAX", labels: ["Prélèvement fiscal", "Prélèvements sociaux"])
    if let unit = try arkeaOptional(
        text, "^Montant unitaire (\(arkeaShares)) (?:€|EUR)$", "Betrag je Stück")
    {
        let gross = try rounded(arkeaDecimal(unit[1], precision: 8) * arkeaDecimal(quantity, precision: 8))
        let tax = taxes.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        guard abs(gross - tax - amount) <= Decimal(string: "0.01")! else {
            throw arkeaInvalid("Stückbetrag, Steuern und Ertragsgutschrift widersprechen einander.")
        }
    }
    let security = try arkeaSecurity(title, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: arkeaDate(date), amount: decimalString(amount),
        currency: "EUR", shares: arkeaPositiveShares(quantity), securityID: security.id, units: taxes)
}

private func arkeaUnits(_ text: String, type: String, labels: [String]) throws -> [TransactionUnit] {
    // Original-Einheiten werden in Belegreihenfolge und auch mit einem ausgewiesenen Nullbetrag übernommen.
    let label = labels.joined(separator: "|")
    let lines = arkeaMatches(text, "^(?:\(label))(?: |$).*$")
    let parsed = arkeaMatches(text, "^(\(label)) (\(arkeaMoney)) €$")
    guard lines.count == parsed.count, Set(parsed.map { $0[1] }).count == parsed.count else {
        throw arkeaInvalid("Steuer- oder Gebührenzeile fehlt, ist doppelt oder verwendet eine abweichende Währung.")
    }
    return try parsed.map { row in
        TransactionUnit(type: type, amount: decimalString(try arkeaDecimal(row[2])), currency: "EUR")
    }
}
