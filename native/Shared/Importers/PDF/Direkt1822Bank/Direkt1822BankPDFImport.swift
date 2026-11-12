import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on Direkt1822BankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

let direkt1822Day = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let direkt1822Money = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
private let direkt1822Number = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
private let direkt1822Issuer = #"(?m)^(?: *1822direkt Monatlicher Kontoauszug|.* Ihr Berater +1822direkt)[ \t]*(?:Seite [0-9]+)?[ \t]*$"#
private let direkt1822Trade = #"^Wertpapier Abrechnung (Kauf|Verkauf|Ausgabe Investmentfonds|Rücknahme Investmentfonds)(?: Direkthandel)?$"#
private let direkt1822Yield = #"^(Gutschrift von Investmenterträgen|Dividendengutschrift|Ausschüttung (?:Investmentfonds|aus Genussschein)|Vorabpauschale Investmentfonds)$"#

func isDirekt1822BankDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(4_096)).replacingOccurrences(of: "\u{feff}", with: "")
    return regexFirst(head, direkt1822Issuer) != nil
}

func parseDirekt1822BankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "1822direkt")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "−", with: "-")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw direkt1822Error("Ein ausgewähltes EUR-Konto und lesbare Belegzeilen werden benötigt.")
        }

        let trade = direkt1822Matches(lines, direkt1822Trade)
        let yields = direkt1822Matches(lines, direkt1822Yield)
        let statements = lines.filter { $0.hasPrefix("1822direkt Monatlicher Kontoauszug") }
        let deliveries = lines.filter { $0 == "Depotbuchung - Belastung" }
        guard trade.count + yields.count + statements.count + deliveries.count == 1 else {
            throw direkt1822Error("Die Belegart ist unbekannt oder mehrfach ausgewiesen.")
        }
        if !statements.isEmpty {
            try parseDirekt1822Statement(lines, context: context, result: &result)
        } else if !deliveries.isEmpty {
            throw direkt1822Error("Der unentgeltliche Depotübertrag benötigt die Zuordnung zum Empfängerdepot und Anschaffungsdaten.")
        } else {
            try parseDirekt1822SecurityDocument(lines, trade: trade.first?.fields[1], yield: yields.first?.fields[1],
                context: context, result: &result)
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.skippedItems = nil
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func parseDirekt1822SecurityDocument(_ lines: [String], trade: String?, yield: String?,
    context: ImportContext, result: inout ImportPreview) throws {
    let refund = lines.indices.filter { lines[$0] == "Steuerliche Ausgleichrechnung" }
    guard refund.count <= 1, refund.isEmpty || trade == "Verkauf" || trade == "Rücknahme Investmentfonds" else {
        throw direkt1822Error("Die steuerliche Ausgleichrechnung ist mehrdeutig.")
    }
    let activeLines = Array(lines.prefix(refund.first ?? lines.count))
    let block = Array(activeLines.prefix { !$0.hasPrefix("Seite 2") })
    let position = try direkt1822Field(block,
        "^Stück (\(direkt1822Number)) (.+?) +([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$", "Wertpapier")
    let shares = try direkt1822Decimal(position.fields[1], precision: 8)
    guard shares > 0, block.indices.contains(position.index + 1) else {
        throw direkt1822Error("Die Wertpapierbezeichnung oder Stückzahl fehlt.")
    }
    let name = position.fields[2] + " " + block[position.index + 1]
    let net = try direkt1822Field(block, "^Ausmachender Betrag (\(direkt1822Money))([-+]?) EUR$", "Kontobetrag").fields
    let amount = try direkt1822Decimal(net[1])
    guard amount > 0 else { throw direkt1822Error("Der Kontobetrag muss positiv sein.") }
    var units = try direkt1822Costs(block)
    let costs = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    var currency: String
    var type: String
    var date: String
    var note: String?
    var exDate: String?
    var reimbursement: (amount: Decimal, date: String)?

    if let trade {
        let buy = trade == "Kauf" || trade == "Ausgabe Investmentfonds"
        type = buy ? "BUY" : "SELL"
        let direction = buy ? "Lasten" : "Gunsten"
        let posting = "^Den Gegenwert buchen wir mit Valuta (\(direkt1822Day)) zu \(direction) des Kontos ([A-Za-z0-9]+)(?:[ ,].*)?$"
        let value = try direkt1822Field(block, posting, "Verrechnungskonto").fields
        _ = try importDate(value[1])
        let execution = try direkt1822Field(block,
            "^Schlusstag(?:/-Zeit)? (\(direkt1822Day))(?: ([0-9]{2}:[0-9]{2}:[0-9]{2}))? .+$",
            "Schlusstag").fields
        date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
        let price = try direkt1822Field(block, "^Ausführungskurs (\(direkt1822Number)) ([A-Z]{3}) .+$", "Ausführungskurs").fields
        let priceAmount = try direkt1822Decimal(price[1], precision: 8)
        currency = price[2]
        let gross = try direkt1822Field(block, "^Kurswert (\(direkt1822Money))([-+]?) EUR$", "Kurswert").fields
        let grossAmount = try direkt1822Decimal(gross[1])
        guard grossAmount > 0, priceAmount > 0, buy ? net[2] == "-" && gross[2] == "-" : net[2] != "-" && gross[2] != "-" else {
            throw direkt1822Error("Die Vorzeichen von Kurswert und Kontobetrag widersprechen der Buchungsart.")
        }
        let discount = try direkt1822Optional(block,
            "^Kundenbonifikation (\(direkt1822Number)) % vom Ausgabeaufschlag (\(direkt1822Money)) EUR$",
            "Kundenbonifikation")
        let load = try direkt1822Optional(block, "^Ausgabeaufschlag pro Anteil (\(direkt1822Number)) %$", "Ausgabeaufschlag")
        var rebate: Decimal = 0
        if let discount, let load {
            let fraction = try direkt1822Decimal(load[1], precision: 8) / 100
            rebate = try direkt1822Decimal(discount[2])
            guard trade == "Ausgabe Investmentfonds", currency != "EUR", try direkt1822Decimal(discount[1]) == 100,
                fraction > 0, fraction < 1, rebate == rounded(grossAmount * fraction / (1 + fraction)), units.isEmpty
            else { throw direkt1822Error("Ausgabeaufschlag und vollständige Bonifikation sind nicht eindeutig ausgewiesen.") }
            units.append(direkt1822Unit("FEE", 0))
        } else if discount != nil || load != nil {
            throw direkt1822Error("Zum Ausgabeaufschlag fehlt die zugehörige Bonifikation.")
        }

        guard grossAmount + (buy ? costs - rebate : -costs) == amount else {
            throw direkt1822Error("Kurswert, Kosten, Steuern und Kontobetrag stimmen nicht überein.")
        }
        if currency == "EUR" {
            guard abs(shares * priceAmount - grossAmount) <= Decimal(string: "0.01")!,
                !block.contains(where: { $0.hasPrefix("Devisenkurs ") })
            else { throw direkt1822Error("Ausführungskurs und Kurswert stimmen nicht überein.") }
        } else {
            let fx = try direkt1822Field(block,
                "^Devisenkurs \\(EUR/([A-Z]{3})\\) (\(direkt1822Number)) vom (\(direkt1822Day))$", "Devisenkurs").fields
            let quote = try direkt1822Decimal(fx[2], precision: 10)
            let rate = try direkt1822Rate(quote)
            guard fx[1] == currency, discount != nil, abs(shares * priceAmount * rate - grossAmount) <= Decimal(string: "0.01")!
            else { throw direkt1822Error("Währung oder Ausführungskurs stimmen nicht mit der belegten Fondsausgabe überein.") }
            units.append(direkt1822Unit("GROSS_VALUE", amount, foreign: rounded(amount * quote), currency: currency, rate: rate))
        }
        let orders = Set(direkt1822Matches(block, #"^(Auftragsnummer [0-9]+/[0-9.]+)$"#).map { $0.fields[1] })
        guard orders.count <= 1 else { throw direkt1822Error("Die Auftragsnummer ist mehrdeutig.") }
        let order = orders.first
        let limit = try direkt1822Optional(block, "^(Limit \(direkt1822Number) [A-Z]{3})(?: .*)?$", "Limit")?[1]
        let notes = [order, limit].compactMap { $0 }
        note = notes.isEmpty ? nil : notes.joined(separator: " | ")
        if let index = refund.first {
            let rows = Array(lines.dropFirst(index + 1))
            let refundValue = try direkt1822Field(rows, posting, "Konto der Steuererstattung").fields
            guard refundValue[2] == value[2] else {
                throw direkt1822Error("Verkauf und Steuererstattung nennen unterschiedliche Konten.")
            }
            let refundAmount = try direkt1822Decimal(direkt1822Field(rows,
                "^Ausmachender Betrag (\(direkt1822Money))\\+? EUR$", "Steuererstattung").fields[1])
            let refundUnits = try direkt1822Costs(rows, refund: true)
            guard refundAmount > 0, !refundUnits.isEmpty, refundUnits.allSatisfy({ $0.type == "TAX" }),
                refundUnits.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == refundAmount
            else { throw direkt1822Error("Der Betrag der Steuererstattung ist nicht abgestimmt.") }
            reimbursement = (refundAmount, try importDate(refundValue[1]))
        }
    } else {
        let tax = yield == "Vorabpauschale Investmentfonds"
        type = tax ? "TAXES" : "DIVIDENDS"
        let direction = tax ? "Lasten" : "Gunsten"
        let posting = try direkt1822Field(block,
            "^Den Betrag buchen wir mit Wertstellung (\(direkt1822Day)) zu \(direction) des Kontos .+$", "Wertstellung").fields
        date = try importDate(posting[1])
        let perShare = tax ? "Vorabpauschale pro St\\." : "(?:Ausschüttung|Dividende|Ertrag) pro (?:St\\.|Stück)"
        currency = try direkt1822Field(block,
            "^Zahlbarkeitstag \(direkt1822Day) \(perShare) \(direkt1822Number) ([A-Z]{3})$", "Ertragswährung").fields[1]
        note = try direkt1822Field(block, #"^(Abrechnungsnr\. [A-Za-z0-9]+)$"#, "Abrechnungsnummer").fields[1]
        if tax {
            guard currency == "EUR", net[2] == "-", !units.isEmpty,
                units.allSatisfy({ $0.type == "TAX" }), costs == amount
            else { throw direkt1822Error("Die Vorabpauschale ist nicht als abgestimmte EUR-Steuerbelastung ausgewiesen.") }
            units = []
        } else {
            let gross = try direkt1822Field(block,
                "^(?:Dividendengutschrift|Ausschüttung) (?:(\(direkt1822Money)) ([A-Z]{3}) )?(\(direkt1822Money))\\+ EUR$",
                "Bruttoausschüttung").fields
            let grossAmount = try direkt1822Decimal(gross[3])
            guard net[2] == "+", grossAmount > 0, grossAmount - costs == amount else {
                throw direkt1822Error("Bruttoausschüttung, Abzüge und Gutschrift stimmen nicht überein.")
            }
            let quote = try direkt1822Optional(block,
                "^Devisenkurs EUR / ([A-Z]{3}) +(\(direkt1822Number))$", "Devisenkurs")
            if let quote {
                guard currency != "EUR", quote[1] == currency, gross[2] == currency else {
                    throw direkt1822Error("Die Fremdwährungsangaben der Ausschüttung stimmen nicht überein.")
                }
                let rate = try direkt1822Rate(direkt1822Decimal(quote[2], precision: 10))
                let foreign = try direkt1822Decimal(gross[1])
                guard foreign > 0, rounded(foreign * rate) == grossAmount else {
                    throw direkt1822Error("Devisenkurs und Bruttoausschüttung stimmen nicht überein.")
                }
                units.insert(direkt1822Unit("GROSS_VALUE", grossAmount, foreign: foreign, currency: currency, rate: rate), at: 0)
            } else if currency != "EUR" || !gross[2].isEmpty {
                throw direkt1822Error("Der Devisenkurs der Ausschüttung fehlt.")
            }
            exDate = try direkt1822Optional(block, "^Ex-Tag (\(direkt1822Day))(?: .*)?$", "Ex-Tag").map { try importDate($0[1]) }
        }
    }
    let security = try importSecurity(&result, context, name: name,
        isin: position.fields[3], wkn: position.fields[4], currency: currency)
    guard security.currency == currency || security.currency == "EUR" else {
        throw direkt1822Error("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
    }
    if security.currency == "EUR" { units.removeAll { $0.type == "GROSS_VALUE" } }
    try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
        currency: "EUR", shares: decimalString(shares), securityID: security.id, units: units, note: note)
    if let exDate { result.transactions[0].exDate = exDate }
    if let reimbursement {
        try appendImportTransaction(&result, context, type: "TAX_REFUND", date: reimbursement.date,
            amount: decimalString(reimbursement.amount), currency: "EUR", shares: decimalString(shares),
            securityID: security.id, note: note)
    }
}

private func direkt1822Costs(_ lines: [String], refund: Bool = false) throws -> [TransactionUnit] {
    let rules = [
        ("Kapitalertragsteuer", " .+", "TAX"), ("Solidaritätszuschlag", " .+", "TAX"),
        ("Einbehaltene Quellensteuer", " .+", "TAX"), ("Provision", "(?: .+)?", "FEE"),
        ("Eigene Spesen", "", "FEE"), ("Transaktionsentgelt Börse", "", "FEE"),
        ("Übertragungs-/Liefergebühr", "", "FEE"), ("Handelsentgelt", "", "FEE"),
    ]
    if lines.contains(where: { $0.hasPrefix("Anrechenbare Quellensteuer ") }),
        !lines.contains(where: { $0.hasPrefix("Einbehaltene Quellensteuer ") }) {
        throw direkt1822Error("Anrechenbare und tatsächlich einbehaltene Quellensteuer sind nicht eindeutig zugeordnet.")
    }
    let sign = refund ? "\\+?" : "-"
    return try rules.compactMap { label, middle, kind in
        let rows = lines.filter { $0.hasPrefix(label + " ") }
        guard !rows.isEmpty else { return nil }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: label) + middle + " (\(direkt1822Money))" + sign + " EUR$"
        let amount = try direkt1822Decimal(direkt1822Field(rows, pattern, label).fields[1])
        guard rows.count == 1 else { throw direkt1822Error("\(label) ist mehrfach ausgewiesen.") }
        return direkt1822Unit(kind, amount)
    }
}

private func direkt1822Rate(_ quote: Decimal) throws -> Decimal {
    guard quote >= Decimal(string: "0.000001")!, quote <= 1_000_000 else {
        throw direkt1822Error("Der Devisenkurs liegt außerhalb des unterstützten Bereichs.")
    }
    let rate = 1 / quote
    let truncated = rounded(rate, scale: 10, mode: .down)
    let half = Decimal(string: "0.00000000005")!
    return rate - truncated > half ? truncated + half * 2 : truncated
}

private func direkt1822Unit(_ type: String, _ amount: Decimal, foreign: Decimal? = nil,
    currency: String? = nil, rate: Decimal? = nil) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: "EUR",
        forexAmount: foreign.map { decimalString($0) }, forexCurrency: currency, exchangeRate: rate.map { decimalString($0) })
}

func direkt1822Matches(_ lines: [String], _ pattern: String) -> [(index: Int, fields: [String])] {
    lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
}

func direkt1822Field(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = direkt1822Matches(lines, pattern)
    guard matches.count == 1 else { throw direkt1822Error("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func direkt1822Optional(_ lines: [String], _ pattern: String, _ label: String) throws -> [String]? {
    let matches = direkt1822Matches(lines, pattern)
    guard matches.count <= 1 else { throw direkt1822Error("\(label) ist mehrdeutig.") }
    return matches.first?.fields
}

func direkt1822Decimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func direkt1822Error(_ reason: String) -> PortfolioIOError {
    .invalid("1822direkt: " + reason)
}
