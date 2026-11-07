import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PEA cash statements and TTF tax documents from Arkéa Direct Bank.
import Foundation
import PortfolioCore

func parseArkeaTax(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let titlePattern = "^. +(.+) \\((\(arkeaISIN))\\)$"
    let lines = text.components(separatedBy: "\n")
    let starts = lines.indices.filter { regexFirst(lines[$0], titlePattern) != nil }
    guard !starts.isEmpty, starts.count == arkeaMatches(text, "^\(arkeaNumericDay) Taxe Transaction Financière$").count else {
        throw arkeaInvalid("Steuerpositionen und Buchungstage passen nicht zusammen.")
    }
    var bases: [String: String] = [:]
    for (index, start) in starts.enumerated() {
        try Task.checkCancellation()
        let end = index + 1 < starts.count ? starts[index + 1] : lines.endIndex
        let block = lines[start..<end].joined(separator: "\n")
        let title = try arkeaOne(block, titlePattern, "Wertpapier")
        let date = try arkeaOne(block, "^(\(arkeaNumericDay)) Taxe Transaction Financière$", "Steuerdatum")[1]
        let shares = try arkeaOne(
            block, "^Quantité compensée soumise à la TTF : (\(arkeaShares))$", "Steuerstückzahl")[1]
        let base = try arkeaOne(
            block, "^Montant global soumis à la TTF : (\(arkeaMoney)) €$", "TTF-Bemessungsgrundlage")[1]
        let rate = try arkeaOne(block, "^Taux de TTF : (\(arkeaMoney)) %$", "TTF-Satz")[1]
        let tax = try arkeaOne(
            block, "^Taux de TTF : .+ %\\n(?:Montant de la TTF: *)?(\(arkeaMoney))$",
            "TTF-Betrag")[1]
        let taxBase = try arkeaDecimal(base)
        let amount = try arkeaDecimal(tax)
        let percent = try arkeaDecimal(rate)
        guard taxBase > 0, amount > 0, percent > 0, percent < 100, rounded(taxBase * percent / 100) == amount else {
            throw arkeaInvalid("TTF-Bemessungsgrundlage, Steuersatz und Betrag widersprechen einander.")
        }
        let note = try arkeaOptional(block, "^\(arkeaNumericDay) (Référence .+)$", "Steuerreferenz")?[1]
        let security = try arkeaSecurity(title, context: context, result: &result)
        try appendImportTransaction(
            &result, context, type: "TAXES", date: arkeaDate(date), amount: decimalString(amount), currency: "EUR",
            shares: arkeaPositiveShares(shares), securityID: security.id, note: note)
        if let id = result.transactions.last?.id {
            bases[id] = decimalString(taxBase)
        }
    }
    result.arkeaTaxBases = bases
}

func parseArkeaCash(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    let columns = arkeaMatches(text, #"^Date Libellé Débit € Crédit €$"#)
    let tableCount = arkeaMatches(text, #"^Date Libellé "#).count
    guard !columns.isEmpty, columns.count == tableCount else {
        throw arkeaInvalid("Kontoauszug hat keine eindeutigen EUR-Buchungsspalten.")
    }
    let opening = try arkeaOne(
        text, "^Ancien solde au 01/01/([0-9]{4}) (0|\(arkeaMoney))$", "Anfangssaldo")
    let closing = try arkeaOne(
        text, "^Nouveau Solde au 31/12/([0-9]{4}) (0|\(arkeaMoney))$", "Schlusssaldo")
    let totals = try arkeaOne(
        text, "^Total des mouvements (\(arkeaMoney)) (\(arkeaMoney))$", "Auszugssummen")
    guard opening[1] == closing[1] else { throw arkeaInvalid("Kontoauszug hat keine eindeutige Jahresperiode.") }
    let rowPattern = "^([0-9]{2}/[0-9]{2}) (.+?) (\(arkeaMoney))$"
    let rows = arkeaMatches(text, rowPattern)
    guard !rows.isEmpty, rows.count == arkeaMatches(text, #"^[0-9]{2}/[0-9]{2} "#).count else {
        throw arkeaInvalid("Kontoauszug enthält unvollständige Buchungszeilen.")
    }
    var credited: Decimal = 0
    var debited: Decimal = 0
    var omitted = 0
    for row in rows {
        try Task.checkCancellation()
        let amount = try arkeaDecimal(row[3])
        let date = try arkeaDate(row[1] + "/" + closing[1])
        let label = row[2]
        switch label {
        case "VERSEMENT", "REGULARISATION":
            credited += amount
            try appendImportTransaction(
                &result, context, type: "DEPOSIT", date: date, amount: decimalString(amount), currency: "EUR",
                note: label)
        default:
            guard let kind = label.split(separator: " ").first else {
                throw arkeaInvalid("Buchungszeile enthält keinen Buchungstext.")
            }
            switch kind {
            case "ACHAT", "TAXE", "DIV-ACTION": debited += amount
            case "VENTE", "DIVIDENDE", "PAI": credited += amount
            default: throw arkeaInvalid("Kontoauszug enthält eine nicht eindeutig zuzuordnende Bewegung.")
            }
            omitted += 1
        }
    }
    guard try arkeaDecimal(totals[1]) == debited, try arkeaDecimal(totals[2]) == credited else {
        throw arkeaInvalid("Buchungszeilen stimmen nicht mit den Soll- und Habensummen überein.")
    }
    guard !result.transactions.isEmpty else { throw arkeaInvalid("Kontoauszug enthält keine Einzahlungen.") }
    let expectedBalance = try arkeaDecimal(opening[2]) + credited - debited
    if try expectedBalance != arkeaDecimal(closing[2]) {
        result.warnings.append("Arkéa Direct Bank: Buchungszeilen und ausgewiesener Endsaldo weichen ab.")
    }
    if omitted > 0 {
        result.warnings.append("Arkéa Direct Bank: \(omitted) Wertpapier- und Steuerzeilen benötigen ihre jeweilige Einzelabrechnung.")
    }
    let accounts = Set(arkeaMatches(text, #"^NUMÉRO DE COMPTE : (.+)$"#).map { $0[1] })
    if accounts.count > 1 {
        result.warnings.append("Arkéa Direct Bank: Der Auszug nennt mehrere Kontokennungen. Bitte das Zielkonto prüfen.")
    }
}
