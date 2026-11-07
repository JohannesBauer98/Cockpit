import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Payments and account statements based on SwissquotePDFExtractor in Portfolio Performance 0.90.0.
import Foundation

func swissquotePayment(_ lines: [String], heading: String) throws -> SwissquoteBooking {
    let date = try swissquoteRequired(lines, "^Valutadatum (" + swissquoteDay + ")$", label: "Valutadatum")
    let type = heading.hasPrefix("Depotgebühren") ? "FEES" : (heading.contains(" - Belastung") ? "REMOVAL" : "DEPOSIT")
    let settlement = try swissquoteRequired(lines, "^(?:Total|Betrag belastet) " + swissquoteMoney + "$",
        label: "Zahlbetrag")
    var note = try swissquoteNote(heading)
    if type == "FEES" { note += " | Depotgebühren" }
    return SwissquoteBooking(type: type, date: try importDate(date[1]), currency: settlement[1],
        amount: try swissquoteValue(settlement[2]), note: note)
}

func swissquoteInterest(_ lines: [String]) throws -> [SwissquoteBooking] {
    let positions = lines.indices.filter { lines[$0].hasPrefix("IBAN : ") }
    guard !positions.isEmpty else { throw swissquoteError("Zinsabschnitt ohne Kontoangabe.") }
    return try positions.enumerated().map { offset, start in
        let end = offset + 1 < positions.count ? positions[offset + 1] : lines.count
        let section = Array(lines[start..<end])
        let header = try swissquoteRequired(section, "^IBAN : .+ - Währung : ([A-Z]{3})$", label: "Zinskontowährung")
        let currency = header[1]
        guard section.contains("Datum Habenzins Sollzins Zu Ihren Verrechnungs- Total " + currency) else {
            throw swissquoteError("Die Zinsabrechnung enthält abweichende Währungsspalten. Die Gesamtbeträge können nicht eindeutig übernommen werden.")
        }
        let columns = " (" + swissquoteNumber + ")" + String(repeating: " " + swissquoteNumber, count: 3) +
            " (" + swissquoteNumber + ")$"
        let booking = try swissquoteRequired(section, "^(" + swissquoteDay + ")" + columns, label: "Zinsbuchungszeile")
        let total = try swissquoteRequired(section, "^Total" + columns, label: "Zinsbetrag")
        let period = try swissquoteRequired(section, "^Zinsabrechnung vom (" + swissquoteDay + ") bis zum (" +
            swissquoteDay + ")$", label: "Zinszeitraum")
        let interest = try swissquoteValue(total[2])
        guard try swissquoteValue(booking[3]) == interest, try swissquoteValue(booking[2]) == interest,
              try swissquoteValue(total[1]) == interest else {
            throw swissquoteError("Zinsbeträge stimmen nicht überein.")
        }
        return SwissquoteBooking(type: "INTEREST", date: try importDate(booking[1]), currency: currency, amount: interest,
            note: "Zinsabrechnung " + period[1] + " - " + period[2])
    }
}

func swissquoteStatement(_ lines: [String]) throws -> (bookings: [SwissquoteBooking], summaryRows: Int) {
    let german = lines.contains { $0.hasPrefix("KONTOAUSZUG in ") }
    if german && lines.contains(where: { $0.hasPrefix("Transaction statement in ") }) {
        throw swissquoteError("Mehrere Kontoauszugslayouts sind nicht eindeutig getrennt.")
    }
    var currency: String?
    var fees: [SwissquoteBooking] = []
    var interest: [SwissquoteBooking] = []
    var incoming: [SwissquoteBooking] = []
    var summaryRows = 0
    for line in lines {
        try Task.checkCancellation()
        let header = german ? "^KONTOAUSZUG in ([A-Z]{3})$" : "^Transaction statement in ([A-Z]{3})(?: |$)"
        if let section = regexFirst(line, header) {
            currency = section[1]
            continue
        }
        guard regexFirst(line, "^" + swissquoteDay + " ") != nil else { continue }
        if german {
            let pattern = "^" + swissquoteDay + " (Depotgebühren|Sollzinsen) (" + swissquoteNumber + ") (" +
                swissquoteDay + ") -?" + swissquoteNumber + "$"
            if let row = regexFirst(line, pattern), let currency {
                let fee = row[1] == "Depotgebühren"
                let amount = try swissquoteValue(row[2])
                if amount == 0 { continue }
                let booking = SwissquoteBooking(type: fee ? "FEES" : "INTEREST_CHARGE", date: try importDate(row[3]),
                    currency: currency, amount: amount, note: row[1])
                if fee { fees.append(booking) } else { interest.append(booking) }
            } else if regexFirst(line, "^" + swissquoteDay + " (?:Kauf - |Verkauf - |Dividende - |Währungsumtausch |Transfer )") != nil {
                summaryRows += 1
            } else {
                throw swissquoteError("Der Kontoauszug enthält eine noch nicht belegte Umsatzzeile.")
            }
        } else {
            let pattern = "^" + swissquoteDay + " [0-9]+ Incoming payment \\+(" + swissquoteNumber + ") ([A-Z]{3}) (" +
                swissquoteDay + ") -?" + swissquoteNumber + " ([A-Z]{3})$"
            if let row = regexFirst(line, pattern), row[2] == currency, row[4] == row[2] {
                incoming.append(SwissquoteBooking(type: "DEPOSIT", date: try importDate(row[3]), currency: row[2],
                    amount: try swissquoteValue(row[1])))
            } else if regexFirst(line, "^" + swissquoteDay + " [0-9]+ (?:Manual Forex Transfer |Buy - |Sell - )") != nil {
                summaryRows += 1
            } else {
                throw swissquoteError("Der englische Kontoauszug enthält eine noch nicht belegte Umsatzzeile.")
            }
        }
    }
    return (fees + interest + incoming, summaryRows)
}
