import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement rules based on the corresponding PDF extractors in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

enum AdditionalStatementBank: String {
    case crowdestor = "Crowdestor OÜ"
    case ginmon = "Ginmon"
    case sberbank = "Sberbank Europe AG"
    case whitebox = "Whitebox GmbH"
    case suravenir = "Crédit Mutuel Alliance Fédérale (Suravenir)"
    case bigbank = "Bigbank"
    case solaris = "Solaris"
    case modena = "Modena Estonia OÜ"
    case ayvens = "Ayvens Bank"
    case medirect = "MeDirect Bank"
    case nordlb = "Norddeutsche Landesbank"

    static func identify(_ raw: String) -> Self? {
        if raw.contains("FLEX STATEMENT - CR-"), raw.contains("Date Goal Type Amount (") { return .crowdestor }
        if raw.contains("Ginmon Vermögensverwaltung GmbH"), raw.contains("Rechnungsdatum / Invoice date:") { return .ginmon }
        if raw.contains("Sberbank Europe AG Zweigniederlassung"), raw.contains("Kontoauszug Nr.") { return .sberbank }
        if raw.contains("Whitebox GmbH"), raw.contains("Gebührenabrechnung für") { return .whitebox }
        if raw.contains("Suravenir - Siège social"), raw.contains("Objet : Confirmation de versement") { return .suravenir }
        if raw.contains("BIGBANK AS"), raw.contains("Betrag in ") { return .bigbank }
        if raw.contains("Unterstützt von der Solarisbank AG"), raw.contains("Rechnungsabschluss") { return .solaris }
        if raw.contains("Solaris SE Amtsgericht"), raw.contains("KONTOAUSZUG ERÖFFNUNGSBILANZ") { return .solaris }
        if raw.contains("Income statement"), raw.contains("Total Vault Net Income"), raw.contains("Vault Income") { return .modena }
        if raw.contains("Ayvens Bank"), raw.contains("Datum Referenzkonto Beschreibung Betrag") { return .ayvens }
        if raw.contains("MeDirect Bank NV"), raw.contains("Transactiebevestiging") { return .medirect }
        if raw.contains("Norddeutsche Landesbank Girozentrale"), raw.contains("Dividendengutschrift") { return .nordlb }
        return nil
    }
}

func parseAdditionalStatementPDF(_ raw: String, bank: AdditionalStatementBank, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: bank.rawValue)
    let document = StatementPDFText(raw)
    do {
        switch bank {
        case .crowdestor: try parseCrowdestorStatement(document, context: context, result: &result)
        case .ginmon: try parseGinmonInvoice(document, context: context, result: &result)
        case .sberbank: try parseSberbankStatement(document, context: context, result: &result)
        case .whitebox: try parseWhiteboxInvoice(document, context: context, result: &result)
        case .suravenir: try parseSuravenirOrder(document, context: context, result: &result)
        case .bigbank: try parseBigbankStatement(document, context: context, result: &result)
        case .solaris: try parseSolarisStatement(document, context: context, result: &result)
        case .modena: try parseModenaStatement(document, context: context, result: &result)
        case .ayvens: try parseAyvensStatement(document, context: context, result: &result)
        case .medirect: try parseMeDirectOrder(document, context: context, result: &result)
        case .nordlb: try parseNordLBDividend(document, context: context, result: &result)
        }
        guard !result.transactions.isEmpty || result.skippedItems?.isEmpty == false else { throw PortfolioIOError.invalid("Keine unterstützten Buchungen erkannt.") }
    } catch {
        result = ImportPreview(source: bank.rawValue)
        result.errors = ["\(bank.rawValue): \(error.localizedDescription)"]
    }
    return result
}

struct StatementPDFText {
    let text: String

    init(_ raw: String) {
        text = raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .joined(separator: "\n")
    }

    func matches(_ pattern: String) -> [[String]] {
        regexMatches(text, pattern, options: .anchorsMatchLines)
    }

    func single(_ pattern: String, label: String) throws -> [String] {
        let entries = matches(pattern)
        guard entries.count == 1 else { throw PortfolioIOError.invalid("\(label) fehlt oder ist mehrdeutig.") }
        return entries[0]
    }

    func optional(_ pattern: String, label: String) throws -> String? {
        let entries = matches(pattern)
        guard entries.count <= 1 else { throw PortfolioIOError.invalid("\(label) ist mehrdeutig.") }
        return entries.first?[1]
    }
}

private func statementAmount(_ amount: String, locale: String = "de") throws -> String {
    let value = try importNumber(amount, locale: locale, precision: 2)
    guard decimalValue(value) > 0 else { throw PortfolioIOError.invalid("Es wurde kein positiver Betrag erkannt.") }
    return value
}

private func parseCrowdestorStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^FLEX STATEMENT - CR-[0-9]+$"#, label: "Auszugstitel")
    let headers = document.matches(#"^Date Goal Type Amount \((\p{Sc})\) Balance \((\p{Sc})\)$"#)
    guard !headers.isEmpty, headers.allSatisfy({ $0[1] == "€" && $0[2] == "€" }) else {
        throw PortfolioIOError.invalid("Nur einheitliche EUR-Kontoauszüge sind unterstützt.")
    }
    let datePattern = #"\d{2}\.\d{2}\.\d{4}"#
    let rows = document.matches("^(\(datePattern)) CRF-[0-9-]+ (.+)$")
    var omitted = 0
    for row in rows {
        if let match = regexFirst(row[2], #"^(Deposit|Profit) \+([0-9,.]+) [0-9,.]+$"#) {
            try appendImportTransaction(
                &result, context, type: match[1] == "Deposit" ? "DEPOSIT" : "INTEREST",
                date: importDate(row[1]), amount: statementAmount(match[2], locale: "en"), currency: "EUR")
        } else if regexFirst(row[2], #"^Automatic(?:ithdrawal| withdrawal)?(?: -[0-9,.]+ [0-9,.]+w?)?$"#) != nil {
            omitted += 1
        } else {
            throw PortfolioIOError.invalid("Unbekannte Buchungszeile am \(row[1]).")
        }
    }
    guard document.matches("^\(datePattern) .+$").count == rows.count else {
        throw PortfolioIOError.invalid("Eine Buchungszeile kann keinem Flex-Ziel zugeordnet werden.")
    }
    let incoming = try document.single(#"^Incoming transactions €\+([0-9,.]+)$"#, label: "Summe der Zugänge")[1]
    let parsedTotal = result.transactions.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    guard try decimalValue(statementAmount(incoming, locale: "en")) == parsedTotal else {
        throw PortfolioIOError.invalid("Die erkannten Zugänge stimmen nicht mit der Auszugssumme überein.")
    }
    if omitted > 0 {
        result.warnings.append("Wie in Portfolio Performance wurden \(omitted) automatische Auszahlungen ausgelassen. Prüfe diese separat im Kontoauszug.")
    }
}

private func parseGinmonInvoice(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Gebührenabrechnung .+$"#, label: "Gebührenabrechnung")
    let date = try document.single(#"^Rechnungsdatum / Invoice date: (\d{2}\.\d{2}\.\d{4})$"#, label: "Rechnungsdatum")[1]
    let total = try document.single(#"^Rechnungsbetrag ([0-9,.]+) €$"#, label: "Rechnungsbetrag")[1]
    let reference = try document.optional(#"^Rechnungsnummer.*: (\S.*)$"#, label: "Rechnungsnummer")
    let period = try document.optional(#"^Zeitraum vom (\d{2}\.\d{2}\.\d{4} – \d{2}\.\d{2}\.\d{4})$"#, label: "Zeitraum")
    let notes = [reference.map { "R.-Nr.: \($0)" }, period].compactMap { $0 }
    try appendImportTransaction(
        &result, context, type: "FEES", date: importDate(date),
        amount: statementAmount(total, locale: "en"), currency: "EUR",
        note: notes.isEmpty ? nil : notes.joined(separator: " | "))
}

private func parseSberbankStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Tagesgeld$"#, label: "Tagesgeld-Auszug")
    _ = try document.single(#"^EUR-Konto Kontonummer \S+$"#, label: "EUR-Konto")
    let year = try document.single(#"^.* Kontoauszug Nr\. \d+/(\d{4})$"#, label: "Auszugsjahr")[1]
    let rows = document.matches(#"^\d{2}\.\d{2}\. (\d{2}\.\d{2}\.) Überweisungsgutschr\. ([0-9,.]+) ([SH])$"#)
    guard document.matches(#"^\d{2}\.\d{2}\. \d{2}\.\d{2}\. .+$"#).count == rows.count else {
        throw PortfolioIOError.invalid("Der Auszug enthält eine unbekannte Buchungszeile.")
    }
    for row in rows {
        try appendImportTransaction(
            &result, context, type: row[3] == "H" ? "DEPOSIT" : "REMOVAL",
            date: importDate(row[1] + year), amount: statementAmount(row[2]),
            currency: "EUR", note: "Überweisungsgutschrift")
    }
    result.warnings.append("Wie in Portfolio Performance wurden die gedruckten Tagesgeldsalden nicht als Buchungen übernommen. Prüfe den Saldo nach dem Import.")
}

private func parseWhiteboxInvoice(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Gebührenabrechnung für .+$"#, label: "Gebührenabrechnung")
    let date = try document.single(#"^(\d{1,2}\. [A-Za-zäöüÄÖÜ]+ \d{4})$"#, label: "Rechnungsdatum")[1]
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "de_DE")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "d. MMMM yyyy"
    guard let parsed = formatter.date(from: date), formatter.string(from: parsed) == date else {
        throw PortfolioIOError.invalid("Ungültiges Rechnungsdatum.")
    }
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let dateString = try importDate(formatter.string(from: parsed))
    let rows = document.matches(#"^\d+ € [0-9,.]+ € ([0-9,.]+) € ([0-9,.]+)$"#)
    guard rows.count == document.matches(#"^\d+ \p{Sc} .+$"#).count else {
        throw PortfolioIOError.invalid("Gebührenzeile ist unvollständig oder in Fremdwährung.")
    }
    for row in rows {
        let net = decimalValue(try importNumber(row[1], locale: "de", precision: 2))
        let amount = try statementAmount(row[2])
        guard decimalValue(amount) >= net else { throw PortfolioIOError.invalid("Gebührenbeträge widersprechen sich.") }
        try appendImportTransaction(&result, context, type: "FEES", date: dateString, amount: amount, currency: "EUR")
    }
    if rows.count > 1 {
        result.warnings.append("Mehrere Gebührenzeilen werden dem gewählten Zielkonto zugeordnet.")
    }
}

private func parseSuravenirOrder(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Objet : Confirmation de versement$"#, label: "Bestätigung des Kaufs")
    let gross = try document.single(#"^Montant brut \(frais inclus\) : ([0-9 ,]+) €$"#, label: "Bruttobetrag")[1]
    let net = try document.single(#"^Montant net : ([0-9 ,]+) €$"#, label: "Nettobetrag")[1]
    let fee = try document.single(#"^Frais de Versement : ([0-9 ,]+) €$"#, label: "Gebühr")[1]
    let paymentDate = try document.single(#"^.*Date du versement : (\d{2})/(\d{2})/(\d{4})$"#, label: "Zahltag")
    let table = try document.single(#"(?m)^Objet : Confirmation de versement\n([\s\S]+?)\nTotal [0-9 ,]+$"#, label: "Wertpapieraufteilung")[1]
    let tableText = StatementPDFText(table)
    let holding = try tableText.single(
        #"^(.+) ([A-Z]{2}[A-Z0-9]{9}[0-9]) \d{2}/\d{2}/\d{4} [0-9 ]+,\d{2} ([0-9 ]+,\d+) ([0-9 ]+,\d{2})$"#,
        label: "Einzelne Wertpapierposition")
    let amount = try statementAmount(net)
    guard try statementAmount(gross) == amount, try statementAmount(holding[4]) == amount,
          try importNumber(fee, locale: "de", precision: 2) == "0" else {
        throw PortfolioIOError.invalid("Nur ein einzelner Kauf ohne Gebühr ist unterstützt.")
    }
    let security = try importSecurity(&result, context, name: holding[1], isin: holding[2], currency: "EUR")
    guard security.currency == "EUR" else { throw PortfolioIOError.invalid("Abweichende Wertpapierwährung.") }
    let date = try importDate("\(paymentDate[3])-\(paymentDate[2])-\(paymentDate[1])")
    try appendImportTransaction(
        &result, context, type: "BUY", date: date, amount: amount, currency: "EUR",
        shares: importNumber(holding[3], locale: "de"), securityID: security.id)
}

private func parseBigbankStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Kontoauszug von \d{2}\.\d{2}\.\d{4} bis \d{2}\.\d{2}\.\d{4}$"#, label: "Auszugszeitraum")
    _ = try document.single(#"^Datum Gegenkonto Buchung Name Betrag in EUR$"#, label: "EUR-Buchungstabelle")
    let rows = document.matches(#"^(\d{2}\.\d{2}\.\d{4}) (?:[A-Z]{2}[A-Z0-9]+ )?(Einzahlung|Auszahlung|Interne Belastung|Zinsgutschrift).* ([+-])([0-9][0-9 ,.]+)$"#)
    guard document.matches(#"^\d{2}\.\d{2}\.\d{4} .+$"#).count == rows.count else {
        throw PortfolioIOError.invalid("Unbekannte Buchungszeile im Bigbank-Auszug.")
    }
    var income = Decimal.zero
    var charges = Decimal.zero
    for row in rows {
        let type: String
        switch row[2] {
        case "Einzahlung": type = "DEPOSIT"
        case "Zinsgutschrift": type = "INTEREST"
        default: type = "REMOVAL"
        }
        let isDebit = type == "REMOVAL"
        guard row[3] == (isDebit ? "-" : "+") else { throw PortfolioIOError.invalid("Buchungsrichtung widerspricht dem Vorzeichen.") }
        let amount = try statementAmount(row[4])
        if isDebit { charges += decimalValue(amount) } else { income += decimalValue(amount) }
        try appendImportTransaction(
            &result, context, type: type, date: importDate(row[1]), amount: amount, currency: "EUR")
    }
    let inflow = try document.single(#"^Summe Gutschriften \+([0-9 ,.]+)$"#, label: "Gutschriften gesamt")[1]
    let outflow = try document.single(#"^Summe Belastungen -([0-9 ,.]+)$"#, label: "Belastungen gesamt")[1]
    guard try decimalValue(importNumber(inflow, locale: "de", precision: 2)) == income,
          try decimalValue(importNumber(outflow, locale: "de", precision: 2)) == charges else {
        throw PortfolioIOError.invalid("Buchungen stimmen nicht mit den gedruckten Summen überein.")
    }
    let balances = try document.matches(#"^Endsaldo \d{2}\.\d{2}\.\d{4} ([0-9 ,.]+)$"#)
        .map { try importNumber($0[1], locale: "de", precision: 2) }
    if Set(balances).count > 1 {
        result.warnings.append("Der Beleg druckt unterschiedliche Endsalden. Die Buchungsbeträge stimmen mit den ausgewiesenen Zu- und Abflüssen überein.")
    }
}

private func parseSolarisStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    let day = #"\d{2}\.\d{2}\.\d{4}"#
    let closing = !document.matches(#"^Rechnungsabschluss$"#).isEmpty
    let statement = !document.matches(#"^KONTOAUSZUG ERÖFFNUNGSBILANZ ABSCHLUSSSALDO$"#).isEmpty
    guard closing != statement else { throw PortfolioIOError.invalid("Solaris-Auszugslayout ist nicht eindeutig.") }
    if closing {
        let rows = document.matches("^(\(day)) \(day) (.+) (-?[0-9.,]+) EUR$")
        guard document.matches("^\(day) \(day) .+$").count == rows.count else {
            throw PortfolioIOError.invalid("Unvollständige oder fremdwährungsige Solaris-Buchung.")
        }
        var credits: [(String, String, String)] = []
        var debits: [(String, String, String)] = []
        for row in rows {
            let debit = row[3].hasPrefix("-")
            let markers = debit ? #"(Kartenzahlung|Überweisung|SEPA-Lastschrift|SEPA-Überweisung)"#
                : #"(SEPA-Überweisung|Überweisung|Kartenvorgang)"#
            guard let note = regexFirst(row[2], "^.*\(markers)(.*)$")?[2] else {
                throw PortfolioIOError.invalid("Unbekannter Solaris-Buchungstyp.")
            }
            let entry = (try importDate(row[1]),
                         try statementAmount(String(row[3].dropFirst(debit ? 1 : 0))),
                         note.trimmingCharacters(in: .whitespaces))
            if debit { debits.append(entry) } else { credits.append(entry) }
        }
        for (type, entries) in [("DEPOSIT", credits), ("REMOVAL", debits)] {
            for (date, amount, note) in entries {
                try appendImportTransaction(&result, context, type: type, date: date, amount: amount,
                                            currency: "EUR", note: note)
            }
        }
    } else {
        let rows = document.matches("^(.+) \(day) (\(day)) (-?[0-9.]+)€$")
        guard document.matches("^.+ \(day) \(day) .+$").count == rows.count else {
            throw PortfolioIOError.invalid("Unvollständige oder fremdwährungsige Solaris-Buchung.")
        }
        for row in rows {
            let debit = row[3].hasPrefix("-")
            try appendImportTransaction(
                &result, context, type: debit ? "REMOVAL" : "DEPOSIT", date: importDate(row[2]),
                amount: statementAmount(String(row[3].dropFirst(debit ? 1 : 0)), locale: "en"),
                currency: "EUR", note: row[1])
        }
    }
}

private func parseModenaStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    let timestamp = #"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}"#
    let typePattern = "(Vault revenue share|Vault signup bonus|Vault campaign bonus|Vault accrued revenue|Debt claims buyback)"
    let rows = document.matches("^(\(timestamp)) \(typePattern) €(-?)([0-9.,]+)$")
    guard document.matches("^\(timestamp).+$").count == rows.count else {
        throw PortfolioIOError.invalid("Unbekannte oder fremdwährungsige Modena-Buchungszeile.")
    }
    for row in rows {
        let type: String
        switch row[2] {
        case "Vault signup bonus", "Vault campaign bonus": type = "DEPOSIT"
        case "Debt claims buyback": type = "INTEREST_CHARGE"
        default: type = "INTEREST"
        }
        let date = try importDate(row[1])
        let amount = try importNumber(row[4], locale: "en", precision: 2)
        guard row[3] == (type == "INTEREST_CHARGE" ? "-" : "") else {
            throw PortfolioIOError.invalid("Buchungsrichtung widerspricht dem Vorzeichen.")
        }
        if amount == "0" {
            if result.skippedItems == nil { result.skippedItems = [] }
            result.skippedItems?.append(ImportSkippedItem(
                reason: "Keine Buchung für einen Nullbetrag.", date: date, amount: amount,
                currency: "EUR", shares: "0"))
            result.warnings.append("Modena-Zeile vom \(date) mit Nullbetrag ausgelassen.")
        } else {
            try appendImportTransaction(&result, context, type: type, date: date, amount: amount,
                                        currency: "EUR", note: row[2])
        }
    }
}

private func parseAyvensStatement(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Datum Referenzkonto Beschreibung Betrag$"#, label: "Auszugstabelle")
    let day = #"\d{2}-\d{2}-\d{4}"#
    let rows = document.matches("^(\(day)) (.+) (dazu |Ab -)([0-9,.]+) €$")
    guard document.matches("^\(day) (?!\(day) ).+$").count == rows.count else {
        throw PortfolioIOError.invalid("Der Auszug enthält eine unbekannte Buchungszeile.")
    }
    var credits = Decimal.zero
    var debits = Decimal.zero
    for group in ["INTEREST", "DEPOSIT", "REMOVAL"] {
        for row in rows {
            let type = row[3].hasPrefix("Ab") ? "REMOVAL" : (row[2] == "Zinsen" ? "INTEREST" : "DEPOSIT")
            guard type == group else { continue }
            let parts = row[1].split(separator: "-")
            let date = try importDate("\(parts[2])-\(parts[1])-\(parts[0])")
            let amount = try statementAmount(row[4])
            if type == "REMOVAL" { debits += decimalValue(amount) } else { credits += decimalValue(amount) }
            try appendImportTransaction(&result, context, type: type, date: date, amount: amount,
                                        currency: "EUR", note: type == "INTEREST" ? nil : row[2])
        }
    }
    let statedCredits = try document.single(#"^Dazu gesamt ([0-9,.]+) €$"#, label: "Zugangssumme")[1]
    let statedDebits = try document.single(#"^Ab gesamt -?([0-9,.]+) €$"#, label: "Abgangssumme")[1]
    guard try decimalValue(importNumber(statedCredits, locale: "de", precision: 2)) == credits,
          try decimalValue(importNumber(statedDebits, locale: "de", precision: 2)) == debits else {
        throw PortfolioIOError.invalid("Zugänge oder Abgänge stimmen nicht mit dem Auszug überein.")
    }
}

private func parseMeDirectOrder(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Status REF\. ISIN Naam Hoeveelheid Koers Bedrag$"#, label: "Handelstabelle")
    let row = try document.single(
        #"^(Koop|Verkoop) (\S+) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+) ([0-9.]+) € [0-9.,]+ € ([0-9.,]+)\n(\S.*)$"#,
        label: "Handelsposition")
    let time = try document.single(#"^(\d{2})-(\d{2})-(\d{4}) - (\d{2}:\d{2}:\d{2})[.0-9]* \(UTC\) .+$"#, label: "Ausführung")
    let total = try document.single(#"^Totaal € ([0-9.,]+)$"#, label: "Nettobetrag")[1]
    let gross = try document.single(#"^Bedrag € ([0-9.,]+)$"#, label: "Kurswert")[1]
    let money = try statementAmount(total)
    let printedGross = try statementAmount(row[6])
    guard try statementAmount(gross) == printedGross else {
        throw PortfolioIOError.invalid("Die gedruckten Kurswerte widersprechen sich.")
    }
    let commission = try document.single(#"^MeDirect Commissie € ([0-9.,]+)$"#, label: "Provision")[1]
    let exchangeCosts = try document.optional(#"^Wisselkosten en belastingen € ([0-9.,]+)$"#, label: "Weitere Kosten")
    let units = try [Optional(commission), exchangeCosts].compactMap { $0 }.map { value in
        TransactionUnit(type: "FEE", amount: try importNumber(value, locale: "de", precision: 2), currency: "EUR")
    }
    let fees = units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let isBuy = row[1] == "Koop"
    guard decimalValue(printedGross) + (isBuy ? fees : -fees) == decimalValue(money) else {
        throw PortfolioIOError.invalid("Nettobetrag stimmt nicht mit Kurswert und Kosten überein.")
    }
    let security = try importSecurity(&result, context, name: row[4] + " " + row[7], isin: row[3], currency: "EUR")
    guard security.currency == "EUR" else { throw PortfolioIOError.invalid("Abweichende Wertpapierwährung.") }
    try appendImportTransaction(
        &result, context, type: isBuy ? "BUY" : "SELL", date: importDate("\(time[3])-\(time[2])-\(time[1])T\(time[4])"),
        amount: money, currency: "EUR", shares: importNumber(row[5], locale: "en"),
        securityID: security.id, units: units, note: "Ref.-Nr.: " + row[2])
}

private func parseNordLBDividend(
    _ document: StatementPDFText, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try document.single(#"^Dividendengutschrift$"#, label: "Dividendengutschrift")
    let securityLine = try document.single(
        #"^Stück ([0-9,.]+) (.+) ([A-Z]{2}[A-Z0-9]{9}[0-9]) \(([A-Z0-9]{6})\)\n(\S.*)$"#,
        label: "Wertpapierposition")
    let currency = try document.single(
        #"^Zahlbarkeitstag \d{2}\.\d{2}\.\d{4} Dividende pro Stück [0-9,.]+ (EUR|CHF)$"#,
        label: "Wertpapierwährung")[1]
    let exDate = try document.single(#"^Ex-Tag (\d{2}\.\d{2}\.\d{4})$"#, label: "Ex-Tag")[1]
    let booking = try document.single(#"^Den Betrag buchen wir mit Wertstellung (\d{2}\.\d{2}\.\d{4}).*$"#, label: "Wertstellung")[1]
    let amount = try statementAmount(document.single(#"^Ausmachender Betrag ([0-9,.]+)\+ EUR$"#, label: "Nettobetrag")[1])
    let references = document.matches(#"^Abrechnungsnr\. (\d+)$"#)
    guard let reference = references.first else { throw PortfolioIOError.invalid("Abrechnungsnummer fehlt.") }
    var units: [TransactionUnit] = []
    let gross: String
    if currency == "CHF" {
        let printed = try document.single(#"^Dividendengutschrift ([0-9,.]+) CHF ([0-9,.]+)\+ EUR$"#, label: "Fremdwährungsbrutto")
        let rate = try document.single(#"^Devisenkurs EUR / CHF ([0-9,.]+)$"#, label: "Devisenkurs")[1]
        let exchange = try FinTechFX(rate)
        gross = try statementAmount(printed[2])
        let foreign = try statementAmount(printed[1])
        guard rounded(decimalValue(gross) * exchange.quoted) == decimalValue(foreign) else {
            throw PortfolioIOError.invalid("Die Bruttobeträge stimmen nicht mit dem Devisenkurs überein.")
        }
        units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: "EUR",
                                     forexAmount: foreign, forexCurrency: "CHF", exchangeRate: exchange.inverse))
    } else {
        gross = try statementAmount(document.single(#"^Dividendengutschrift ([0-9,.]+)\+ EUR$"#, label: "Bruttobetrag")[1])
        guard document.matches(#"^Devisenkurs .+$"#).isEmpty else {
            throw PortfolioIOError.invalid("Ein Devisenkurs widerspricht der EUR-Dividende.")
        }
    }
    let taxes = document.matches(#"^Einbehaltene Quellensteuer .+ ([0-9,.]+)- EUR$"#)
    guard taxes.count <= 1, document.matches(#"^Einbehaltene Quellensteuer .+$"#).count == taxes.count else {
        throw PortfolioIOError.invalid("Quellensteuer ist mehrdeutig oder in Fremdwährung.")
    }
    let tax = try taxes.first.map { try statementAmount($0[1]) }
    if let tax { units.append(TransactionUnit(type: "TAX", amount: tax, currency: "EUR")) }
    guard decimalValue(gross) - (tax.map(decimalValue) ?? 0) == decimalValue(amount) else {
        throw PortfolioIOError.invalid("Netto stimmt nicht mit Brutto und Quellensteuer überein.")
    }
    let security = try importSecurity(&result, context, name: securityLine[2] + " " + securityLine[5],
                                      isin: securityLine[3], wkn: securityLine[4], currency: currency)
    guard security.currency == currency else { throw PortfolioIOError.invalid("Abweichende Wertpapierwährung.") }
    try appendImportTransaction(
        &result, context, type: "DIVIDENDS", date: importDate(booking), amount: amount, currency: "EUR",
        shares: importNumber(securityLine[1], locale: "de"), securityID: security.id,
        units: units, note: "Abrechnungsnr. " + reference[1])
    result.transactions[result.transactions.count - 1].exDate = try importDate(exDate)
}
