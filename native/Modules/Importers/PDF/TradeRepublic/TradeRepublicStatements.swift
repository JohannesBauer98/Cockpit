import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statement layouts based on TradeRepublicPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let trStatementTitle = "^(?:KONTOAUSZUG|KONTOÜBERSICHT|ACCOUNT STATEMENT SUMMARY|RESUMEN DE ESTADO DE CUENTA|SYNTHÈSE DU RELEVÉ DE COMPTE|ESTRATTO CONTO RIASSUNTIVO)$"
private let trStatementColumns = "^(?:DATUM TYP BESCHREIBUNG ZAHLUNGSEINGANG ZAHLUNGSAUSGANG SALDO|DATE TYPE DESCRIPTION MONEY IN MONEY OUT BALANCE|FECHA TIPO DESCRIPCIÓN ENTRADA DE SALIDA DE BALANCE)$"
private let trMonth = "(?:Jan|Feb|Mär|März|Mar|Apr|Mai|May|Jun|Juni|Jul|Juli|Aug|Sep|Sept|Okt|Oct|Nov|Dez|Dec|ene|abr|ago|dic)\\.?"
private let trInterestRow = "(?:Your interest payment|Interest payment|Zinszahlung|Pago de(?: |\\n)intereses|Pagamento degli interessi|Paiement d.intérêts)"
private let trTransferCategory = "(?:SEPA Echtzeitüberweisung|Überweisung|SEPA-Lastschrift|Transferencia|Transfer|Prämie|Bonus|Belohnung)"
private let trSecuritiesOnly = "(?:Handel|Trade|Comercio|Erträge|Ertrag|Ausschüttung|Dividende|Buy trade|Sell trade|Savings plan execution|Ausführung Handel) "

func trIsStatement(_ text: String) -> Bool { trContains(text, trStatementTitle) }

func trIsStatementLetterhead(_ text: String) -> Bool {
    // Older summaries include the bank name in the page identifier.
    trContains(text, "^(?:Erstellt am|Generated on|Creado el) [^\\n]+\\nTrade Republic Bank GmbH$")
        && trContains(text, "^Trade Republic Bank GmbH (?:Kontakt|Contacts?|Sitz|www\\.traderepublic\\.com)")
        && trContains(text, "^[^\\n]+ IBAN [A-Z]{2}[0-9A-Z]+$")
        && trContains(text, trStatementColumns)
}

private struct TRStatementItem {
    let date: String
    let type: String
    let amount: Decimal
    let note: String?
    let orderGroup: Int
}

func trAppendStatement(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    guard !trContains(text, trInterestRow) else { throw trError("Dieser Kontoauszug enthält Zinsen. Verwende für die Zinsbuchung die separate Zinsabrechnung von Trade Republic. Dieser Kontoauszug wird nicht teilweise übernommen.") }
    let items: [TRStatementItem]
    let currency: String
    if trContains(text, "^KONTOAUSZUG$") {
        (items, currency) = try trOldStatement(text, warnings: &result.warnings)
    } else {
        (items, currency) = (try trModernStatement(text, warnings: &result.warnings), "EUR")
    }
    guard !items.isEmpty else { throw trError("Kontoauszug enthält keine unterstützten Geldbewegungen") }
    // PP processes layout blocks by group and preserves statement order within each block.
    for (_, item) in items.enumerated().sorted(by: { ($0.element.orderGroup, $0.offset) < ($1.element.orderGroup, $1.offset) }) {
        try appendImportTransaction(&result, context, type: item.type, date: item.date, amount: decimalString(item.amount), currency: currency, note: item.note)
    }
}

private func trOldStatement(_ text: String, warnings: inout [String]) throws -> ([TRStatementItem], String) {
    let heading = try trOne(text, "^(?:BUCHUNGSTAG / BUCHUNGSTEXT|WERTSTELLUNG BUCHUNGSTEXT) BETRAG IN ([A-Z]{3})$", "Kontoauszug-Spaltenkopf")
    let currency = try importCurrency(heading[1])
    var items: [TRStatementItem] = [], ignored = false
    let lines = text.components(separatedBy: "\n")
    for (offset, line) in lines.enumerated() {
        guard let row = regexFirst(line, "^(" + pdfDay + ")(?: (.*))?$"), !row[2].isEmpty else { continue }
        let label = row[2]
        let type: String, group: Int
        if regexFirst(label, "^(?:Accepted PayIn:|Einzahlung akzeptiert:|Customer .+ inpayed net:)") != nil { (type, group) = ("DEPOSIT", 0) }
        else if label.hasPrefix("Auszahlung an Referenzkonto ") { (type, group) = ("REMOVAL", 1) }
        else if label.hasPrefix("Steueroptimierung ") { (type, group) = ("TAX_REFUND", 2) }
        else if regexFirst(label, "^(?:Ereignisausführung |Ausführung Handel )") != nil {
            ignored = true; continue
        } else if regexFirst(label, "^(?:[A-Z]{2}[A-Za-z0-9]{8,}|[0-9]+|[0-9]+,?[0-9]+ fee: [0-9.,]+)(?: |$)") != nil
            || (offset > 0 && regexFirst(lines[offset - 1], "^" + pdfDay + " (?:Ausführung Handel|Ereignisausführung) ") != nil) {
            continue
        } else if offset == lines.count - 1, label == "Accepted", !items.isEmpty,
                    items.last?.date == (try importDate(row[1])) {
            warnings.append("Unvollständiges Textfragment am Ende des Kontoauszugs enthält keinen buchbaren Betrag.")
            continue
        } else { throw trError("Nicht zugeordnete Zeile im Kontoauszug: " + label) }
        guard let money = regexFirst(label, " (" + trNumber + ")$") else { throw trError("Kontobetrag fehlt") }
        let signed = try trDecimal(money[1], locale: "de")
        guard type == "REMOVAL" ? signed < 0 : signed > 0 else { throw trError("Vorzeichen im Kontoauszug widerspricht der Buchungsart") }
        items.append(TRStatementItem(date: try importDate(row[1]), type: type, amount: abs(signed), note: nil, orderGroup: group))
    }
    if ignored { warnings.append("Wertpapierumsätze im Kontoauszug benötigen ihre eigene Abrechnung.") }
    return (items, currency)
}

private func trModernStatement(_ text: String, warnings: inout [String]) throws -> [TRStatementItem] {
    let english = trContains(text, "^ACCOUNT STATEMENT SUMMARY$")
    let spanish = trContains(text, "^RESUMEN DE ESTADO DE CUENTA$")
    guard english || spanish || trContains(text, "^KONTOÜBERSICHT$"), trContains(text, trStatementColumns)
        else { throw trError("Sprachvariante oder Umsatzspalten nicht unterstützt") }
    let locale = english ? "en" : "de"
    let initialPattern = english ? "^Securities Account €(" + trNumber + ") "
        : "^(?:Depotkonto|Cashkonto|Cuenta corriente|Cuenta de valores) (" + trNumber + ") € "
    let opening = try trOne(text, initialPattern, "Anfangssaldo des Verrechnungskontos")
    var balance: Decimal? = try trDecimal(opening[1], locale: locale)
    var rows: [[String]] = [], current: [String] = [], inTable = false
    for line in text.components(separatedBy: "\n") {
        if regexFirst(line, trStatementColumns) != nil {
            if !current.isEmpty { rows.append(current); current = [] }
            inTable = true; continue
        }
        if !inTable || line == "DINERO DINERO" { continue }
        if regexFirst(line, "^(?:Seite |Page |Página |Erstellt am |Generated on |Trade Republic Bank GmbH|TRADE REPUBLIC BANK GMBH|BARMITTELÜBERSICHT|HAFTUNGSAUSSCHLUSS|HINWEISE ZUM KONTOAUSZUG|DISCLAIMER|RESUMEN DEL BALANCE|NOTAS SOBRE EL EXTRACTO|```)") != nil {
            if !current.isEmpty { rows.append(current); current = [] }
            inTable = false; continue
        }
        if regexFirst(line, "^[0-9]{2}(?: " + trMonth + "(?: |$)|$)", options: .caseInsensitive) != nil {
            if !current.isEmpty { rows.append(current) }
            current = [line]
        } else if !current.isEmpty { current.append(line) }
        else { throw trError("Umsatzzeile beginnt ohne eindeutiges Datum") }
    }
    if !current.isEmpty { rows.append(current) }
    var items: [TRStatementItem] = [], ignored = false
    for row in rows {
        let previous = balance
        let parsed = try trModernRow(row, locale: locale, spanish: spanish, previous: previous)
        balance = parsed.balance
        if let item = parsed.item { items.append(item) } else { ignored = true }
    }
    if ignored { warnings.append("Wertpapierumsätze und zugehörige Steuerpositionen im Kontoauszug benötigen ihre eigene Abrechnung.") }
    return items
}

private func trModernRow(_ lines: [String], locale: String, spanish: Bool, previous: Decimal?) throws -> (item: TRStatementItem?, balance: Decimal?) {
    let first = try trOne(lines[0], "^([0-9]{2})(?: (" + trMonth + "))?(?: (.*))?$", "Umsatzdatum")
    let day = first[1]
    let hasMonth = !first[2].isEmpty
    var month = first[2], year: String?, fragments: [String] = []
    let details = [first[3]] + lines.dropFirst()
    var printed: Decimal?, after: Decimal?, moneyIndex: Int?
    var moneyInline = false, embeddedYear = false, transferCategoryPrinted = false
    let price = locale == "en" ? "^(.*?) *€(" + trNumber + ") €(" + trNumber + ")(?: ([0-9]{4}))?$"
        : "^(.*?) *(" + trNumber + ") € (" + trNumber + ") €(?: *([0-9]{4}))?$"
    for (index, raw) in details.enumerated() where !raw.isEmpty {
        var line = raw
        if month.isEmpty, let found = regexFirst(line, "^(" + trMonth + ")(?: (.*))?$", options: .caseInsensitive) {
            month = found[1]; line = found[2]
        }
        if let found = regexFirst(line, "^([0-9]{4})(?: (.*))?$"), let y = Int(found[1]), (1990...2100).contains(y) {
            if let year, year != found[1] { throw trError("Widersprüchliches Jahr in einer Umsatzzeile") }
            year = found[1]; line = found[2]
        }
        if let value = regexFirst(line, price) {
            guard printed == nil else { throw trError("Mehrere Umsatzbeträge in einer Zeile") }
            printed = try trDecimal(value[2], locale: locale)
            // Some original texts contain anonymized or typographically altered balances.
            // Use a balance to infer direction only when its amount is unambiguous.
            after = try? trDecimal(value[3], locale: locale)
            if !value[4].isEmpty {
                if let year, year != value[4] { throw trError("Widersprüchliches Jahr am Umsatzsaldo") }
                year = value[4]
            }
            moneyIndex = index
            let categoryOnly = regexFirst(value[1], "^" + trTransferCategory + "$") != nil
            transferCategoryPrinted = categoryOnly
            moneyInline = !value[1].isEmpty && !categoryOnly
            line = categoryOnly ? "" : value[1]
        }
        guard regexFirst(line, "(?<![0-9.,])" + trNumber + " €(?: |$)") == nil
            else { throw trError("Nicht zugeordneter Eurobetrag in einer Umsatzzeile") }
        if let found = regexFirst(line, "^(Überweisung Einzahlung akzeptiert: .*? auf) ([0-9]{4}) (.+)$") {
            if let year, year != found[2] { throw trError("Widersprüchliches Jahr im Einzahlungsbeleg") }
            year = found[2]; embeddedYear = true; line = found[1] + " " + found[3]
        }
        if !line.isEmpty { fragments.append(line) }
    }
    var label = fragments.joined(separator: " ")
    // The securities lines listed on the statement already correspond to separate transactions.
    if regexFirst(label, "^" + trSecuritiesOnly) != nil
        || regexFirst(label, "^(?:Kapitalertragssteueroptimierung Depot|Steuern Kapitalertragssteueroptimierung Depot) .+\\b" + trISINPattern + "\\b") != nil
        || (regexFirst(label, "(?:Savings plan execution|Buy trade|Sell trade) .*\\b" + trISINPattern + "\\b") != nil && regexFirst(label, "\\b(?:Handel|Comercio|Trade)\\b") != nil) {
        return (nil, after)
    }
    guard let amount = printed, amount > 0, let year, let moneyIndex, !month.isEmpty
        else { throw trError("Nicht zugeordnete Umsatzzeile: " + label) }
    let date = try trStatementDate(day, month: month, year: year)
    let type: String, note: String?, group: Int
    let beforeAndAfter = previous.flatMap { before in after.map { $0 - before } }
    let fmt = moneyIndex == 0 && hasMonth ? 0 : hasMonth ? 1 : 2
    if let wire = regexFirst(label, "^SEPA (Incoming transfer from|Outgoing transfer for) (.+) Echtzeitüberweisung$") {
        (type, note, group) = (wire[1].hasPrefix("Incoming") ? "DEPOSIT" : "REMOVAL", wire[2], fmt)
    } else if label.hasPrefix("Transfer Deposit ") || label.hasPrefix("Transfer PayOut ") {
        (type, note, group) = (label.hasPrefix("Transfer Deposit ") ? "DEPOSIT" : "REMOVAL", nil, fmt)
    } else if label.hasPrefix("Referral Refund ") {
        if let beforeAndAfter, beforeAndAfter > 0 {
            throw trError("Der Saldo steigt bei einer als Abgang erkannten Prämienrückerstattung. Prüfe die Buchungsrichtung in der Umsatzansicht von Trade Republic.")
        }
        guard beforeAndAfter == -amount else { throw trError("Die Prämienrückerstattung lässt sich nicht mit der Saldoänderung abgleichen. Prüfe Betrag und Buchungsrichtung in der Umsatzansicht von Trade Republic.") }
        (type, note, group) = ("REMOVAL", nil, fmt)
    } else if let card = regexFirst(label, "^(?:Kartentransaktion|Transacción con tarjeta) (.+)$"), !label.contains("exchange rate:") {
        guard beforeAndAfter == -amount || (fmt != 0 && beforeAndAfter == amount)
            else { throw trError("Richtung der Kartenzahlung ist nicht eindeutig am Saldo erkennbar") }
        (type, note, group) = (beforeAndAfter == amount ? "DEPOSIT" : "REMOVAL", card[1], fmt)
    } else if let card = regexFirst(label, "^(.+?), [0-9.,]+ (?:[A-Z]{3}|[$£])[,]? exchange rate: .* (?:Kartentransaktion|Transacción con tarjeta) .*markup: [0-9.,]+ %$") {
        guard beforeAndAfter == -amount else { throw trError("Abgang einer Fremdwährungs-Kartenzahlung ist nicht belegt") }
        (type, note, group) = ("REMOVAL", card[1], fmt)
    } else if let tax = regexFirst(label, "^Steuern (?:Steueroptimierung|Tax Optimisation|Kapitalertragssteueroptimierung)(?: .*)?$"), !tax.isEmpty {
        guard beforeAndAfter == -amount || beforeAndAfter == amount else { throw trError("Steuerrichtung nicht eindeutig am Saldo erkennbar") }
        (type, note, group) = (beforeAndAfter == -amount ? "TAXES" : "TAX_REFUND", nil, 4 + fmt)
    } else if label.hasPrefix("Gebühren Trade Republic Card") {
        (type, note, group) = ("FEES", "Trade Republic Card", 3)
    } else {
        if let leading = regexFirst(label, "^" + trTransferCategory + " (.+)$") {
            transferCategoryPrinted = true
            label = leading[1]
        }
        if label.hasPrefix("Crypto one percent bonus compensation for orderId:") {
            label = label.replacingOccurrences(of: "- ", with: "-")
        }
        let isDebit = regexFirst(label, "^(?:PayOut to transit|Outgoing transfer for|Sepa Direct Debit transfer to)(?: |$)") != nil
        let isCredit = regexFirst(label, "^(?:Incoming transfer from|Einzahlung akzeptiert:|Accepted PayIn:[^ ]*|Your Saveback payment|Cash reward allocation|Crypto one percent bonus compensation for orderId:|Google Pay Top up)(?: |$)") != nil
        guard transferCategoryPrinted, isDebit || isCredit else { throw trError("Nicht zugeordnete Umsatzart: " + label) }
        guard beforeAndAfter != (isDebit ? amount : -amount) else { throw trError("Saldoänderung widerspricht der Überweisungsrichtung") }
        let displayedNote: String?
        if embeddedYear || (hasMonth && (lines.count > 1 && regexFirst(lines[1], "^[0-9]{4} Überweisung$") != nil) && label.hasPrefix("Einzahlung akzeptiert:")) { displayedNote = nil }
        else if spanish && hasMonth && !moneyInline {
            displayedNote = label.replacingOccurrences(of: " (", with: "(")
        } else if spanish && isDebit { displayedNote = label.replacingOccurrences(of: "^Outgoing transfer for ", with: "", options: .regularExpression) }
        else { displayedNote = label }
        (type, note, group) = (isDebit ? "REMOVAL" : "DEPOSIT", displayedNote, fmt)
    }
    return (TRStatementItem(date: date, type: type, amount: amount, note: note, orderGroup: group), after)
}

private func trStatementDate(_ day: String, month: String, year: String) throws -> String {
    let months = [
        ["jan", "ene"], ["feb"], ["mär", "märz", "mar"], ["apr", "abr"], ["mai", "may"], ["jun", "juni"],
        ["jul", "juli"], ["aug", "ago"], ["sep", "sept"], ["okt", "oct"], ["nov"], ["dez", "dec", "dic"]
    ]
    guard let index = months.firstIndex(where: { $0.contains(month.lowercased().replacingOccurrences(of: ".", with: "")) })
        else { throw trError("Unbekannter Monat im Kontoauszug: " + month) }
    return try importDate(year + "-" + String(format: "%02d", index + 1) + "-" + day)
}
