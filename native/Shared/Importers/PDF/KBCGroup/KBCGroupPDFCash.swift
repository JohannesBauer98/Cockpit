import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on KBCGroupNVPDFExtractor in Portfolio Performance 0.90.0.
import Foundation

struct KBCCashBooking {
    let type: String
    let date: String
    let currency: String
    let amount: Decimal
    let note: String
}

func parseKBCCashStatement(_ lines: [String], declaredCurrency: String?) throws -> [KBCCashBooking] {
    let opening = try kbcField(lines, "^Rekeninguittreksel Nr [0-9]+ Vorig Saldo: (-?)(\(kbcMoney)) ([A-Z]{3})$", "Anfangssaldo")
    let closing = try kbcField(lines, "^Nieuw Saldo\\*? (-?)(\(kbcMoney)) ([A-Z]{3})$", "Endsaldo")
    let currency = opening.fields[3]
    guard opening.index < closing.index, currency == closing.fields[3],
        declaredCurrency == nil || currency == declaredCurrency
    else { throw kbcError("Saldo und Kontowährung sind widersprüchlich.") }
    var balance = try kbcCashAmount(opening.fields[1], opening.fields[2])
    var bookings: [KBCCashBooking] = []
    let row = "^(\(kbcDay)) (.+?) Valuta(?:datum)? *(\(kbcDay)) (-?)(\(kbcMoney)) ([A-Z]{3})$"
    for line in lines[(opening.index + 1)..<closing.index] {
        guard let fields = regexFirst(line, row) else {
            if regexFirst(line, "^\(kbcDay) |\(kbcMoney) [A-Z]{3}$") != nil {
                throw kbcError("Eine datierte Umsatzzeile ist nicht eindeutig lesbar.")
            }
            continue
        }
        let date = try kbcDate(fields[1])
        _ = try kbcDate(fields[3])
        let signed = try kbcCashAmount(fields[4], fields[5])
        guard signed != 0, fields[6] == currency else { throw kbcError("Der Umsatz passt nicht zur Kontowährung.") }
        balance += signed
        let note = fields[2]
        let type: String
        switch note {
        case "Provisionering rekening klant": type = "DEPOSIT"
        case "Overschrijving naar klant": type = "REMOVAL"
        case "Bewaarloon": type = "FEES"
        default:
            // The separate borderel books securities movements. Here, they contribute to the balance.
            let debit = note.hasPrefix("Aankoop ")
            let credit = note.hasPrefix("Verkoop ") || note.hasPrefix("Uitbetaling dividenden ")
            guard (debit && signed < 0) || (credit && signed > 0) else {
                throw kbcError("Ein Kontoumsatz ist keinem belegten Vorgang zugeordnet.")
            }
            continue
        }
        guard type == "DEPOSIT" ? signed > 0 : signed < 0 else {
            throw kbcError("Das Vorzeichen passt nicht zur Buchungsart.")
        }
        bookings.append(KBCCashBooking(type: type, date: date, currency: currency, amount: abs(signed), note: note))
    }
    guard try balance == kbcCashAmount(closing.fields[1], closing.fields[2]) else {
        throw kbcError("Die Auszugsumsätze stimmen nicht mit dem Endsaldo überein.")
    }
    return bookings
}

private func kbcCashAmount(_ sign: String, _ amount: String) throws -> Decimal {
    let value = try kbcDecimal(amount)
    return sign == "-" ? -value : value
}
