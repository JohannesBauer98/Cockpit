import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Account statements based on DADATBankenhausPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private enum DADATStatementKind: Int, CaseIterable {
    case trade, dividend, tax, fee, cash, transfer, refund
}

private struct DADATStatementRow {
    let day: String
    let text: String
    let amount: Decimal
    let debit: Bool
    let details: [String]
}

func parseDADATStatement(_ lines: [String], context: ImportContext, preview: inout ImportPreview) throws {
    let opening = try dadatRequired(lines, "^Alter Saldo per (" + dadatDay + ") .+$", label: "Alter Saldo")
    let year = String(opening[1].suffix(4))
    let openingDate = try dadatDate(opening[1])
    guard let balanceIndex = lines.firstIndex(where: {
        $0 == "Neuer Saldo zu Ihren Gunsten" || $0 == "Neuer Saldo zu Ihren Lasten"
    }), balanceIndex + 1 < lines.count,
          let balance = regexFirst(lines[balanceIndex + 1], "(?:^| )([A-Z]{3}) " + dadatNumber + "-?$"),
          let table = lines.firstIndex(of: "Datum Buchungstext Wert Betrag"),
          let tableEnd = lines.indices.dropFirst(table + 1).first(where: {
              lines[$0].hasPrefix("Neuer Saldo zu Ihren ")
          }) else {
        throw dadatError("Währung oder Buchungstabelle des Kontoauszugs fehlt.")
    }
    let currency = balance[1]
    let statementEnd = try dadatOptional(lines, "^(?:BH Schelhammer & Schattera AG|Schelhammer Capital Bank AG) vom (" +
        dadatDay + ")$", label: "Auszugsdatum").map { try dadatDate($0[1]) }
    let rowPattern = "^(" + dadatShortDay + ") (.+?) " + dadatShortDay + " (" + dadatNumber + ")(-?)$"
    let footerEnd = lines.indices.dropFirst(tableEnd + 1).first { lines[$0].contains("Doknr.:") } ?? lines.count
    guard !lines[(tableEnd + 1)..<footerEnd].contains(where: { regexFirst($0, rowPattern) != nil }) else {
        throw dadatError("Der Auszug enthält eine Buchung nach dem Endsaldo.")
    }
    let offsets = lines[(table + 1)..<tableEnd].indices.filter {
        regexFirst(lines[$0], "^" + dadatShortDay + " ") != nil
    }
    var booked: [DADATStatementKind: [DADATBooking]] = [:]
    for (position, offset) in offsets.enumerated() {
        try Task.checkCancellation()
        guard let row = regexFirst(lines[offset], rowPattern) else {
            throw dadatError("Der Kontoauszug enthält eine unvollständige Buchungszeile.")
        }
        let end = position + 1 < offsets.count ? offsets[position + 1] : tableEnd
        let booking = DADATStatementRow(day: row[1], text: row[2], amount: try dadatValue(row[3]), debit: row[4] == "-",
            details: Array(lines[(offset + 1)..<end]))
        if let parsed = try dadatStatementBooking(booking, year: year, openingDate: openingDate, statementEnd: statementEnd, currency: currency,
            context: context, preview: &preview) {
            booked[parsed.kind, default: []].append(parsed.booking)
        }
    }
    for kind in DADATStatementKind.allCases {
        for booking in booked[kind] ?? [] {
            if kind == .transfer {
                try dadatTransfer(booking, context: context, preview: &preview)
            } else {
                try booking.append(to: &preview, context: context)
            }
        }
    }
}

private func dadatStatementBooking(
    _ row: DADATStatementRow, year: String, openingDate: String, statementEnd: String?, currency: String,
    context: ImportContext, preview: inout ImportPreview
) throws -> (kind: DADATStatementKind, booking: DADATBooking)? {
    if row.amount == 0 {
        let notices = ["Einlagen auf diesem Konto", "Die DADAT Bank erhöht", "Wir weisen darauf hin",
            "Sollzins ab ", "Information gemäß"]
        guard notices.contains(where: { row.text.hasPrefix($0) }) else {
            throw dadatError("Nullbetrag kann keiner belegten Hinweiszeile zugeordnet werden.")
        }
        return nil
    }
    let date = try dadatDate(row.day + "." + year)
    let securities = #"^(Kauf(?: aus Dauerauftrag)?|Verkauf|Ertrag|Steuern ausschüttungsgl\. Erträge|Steuerdividende|KESt-Verlustausgleich)"# +
        "(?: " + dadatNumber + " %)? Depot [0-9]+/([0-9]{4})[0-9]+-[0-9]+$"
    if let order = regexFirst(row.text, securities) {
        return try dadatStatementSecurity(row, kind: order[1], orderYear: order[2], date: date, currency: currency,
            context: context, preview: &preview)
    }
    if row.text == "Abschluss" {
        guard row.debit, !row.details.contains(where: { $0.hasPrefix("Sollzinsen") }) else {
            throw dadatError("Sollzinsen sind im Beleg eine Belastung und im Original als Gutschrift eingeordnet.")
        }
        let detail = try dadatRequired(row.details, "^(Kontoführungsgebühr|Spesen) (" + dadatNumber + ")-$",
            label: "Abschlussgebühr")
        guard try dadatValue(detail[2]) == row.amount else { throw dadatError("Abschluss und Gebühr stimmen nicht überein.") }
        return (.fee, DADATBooking(type: "FEES", date: date, currency: currency, amount: row.amount, note: detail[1]))
    }
    if let fee = regexFirst(row.text, "^(Depotgebührenabrechnung per " + dadatDay + ") ([0-9]{4})[0-9]+ [0-9]+$") {
        guard row.debit else { throw dadatError("Depotgebühr ist als Gutschrift ausgewiesen.") }
        return (.fee, DADATBooking(type: "FEES", date: try dadatDate(row.day + "." + fee[2]), currency: currency,
            amount: row.amount, note: fee[1]))
    }
    if row.text.hasPrefix("UMBUCHUNG ") {
        guard let anchor = regexFirst(row.text, #"\bAM ([0-9]{4})-[0-9]{2}-[0-9]{2}$"#),
              anchor[1] == year, statementEnd.map({ date <= $0 }) ?? true else {
            throw dadatError("Das Originaljahr der Umbuchung widerspricht dem ausgewiesenen Auftragsdatum.")
        }
        return (.transfer, DADATBooking(type: row.debit ? "TRANSFER_OUT" : "TRANSFER_IN", date: date,
            currency: currency, amount: row.amount))
    }
    let cashNote = row.text.hasPrefix("IBAN:") && row.debit ? row.details.first : nil
    if cashNote != nil || (row.text == "Werbebonus" && !row.debit) || row.details.contains(where: {
        $0.hasPrefix("IBAN: ") || $0 == "Transfer"
    }) {
        guard openingDate <= date, statementEnd.map({ date <= $0 }) ?? true else {
            throw dadatError("Buchungstag der Kontobewegung liegt außerhalb des Auszugszeitraums.")
        }
        return (.cash, DADATBooking(type: row.debit ? "REMOVAL" : "DEPOSIT", date: date, currency: currency,
            amount: row.amount, note: cashNote ?? row.text))
    }
    throw dadatError("Der Kontoauszug enthält eine noch nicht belegte Buchungsart.")
}

private func dadatStatementSecurity(
    _ row: DADATStatementRow, kind: String, orderYear: String, date: String, currency: String,
    context: ImportContext, preview: inout ImportPreview
) throws -> (kind: DADATStatementKind, booking: DADATBooking) {
    if kind == "KESt-Verlustausgleich" {
        let fund = try dadatRequired(row.details, "^ISIN (" + dadatISIN + ") (.+)$", label: "Wertpapier")
        let tax = try dadatRequired(row.details, "^(?:KEST|Kapitalertragsteuer) (" + dadatNumber + ") ([A-Z]{3})$",
            label: "Erstattungsbetrag")
        guard !row.debit, tax[2] == currency, try dadatValue(tax[1]) == row.amount else {
            throw dadatError("Steuererstattung widerspricht der Kontozeile.")
        }
        let security = try dadatSecurity(name: fund[2], isin: fund[1], listed: tax[2], settlement: currency,
            context: context, preview: &preview)
        return (.refund, DADATBooking(type: "TAX_REFUND", date: date, currency: currency, amount: row.amount,
            securityID: security.id, note: kind))
    }
    let trade = kind.hasPrefix("Kauf") || kind == "Verkauf"
    let buy = kind.hasPrefix("Kauf")
    let dividend = kind == "Ertrag"
    let fund = try dadatRequired(row.details, "^ISIN (" + dadatISIN + ") (.+?) (" + dadatNumber + ") ([A-Z]{3})$",
        label: "Wertpapier und Stückzahl")
    let amountLabel = trade ? "Kurswert" : (dividend ? "(?:Zinsertrag|Zinsen/Dividenden)" : "(?<!Auslands-)(?:KEST|Kapitalertragsteuer)")
    let titleMoney = try dadatRequired(row.details, "(?i)^.*\\b" + amountLabel + " -?(" + dadatNumber + ") ([A-Z]{3})$",
        label: "Wertpapierbetrag")
    let listed = titleMoney[2]
    let quantity = try dadatValue(fund[3], precision: 8)
    guard quantity > 0, fund[4] == "STK" || fund[4] == listed else {
        throw dadatError("Stückzahl oder Nominalwährung ist nicht eindeutig.")
    }
    let shares = decimalString(fund[4] == "STK" ? quantity : rounded(quantity / 100, scale: 8))
    let security = try dadatSecurity(name: fund[2], isin: fund[1], listed: listed, settlement: currency,
        context: context, preview: &preview)
    let fxRow = try dadatOptional(row.details, "(?i)\\bDevKurs (" + dadatNumber + ")/" + dadatDay + "(?: |$)",
        label: "Devisenkurs")
    let fx = try fxRow.map { try DADATExchange(quoted: $0[1], foreign: listed, local: currency) }
    if listed != currency && fx == nil { throw dadatError("Devisenkurs zur Wertpapierbuchung fehlt.") }
    let foreign = try dadatValue(titleMoney[1])
    if !trade && !dividend {
        guard row.debit else { throw dadatError("Ausschüttungsgleiche Steuer ist als Gutschrift ausgewiesen.") }
        let taxes = try dadatCharges(row.details, settlement: currency, securityCurrency: security.currency, fx: fx)
        guard dadatUnitTotal(taxes) == row.amount else {
            throw dadatError("Die Steuerzeilen stimmen nicht mit dem Kontoabgang überein.")
        }
        var units: [TransactionUnit] = []
        if security.currency != currency, let fx {
            units = [fx.unit("GROSS_VALUE", localAmount: row.amount, foreignAmount: rounded(row.amount * fx.quote))]
        }
        return (.tax, DADATBooking(type: "TAXES", date: try dadatDate(row.day + "." + orderYear), currency: currency,
            amount: row.amount, shares: shares, securityID: security.id, units: units))
    }

    guard row.debit == buy else { throw dadatError("Buchungsrichtung passt nicht zur Handels- oder Ertragsart.") }
    let localGross = fx.map { rounded(foreign * $0.rate) } ?? foreign
    let charges = try dadatCharges(row.details, settlement: currency, securityCurrency: security.currency, fx: fx)
    let accrued = try dadatOptional(row.details, "^Stückzinsen -(" + dadatNumber + ") ([A-Z]{3})(?: |$)",
        label: "Stückzinsen")
    let accruedAmount = try accrued.map { try dadatValue($0[1]) } ?? 0
    if let accrued {
        guard buy, accrued[2] == currency else { throw dadatError("Stückzinsen sind keiner belegten Kaufbuchung zugeordnet.") }
    }
    let totalCharges = dadatUnitTotal(charges) + accruedAmount
    guard localGross + (buy ? totalCharges : -totalCharges) == row.amount else {
        throw dadatError("Kurswert oder Brutto, Kosten und Kontozeile stimmen nicht überein.")
    }
    var units = charges
    if let fx, security.currency != currency {
        units.insert(fx.unit("GROSS_VALUE", localAmount: localGross, foreignAmount: foreign), at: 0)
    }
    return (trade ? .trade : .dividend, DADATBooking(type: trade ? (buy ? "BUY" : "SELL") : "DIVIDENDS",
        date: date, currency: currency, amount: row.amount, shares: shares, securityID: security.id,
        note: accrued.map { "Stückzinsen " + $0[1] + " " + $0[2] }, units: units))
}

private func dadatTransfer(_ booking: DADATBooking, context: ImportContext, preview: inout ImportPreview) throws {
    guard let other = context.pdfTransferAccount, !other.id.isEmpty, !context.accountId.isEmpty,
          other.id != context.accountId, other.currency == booking.currency,
          context.accountCurrency == nil || context.accountCurrency == booking.currency else {
        throw dadatError("Umbuchungen benötigen zwei verschiedene Konten in \(booking.currency).")
    }
    let outward = booking.type == "TRANSFER_OUT"
    let pair = UUID().uuidString.lowercased()
    let amount = decimalString(booking.amount)
    let outgoing = Transaction(id: UUID().uuidString.lowercased(), ownerType: "account",
        ownerId: outward ? context.accountId : other.id, type: "TRANSFER_OUT", date: booking.date, amount: amount,
        currency: booking.currency, shares: "0", crossEntryId: pair)
    let incoming = Transaction(id: UUID().uuidString.lowercased(), ownerType: "account",
        ownerId: outward ? other.id : context.accountId, type: "TRANSFER_IN", date: booking.date, amount: amount,
        currency: booking.currency, shares: "0", crossEntryId: pair)
    preview.transactions += [outgoing, incoming]
}
