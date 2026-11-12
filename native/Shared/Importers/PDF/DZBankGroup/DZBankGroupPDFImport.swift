import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on DZBankGruppePDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let dzIssuer = #"^ *(?:(?:Volksbank|GLS Bank|VR-Bank|VRB)\b[^\n]* · |Postfach 12 40 · 97755 Hammelburg\b)"#
private let dzTitle = #"^(Wertpapier Abrechnung (?:Kauf|Verkauf)|Dividendengutschrift|Ausschüttung Investmentfonds|Ertragsgutschrift(?: nach § 27 KStG)?|Zinsgutschrift|Vorabpauschale Investmentfonds|Aktiensplit \(Neueinteilung des Grundkapitals\))$"#
let dzDay = #"[0-9]{2}\.[0-9]{2}\.[0-9]{4}"#
let dzMoney = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+),[0-9]{2}"#
let dzNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#

func isDZBankGroupDocument(_ raw: String) -> Bool {
    let head = String(raw.prefix(4_096)).replacingOccurrences(of: "\u{feff}", with: "")
    return head.contains("Union Investment - Kundenservice")
        || (regexFirst(head, dzIssuer, options: .anchorsMatchLines) != nil
            && regexFirst(head, #"(?m)^ *(?:Wertpapier Abrechnung |Dividendengutschrift|Ausschüttung Investmentfonds|Ertragsgutschrift|Zinsgutschrift|Vorabpauschale Investmentfonds|Aktiensplit \()"#) != nil)
}

func parseDZBankGroupPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "DZ Bank Gruppe")
    do {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.allSatisfy({ $0.utf8.count <= 4_096 }), context.accountCurrency == "EUR" else {
            throw dzError("Belegzeilen oder ausgewähltes EUR-Konto fehlen.")
        }
        if lines.contains("Union Investment - Kundenservice")
            || lines.contains(where: { $0.hasSuffix(" Union Investment - Kundenservice") }) {
            try parseDZUnionStatement(lines, context: context, result: &result)
            return result
        }

        let title = try dzField(lines, dzTitle, "Belegart")
        if title.fields[1].hasPrefix("Aktiensplit") {
            throw dzError("Der Aktiensplit benötigt eine Kapitalmaßnahme.")
        }
        let refundHeading = lines.indices.filter { lines[$0] == "Steuerliche Ausgleichrechnung" }
        guard refundHeading.count <= 1,
            refundHeading.first.map({ $0 > title.index && title.fields[1].hasSuffix("Verkauf") }) ?? true
        else { throw dzError("Die steuerliche Ausgleichrechnung ist mehrdeutig.") }
        let primary = Array(lines.prefix(refundHeading.first ?? lines.count))
        let position = try dzField(primary,
            "^(Stück|EUR) (\(dzNumber)) (.+?) +([A-Z]{2}[A-Z0-9]{9}[0-9]) \\(([A-Z0-9]{6})\\)$",
            "Wertpapier")
        let holding = try dzDecimal(position.fields[2], precision: 8)
        let nominal = position.fields[1] == "EUR"
        guard holding > 0, primary.indices.contains(position.index + 1) else {
            throw dzError("Die Wertpapierposition ist unvollständig.")
        }
        let shares = decimalString(nominal ? holding / 100 : holding)
        let name = position.fields[3] + " " + primary[position.index + 1]
        let net = try dzField(primary, "^Ausmachender Betrag (\(dzMoney))([-+]?) EUR$", "Nettobetrag").fields
        let amount = try dzDecimal(net[1])
        guard amount > 0 else { throw dzError("Der Buchungsbetrag muss positiv sein.") }
        let costs = try dzCosts(primary)
        let charges = costs.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
        let trade = title.fields[1].hasPrefix("Wertpapier Abrechnung")
        let advanceTax = title.fields[1] == "Vorabpauschale Investmentfonds"

        var currency = "EUR"
        var type = "DIVIDENDS"
        var date: String
        var units = costs
        var note: String?
        var exDate: String?
        var refund: (date: String, amount: Decimal, note: String, accountId: String, mapping: String?)?
        if trade {
            let buy = title.fields[1].hasSuffix("Kauf")
            type = buy ? "BUY" : "SELL"
            let gross = try dzField(primary, "^Kurswert (\(dzMoney))([-+]?) EUR$", "Kurswert").fields
            let execution = try dzField(primary, "^Ausführungskurs (\(dzNumber)) EUR(?: .*)?$", "Ausführungskurs").fields
            let grossAmount = try dzDecimal(gross[1])
            let price = try dzDecimal(execution[1], precision: 8)
            guard !nominal, price > 0, grossAmount > 0, rounded(holding * price) == grossAmount,
                (buy ? net[2] == "-" && gross[2] == "-" : net[2] != "-" && gross[2] != "-"),
                grossAmount + (buy ? charges : -charges) == amount,
                !primary.contains(where: { $0.hasPrefix("Devisenkurs ") })
            else { throw dzError("Ausführungskurs, Kurswert, Kosten und Kontobetrag stimmen nicht überein.") }
            let time = try dzField(primary,
                "^Schlusstag/-Zeit (\(dzDay)) ([0-9]{2}:[0-9]{2}:[0-9]{2})(?: .*)?$", "Schlusstag").fields
            date = try importDate(time[1] + " " + time[2])
            let notes = primary.filter { $0.hasPrefix("Limit ") || $0.hasPrefix("Stoplimit ") }
            guard notes.count <= 1 else { throw dzError("Die Limitangabe ist mehrdeutig.") }
            note = notes.first
            if let index = refundHeading.first {
                refund = try dzTradeRefund(primary, Array(lines.dropFirst(index + 1)), context: context)
            }
        } else {
            let posting = try dzField(primary,
                "^Den Betrag buchen wir mit Wertstellung (\(dzDay)) zu (Lasten|Gunsten) des Kontos .+$",
                "Wertstellung").fields
            date = try importDate(posting[1])
            if advanceTax {
                type = "TAXES"
                let identifiers = Set(primary.compactMap { regexFirst($0, #"^Abrechnungsnr\. ([0-9]+)(?: .*)?$"#)?[1] })
                guard let identifier = identifiers.first, identifiers.count == 1,
                    !nominal, posting[2] == "Lasten", net[2] == "-", charges == amount,
                    !costs.isEmpty, costs.allSatisfy({ $0.type == "TAX" }),
                    primary.contains(where: { $0.hasPrefix("Zahlbarkeitstag ") && $0.contains("Vorabpauschale pro St.") && $0.hasSuffix(" EUR") })
                else { throw dzError("Die Vorabpauschale ist nicht als eindeutige EUR-Steuerbelastung ausgewiesen.") }
                note = "Abrechnungsnr. " + identifier
                units = []
            } else {
                guard posting[2] == "Gunsten", net[2] == "+" else {
                    throw dzError("Die Ausschüttung ist nicht als Gutschrift ausgewiesen.")
                }
                let grossLabel = "(?:Dividendengutschrift(?: nach § 27 KStG)?|Ausschüttung|Zinsertrag)"
                let gross = try dzField(primary,
                    "^\(grossLabel) (?:(\(dzMoney)) ([A-Z]{3}) )?(\(dzMoney))\\+ EUR$", "Bruttoausschüttung").fields
                let grossAmount = try dzDecimal(gross[3])
                guard grossAmount > 0, grossAmount - charges == amount else {
                    throw dzError("Bruttoausschüttung, Kosten und Gutschrift stimmen nicht überein.")
                }
                let rateRows = primary.filter { $0.hasPrefix("Devisenkurs ") }
                if !gross[2].isEmpty {
                    currency = gross[2]
                    let statedCurrency = try dzField(primary,
                        #"^Zahlbarkeitstag .+ (?:Dividende +pro Stück|Ertrag +pro Stück|Ausschüttung pro St\.) [0-9.,]+ ([A-Z]{3})$"#,
                        "Ausschüttungswährung").fields[1]
                    let quote = try dzField(rateRows, "^Devisenkurs EUR / ([A-Z]{3}) +(\(dzNumber))$", "Devisenkurs").fields
                    let foreign = try dzDecimal(gross[1])
                    let rate = try dzDecimal(quote[2], precision: 10)
                    guard !nominal, currency != "EUR", currency == quote[1], currency == statedCurrency,
                        foreign > 0, rate >= Decimal(string: "0.000001")!, rate <= 1_000_000,
                        rounded(foreign / rate) == grossAmount
                    else { throw dzError("Die Währungsumrechnung der Ausschüttung ist widersprüchlich.") }
                    let inverse = 1 / rate
                    let down = rounded(inverse, scale: 10, mode: .down)
                    let half = Decimal(string: "0.00000000005")!
                    units.insert(TransactionUnit(type: "GROSS_VALUE", amount: decimalString(grossAmount),
                        currency: "EUR", forexAmount: decimalString(foreign), forexCurrency: currency,
                        exchangeRate: decimalString(inverse - down > half ? down + half * 2 : down)), at: 0)
                } else if !rateRows.isEmpty {
                    throw dzError("Die EUR-Ausschüttung enthält einen nicht zugeordneten Devisenkurs.")
                }
                let exRows = primary.filter { $0.hasPrefix("Ex-Tag ") }
                if !exRows.isEmpty {
                    exDate = try importDate(dzField(exRows, "^Ex-Tag (\(dzDay))(?: .*)?$", "Ex-Tag").fields[1])
                    note = regexFirst(exRows[0], #" Art der Dividende (.+)$"#)?[1]
                }
            }
        }

        let security = try importSecurity(&result, context, name: name,
            isin: position.fields[4], wkn: position.fields[5], currency: currency)
        guard security.currency == currency || (!trade && !advanceTax && security.currency == "EUR") else {
            throw dzError("Die vorhandene Wertpapierwährung passt nicht zum Beleg.")
        }
        if security.currency == "EUR" {
            units.removeAll { $0.type == "GROSS_VALUE" }
        }
        try appendImportTransaction(&result, context, type: type, date: date, amount: decimalString(amount),
            currency: "EUR", shares: shares, securityID: security.id, units: units, note: note)
        result.transactions[0].exDate = exDate
        if let refund {
            var target = context
            target.accountId = refund.accountId
            try appendImportTransaction(&result, target, type: "TAX_REFUND", date: refund.date,
                amount: decimalString(refund.amount), currency: "EUR", shares: shares,
                securityID: security.id, note: refund.note)
            result.atomicBookingGroups = [result.transactions.map(\.id)]
            if let mapping = refund.mapping { result.warnings.append(mapping) }
        }
    } catch {
        result.transactions.removeAll()
        result.securities.removeAll()
        result.atomicBookingGroups = nil
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func dzTradeRefund(_ sale: [String], _ refund: [String], context: ImportContext) throws
    -> (date: String, amount: Decimal, note: String, accountId: String, mapping: String?) {
    let posting = "^Den Gegenwert buchen wir mit Valuta (\(dzDay)) zu Gunsten des Kontos ([A-Za-z0-9]+)(?: .*)?$"
    let saleAccount = try dzField(sale, posting, "Verkaufskonto").fields[2]
    let refundPosting = try dzField(refund, posting, "Erstattungskonto").fields
    var accountId = context.accountId
    var mapping: String?
    if saleAccount != refundPosting[2] {
        guard let target = context.pdfTransferAccount, !target.id.isEmpty, target.id != context.accountId,
              target.currency == "EUR", target.retired != true else {
            throw dzError("Sale and tax refund name different accounts. Select the refund's counterpart account in EUR.")
        }
        accountId = target.id
        mapping = "DZ Bank: the sale account \(saleAccount) uses the primary destination. The tax refund account \(refundPosting[2]) uses the selected counterpart. Verify both destinations before importing."
    }
    let total = try dzDecimal(dzField(refund, "^Ausmachender Betrag (\(dzMoney))\\+? EUR$", "Steuererstattung").fields[1])
    let units = try dzCosts(refund, refunded: true)
    guard total > 0, !units.isEmpty, units.allSatisfy({ $0.type == "TAX" }),
        units.reduce(Decimal.zero, { $0 + decimalValue($1.amount) }) == total
    else { throw dzError("Die Steuererstattung stimmt nicht mit den ausgewiesenen Steuerbeträgen überein.") }
    let note = try dzField(refund, "^Verrechnete Aktienverluste \(dzMoney)- EUR$", "Aktienverluste").fields[0]
    return (try importDate(refundPosting[1]), total, note, accountId, mapping)
}

private func dzCosts(_ lines: [String], refunded: Bool = false) throws -> [TransactionUnit] {
    let amount = "(\(dzMoney))\(refunded ? "\\+?" : "-") EUR$"
    let percent = #"\S+ *% auf .+ "#
    let paidWithholding = lines.contains { $0.hasPrefix("Einbehaltene Quellensteuer ") }
    let rules: [(label: String, middle: String, type: String, grouped: Bool)] = [
        ("Finanztransaktionssteuer", "", "TAX", false),
        ("Kapitalertragsteuer", percent, "TAX", true),
        ("Solidaritätszuschlag", percent, "TAX", true),
        ("Kirchensteuer", percent, "TAX", true),
        ("Einbehaltene Quellensteuer", percent, "TAX", false),
        ("Provision", "(?:[0-9.,]+ % .+ )?", "FEE", false),
        ("Transaktionsentgelt Börse", "", "FEE", false),
        ("Übertragungs-/Liefergebühr", "", "FEE", false),
        ("Eigene Spesen", "", "FEE", false),
    ]
    let groups = lines.filter { $0.hasPrefix("Anteilige Berechnungsgrundlage für ") }
    guard groups.isEmpty || (groups.count == 2 && groups.allSatisfy({ $0.contains("(50,00 %)") })),
        paidWithholding || !lines.contains(where: { $0.hasPrefix("Anrechenbare Quellensteuer ") })
    else { throw dzError("Steuergruppen oder Quellensteuer sind nicht eindeutig zugeordnet.") }
    var units: [TransactionUnit] = []
    for rule in rules {
        let rows = lines.filter { $0 == rule.label || $0.hasPrefix(rule.label + " ") }
        guard rows.count <= (rule.grouped && !groups.isEmpty ? 2 : 1) else {
            throw dzError("\(rule.label) erscheint in nicht zugeordneten Gruppen.")
        }
        let pattern = "^" + NSRegularExpression.escapedPattern(for: rule.label) + " " + rule.middle + amount
        for row in rows {
            let value = try dzDecimal(dzField([row], pattern, rule.label).fields[1])
            if value > 0 {
                units.append(TransactionUnit(type: rule.type, amount: decimalString(value), currency: "EUR"))
            }
        }
    }
    return units
}

func dzField(_ lines: [String], _ pattern: String, _ label: String) throws -> (index: Int, fields: [String]) {
    let matches = lines.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count == 1 else { throw dzError("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

func dzDecimal(_ value: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(value, locale: "de", precision: precision))
}

func dzError(_ message: String) -> PortfolioIOError {
    .invalid("DZ Bank Gruppe: " + message)
}
