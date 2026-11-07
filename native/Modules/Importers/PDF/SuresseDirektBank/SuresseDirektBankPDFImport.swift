import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Statement structure based on SuresseDirektBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let suresseSection = #"^Auszug ([0-9]+) (?:/([0-9]+)|Anlage ([0-9]+))$"#
private let suresseFullDay = #"[0-9]{2}-[0-9]{2}-[0-9]{4}"#
private let suresseTableRow = #"^[0-9]+ ([0-9]{2}-[0-9]{2}) [0-9]{2}-[0-9]{2} (.+?) (-?[0-9.,]+) EUR$"#

private struct SuresseAnnexKey: Hashable {
    let statement: String
    let annex: String
}

private struct SuressePostedInterest {
    let date: String
    let account: String
    let amount: Decimal
}

private struct SuresseInterestAnnex {
    let account: String
    let date: String
    let note: String
    let amount: Decimal
}

private func suresseLines(_ raw: String) -> [String] {
    raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

func isSuresseDirektBankDocument(_ raw: String) -> Bool {
    guard raw.contains("suressedirektbank.de"), raw.contains("Voriger Saldo") else { return false }
    let lines = suresseLines(raw)
    return lines.contains("Kontakt : info@suressedirektbank.de")
        && lines.contains { regexFirst($0, #"^Auszug [0-9]+ /[0-9]+$"#) != nil }
}

func parseSuresseDirektBankPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "Suresse Direkt Bank")
    do {
        let lines = suresseLines(raw)
        guard lines.contains("Kontakt : info@suressedirektbank.de") else {
            throw suresseInvalid("Absender fehlt.")
        }
        let sections = lines.indices.compactMap { index in
            regexFirst(lines[index], suresseSection).map { (index: index, fields: $0) }
        }
        var priorBalance: Decimal?
        var account: String?
        var year: String?
        var statementIds: Set<String> = []
        var interestPostings: [SuresseAnnexKey: SuressePostedInterest] = [:]
        var annexes: [(SuresseAnnexKey, SuresseInterestAnnex)] = []
        for (offset, section) in sections.enumerated() {
            try Task.checkCancellation()
            let end = offset + 1 < sections.count ? sections[offset + 1].index : lines.count
            let block = Array(lines[(section.index + 1)..<end])
            let number = section.fields[1]
            if !section.fields[3].isEmpty {
                annexes.append((
                    SuresseAnnexKey(statement: number, annex: section.fields[3]), try suresseAnnex(block)))
                continue
            }
            guard section.fields[2] == "1", statementIds.insert(number).inserted else {
                throw suresseInvalid("Auszugsteil ist mehrfach vorhanden oder umfasst ein unbekanntes Seitenformat.")
            }
            let opening = try suresseOne(
                block, #"^IBAN ([A-Z0-9 ]+) EUR Voriger Saldo : ?(?:(-?[0-9.,]+) EUR)?$"#, "Anfangssaldo")
            let closing = try suresseOne(
                block, "^Neuer Saldo am (\(suresseFullDay)) : (-?[0-9.,]+) EUR$", "Endsaldo")
            let initial = try opening[2].isEmpty ? Decimal.zero : suresseAmount(opening[2])
            let closingDate = try suresseDate(closing[1])
            let statementAccount = opening[1].replacingOccurrences(of: " ", with: "")
            let statementYear = String(closing[1].suffix(4))
            guard (opening[2].isEmpty ? priorBalance == nil && number == "1" : true),
                priorBalance.map({ $0 == initial }) ?? true,
                account.map({ $0 == statementAccount }) ?? true,
                year.map({ $0 == statementYear }) ?? true
            else { throw suresseInvalid("Konten, Auszugsjahre oder aufeinanderfolgende Salden widersprechen sich.") }
            account = statementAccount
            year = statementYear
            var balance = initial
            let positions = block.indices.filter { regexFirst(block[$0], #"^[0-9]+ [0-9]"#) != nil }
            guard let openIndex = block.firstIndex(where: { $0.hasPrefix("IBAN ") && $0.contains(" Voriger Saldo :") }),
                let closeIndex = block.firstIndex(where: { $0.hasPrefix("Neuer Saldo am ") }),
                !positions.isEmpty, positions.allSatisfy({ openIndex < $0 && $0 < closeIndex })
            else { throw suresseInvalid("Buchungszeilen liegen außerhalb der Saldogrenzen.") }
            for (rowIndex, position) in positions.enumerated() {
                guard let row = regexFirst(block[position], suresseTableRow) else {
                    throw suresseInvalid("Unbekannte oder nicht in EUR ausgestellte Buchungszeile.")
                }
                let date = try suresseDate(row[1] + "-" + statementYear)
                let amount = try suresseAmount(row[3])
                guard date <= closingDate, amount != 0 else {
                    throw suresseInvalid("Buchungsdatum oder Betrag ist ungültig.")
                }
                balance += amount
                if let interest = regexFirst(row[2], #"^Habenzinsen => ([0-9]+)$"#) {
                    let key = SuresseAnnexKey(statement: number, annex: interest[1])
                    guard amount > 0, interestPostings[key] == nil else {
                        throw suresseInvalid("Zinsabschluss ist mehrfach vorhanden oder nicht positiv.")
                    }
                    interestPostings[key] = SuressePostedInterest(date: date, account: statementAccount, amount: amount)
                    continue
                }
                let label = row[2].replacingOccurrences(of: "U¨", with: "Ü")
                let incoming = label == "Überweisung zu Ihren Gunsten" || label == "Uberweisung zu Ihren Gunsten"
                let outgoing = label == "Ihre Überweisung" || label == "Ihre Uberweisung"
                guard (incoming && amount > 0) || (outgoing && amount < 0) else {
                    throw suresseInvalid("Überweisungsart und Vorzeichen passen nicht zusammen.")
                }
                let next = rowIndex + 1 < positions.count ? positions[rowIndex + 1] : closeIndex
                let note = try suresseOne(Array(block[(position + 1)..<next]), #"^(Referenz : \S.*)$"#, "Überweisungsreferenz")[1]
                try appendImportTransaction(
                    &result, context, type: incoming ? "DEPOSIT" : "REMOVAL", date: date,
                    amount: decimalString(abs(amount)), currency: "EUR", note: note)
            }
            let final = try suresseAmount(closing[2])
            guard balance == final else { throw suresseInvalid("Buchungen stimmen nicht mit dem Endsaldo überein.") }
            priorBalance = final
        }
        for (key, annex) in annexes {
            guard let posted = interestPostings.removeValue(forKey: key), posted.account == annex.account,
                posted.amount == annex.amount, posted.date <= annex.date,
                posted.date.prefix(7) == annex.date.prefix(7)
            else { throw suresseInvalid("Zinsabschluss stimmt nicht eindeutig mit der Buchungszeile überein.") }
            try appendImportTransaction(
                &result, context, type: "INTEREST", date: annex.date,
                amount: decimalString(annex.amount), currency: "EUR", note: annex.note)
        }
        guard interestPostings.isEmpty, !result.transactions.isEmpty else {
            throw suresseInvalid("Für die Zinsbuchung fehlt ein eindeutiger Zinsabschluss.")
        }
    } catch {
        result.transactions.removeAll()
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func suresseAnnex(_ block: [String]) throws -> SuresseInterestAnnex {
    _ = try suresseOne(block, #"^Z I N S A B S C H L U S S$"#, "Zinsabschlusstitel")
    let account = try suresseOne(block, #"^Abschlusskonto : ([A-Z0-9 ]+)$"#, "Abschlusskonto")[1]
    let interval = try suresseOne(
        block, "^Periode von: (\(suresseFullDay)) bis (\(suresseFullDay))(?: Referenz: .+)?$", "Zinszeitraum")
    let gross = try suresseOne(block, #"^Habenzinsen ([0-9.,]+) EUR$"#, "Bruttozins")
    let taxes = try suresseOne(block, #"^Summe verschiedene Steuern (-?[0-9.,]+) EUR$"#, "Steuersumme")
    let net = try suresseOne(block, #"^Zu erhalten Nettozinsbetrag : ([0-9.,]+) EUR$"#, "Nettozins")
    guard try suresseAmount(taxes[1]) == 0 else {
        throw suresseInvalid("Einbehaltene Zinssteuer benötigt einen belegten Nettoabgleich.")
    }
    let amount = try suresseAmount(net[1])
    let date = try suresseDate(interval[2])
    guard amount > 0, try suresseAmount(gross[1]) == amount, try suresseDate(interval[1]) <= date else {
        throw suresseInvalid("Zinsbetrag oder Zinszeitraum ist widersprüchlich.")
    }
    return SuresseInterestAnnex(
        account: account.replacingOccurrences(of: " ", with: ""), date: date,
        note: interval[1] + " bis " + interval[2], amount: amount)
}

private func suresseOne(_ lines: [String], _ pattern: String, _ label: String) throws -> [String] {
    let matches = lines.compactMap { regexFirst($0, pattern) }
    guard matches.count == 1 else { throw suresseInvalid("\(label) fehlt oder ist mehrdeutig.") }
    return matches[0]
}

private func suresseDate(_ raw: String) throws -> String {
    try importDate(raw.replacingOccurrences(of: "-", with: "."))
}

private func suresseAmount(_ raw: String) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: 2))
}

private func suresseInvalid(_ reason: String) -> PortfolioIOError {
    .invalid("Suresse Direkt Bank: " + reason)
}
