// SPDX-License-Identifier: EPL-1.0
// Layoutreferenz: LimeTradingCorpPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

private let limeSource = "Lime Trading Corp."
private let limeHeading = "Account Activity Details"
private let limeColumns = "Effective Description CUSIP Type of Activity Quantity Market Price Net Settlement"
private let limeNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let limeMoney = #"(?:\("# + limeNumber + #"\)|"# + limeNumber + ")"
private let limeAmount = "(" + limeNumber + ")"
private let limeCUSIP = #"([A-Z0-9]{9})"#
private let limeRowDate = #"^([A-Z][a-z]{2}) ([0-9]{1,2}) (.+)$"#
private let limePeriodPattern = #"(?:^| )STATEMENT PERIOD: ([A-Za-z]+) ([0-9]{1,2}) - ([0-9]{1,2}), ([0-9]{4})$"#
private let limeRefundStart = "Any Nra Withholding Adjustment"

private enum LimeActivity: CaseIterable {
    case trade, dividend, refund, delivery, fee, allocation, deposit, interest
}

private struct LimeBooking {
    let activity: LimeActivity
    let type: String
    let date: String
    let amount: Decimal
    var shares: Decimal = 0
    var cusip: String? = nil
    var name: String? = nil
    var tax: Decimal = 0
    var note: String? = nil
}

func isLimeTradingDocument(_ raw: String) -> Bool {
    raw.contains("Lime Trading Corp") && raw.contains("ACCOUNT STATEMENT")
}

func parseLimeTradingPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    do {
        let rows = try limeActivityRows(raw)
        let bookings = try limeBookings(rows.blocks, period: rows.period)
        var preview = ImportPreview(source: limeSource)
        for activity in LimeActivity.allCases {
            for booking in bookings where booking.activity == activity {
                try Task.checkCancellation()
                var securityID: String?
                if let cusip = booking.cusip, let name = booking.name {
                    securityID = try limeSecurity(cusip: cusip, name: name, context: context, preview: &preview)
                }
                let units = booking.tax > 0
                    ? [TransactionUnit(type: "TAX", amount: decimalString(booking.tax), currency: "USD")] : []
                try appendImportTransaction(&preview, context, type: booking.type, date: booking.date,
                    amount: decimalString(booking.amount), currency: "USD", shares: decimalString(booking.shares),
                    securityID: securityID, units: units, note: booking.note)
            }
        }
        return preview
    } catch {
        var preview = ImportPreview(source: limeSource)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func limeError(_ message: String) -> PortfolioIOError { .invalid("Lime Trading: " + message) }

private func limeValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

private func limeDate(month: String, day: String, year: String) throws -> String {
    let months = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
    guard let number = months.firstIndex(where: { $0 == month || $0.prefix(3) == month }), let day = Int(day) else {
        throw limeError("Ungültiges Buchungsdatum.")
    }
    return try importDate(String(format: "%@-%02d-%02d", year, number + 1, day))
}

private struct LimePeriod {
    let year: String
    let range: ClosedRange<String>

    func date(_ row: [String]) throws -> String {
        let date = try limeDate(month: row[1], day: row[2], year: year)
        guard range.contains(date) else { throw limeError("Eine Buchung liegt außerhalb des Auszugszeitraums.") }
        return date
    }
}

private func limeActivityRows(_ raw: String) throws -> (blocks: [[String]], period: LimePeriod) {
    guard isLimeTradingDocument(raw) else { throw limeError("Absender oder Belegtyp fehlt.") }
    let lines = raw.components(separatedBy: .newlines).map {
        $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    let starts = lines.indices.filter { lines[$0] == limeHeading }
    guard starts.count == 1, let start = starts.first, start >= 2, start + 4 < lines.count,
          regexFirst(lines[start - 2], #"^ACCOUNT NUMBER: [0-9]+$"#) != nil,
          let period = regexFirst(lines[start - 1], limePeriodPattern),
          lines.compactMap({ regexFirst($0, limePeriodPattern) }).allSatisfy({ $0.dropFirst() == period.dropFirst() }),
          lines[start + 1] == "Settlement", lines[start + 2] == limeColumns,
          lines.filter({ $0 == limeColumns }).count == 1, lines[start + 3] == "Date Amount",
          let end = lines.indices.dropFirst(start + 4).first(where: { regexFirst(lines[$0], #"^Page [0-9]+ of [0-9]+$"#) != nil }) else {
        throw limeError("Auszugszeitraum oder Transaktionstabelle ist nicht eindeutig.")
    }
    let first = try limeDate(month: period[1], day: period[2], year: period[4])
    let last = try limeDate(month: period[1], day: period[3], year: period[4])
    guard first <= last else { throw limeError("Auszugszeitraum ist ungültig.") }
    let table = (start + 4)..<end
    let rows = lines.indices.filter {
        regexFirst(lines[$0], limeRowDate) != nil || lines[$0].hasPrefix(limeRefundStart)
    }
    guard rows.first == table.lowerBound, rows.allSatisfy(table.contains) else {
        throw limeError("Buchungen außerhalb der belegten Transaktionstabelle sind nicht zuordenbar.")
    }
    let ends = Array(rows.dropFirst()) + [end]
    return (zip(rows, ends).map { Array(lines[$0..<$1]) }, LimePeriod(year: period[4], range: first...last))
}

private func limeSecurity(cusip: String, name: String, context: ImportContext, preview: inout ImportPreview) throws -> String {
    let matches = (context.existingSecurities + preview.securities).filter { $0.wkn == cusip }
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    guard candidates.count <= 1 else { throw limeError("Die CUSIP ist mehreren Wertpapieren zugeordnet.") }
    if let security = candidates.first {
        guard security.currency == "USD" else { throw limeError("Die Währung des vorhandenen Wertpapiers weicht ab.") }
        return security.id
    }
    // PP speichert die neunstellige CUSIP im WKN-Feld.
    let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: "USD", wkn: cusip, feed: "MANUAL")
    preview.securities.append(security)
    return security.id
}

private func limeContinuation(_ block: [String], required: Bool) throws -> String? {
    let continuation = block.dropFirst()
    guard continuation.count <= 1,
          continuation.allSatisfy({ regexFirst($0, #"^[A-Za-z0-9][A-Za-z0-9 &.,/'()\-]*$"#) != nil }),
          !required || !continuation.isEmpty else {
        throw limeError("Fortgesetzte Wertpapierbezeichnung ist nicht eindeutig.")
    }
    return continuation.first
}

private func limeBookings(_ rows: [[String]], period: LimePeriod) throws -> [LimeBooking] {
    var result: [LimeBooking] = []
    var index = 0
    while index < rows.count {
        try Task.checkCancellation()
        let block = rows[index]
        index += 1
        if let refund = regexFirst(block[0], "^" + limeRefundStart + " " + limeCUSIP + " Journal " + limeAmount + "$"),
           let name = try limeContinuation(block, required: true) {
            let amount = try limeValue(refund[2])
            guard amount > 0 else { throw limeError("Die Steuererstattung muss positiv sein.") }
            result.append(LimeBooking(activity: .refund, type: "TAX_REFUND", date: period.range.upperBound,
                amount: amount, cusip: refund[1], name: name, note: "Withholding Adjustment"))
            continue
        }
        guard let dated = regexFirst(block[0], limeRowDate) else { throw limeError("Buchungsdatum fehlt.") }
        let date = try period.date(dated)
        let line = dated[3]
        let trade = "^(.+?) " + limeCUSIP + " (Buy|Sell) " + limeAmount + " " + limeAmount + " (" + limeMoney + ")$"
        if let values = regexFirst(line, trade), let continued = try limeContinuation(block, required: true) {
            let shares = try limeValue(values[4], precision: 8)
            let price = try limeValue(values[5], precision: 8)
            let settlement = try limeValue(values[6])
            let buy = values[3] == "Buy"
            let priceDigits = max(2, values[5].split(separator: ".").dropFirst().first?.count ?? 0)
            let tolerance = shares / (2 * pow(Decimal(10), priceDigits)) + Decimal(1) / 100
            guard shares > 0, price > 0, buy ? settlement < 0 : settlement > 0,
                  abs(rounded(shares * price) - abs(settlement)) <= tolerance else {
                throw limeError("Stückzahl, Marktpreis und Abrechnungsbetrag passen nicht zusammen.")
            }
            result.append(LimeBooking(activity: .trade, type: buy ? "BUY" : "SELL", date: date,
                amount: abs(settlement), shares: shares, cusip: values[2], name: values[1] + " " + continued))
            continue
        }
        let dividend = "^(.+?) " + limeAmount + " " + limeCUSIP + " (Dividend|Qualified Dividend|Lmtd Partner) " + limeAmount + "$"
        if let values = regexFirst(line, dividend) {
            _ = try limeContinuation(block, required: false)
            let shares = try limeValue(values[2], precision: 8)
            let gross = try limeValue(values[5])
            var tax: Decimal = 0
            if index < rows.count, let withholding = regexFirst(rows[index][0], limeRowDate),
               withholding[3].contains("Withhold") || withholding[3].contains("Withholding") {
                let taxPattern = "^.+ " + limeCUSIP + #" (?:NRA Withhold|Foreign Withholding) \("# + limeAmount + #"\)$"#
                guard let withheld = regexFirst(withholding[3], taxPattern),
                      withheld[1] == values[3], try period.date(withholding) == date else {
                    throw limeError("Quellensteuer passt nicht zu Datum und CUSIP der Ausschüttung.")
                }
                _ = try limeContinuation(rows[index], required: false)
                tax = try limeValue(withheld[2])
                guard tax > 0 else { throw limeError("Quellensteuer muss positiv sein.") }
                index += 1
            }
            guard shares > 0, gross > tax, values[4] != "Lmtd Partner" || tax > 0 else {
                throw limeError("Ausschüttung und Quellensteuer ergeben keinen belegten Nettobetrag.")
            }
            result.append(LimeBooking(activity: .dividend, type: "DIVIDENDS", date: date, amount: gross - tax,
                shares: shares, cusip: values[3], name: values[1], tax: tax))
            continue
        }
        result.append(try limeJournalOrCash(line, block: block, date: date))
    }
    return result
}

private func limeJournalOrCash(_ line: String, block: [String], date: String) throws -> LimeBooking {
    if let delivery = regexFirst(line, "^(.+?) " + limeCUSIP + " Security Journal " + limeAmount + "$"),
       let continued = try limeContinuation(block, required: true) {
        let shares = try limeValue(delivery[3], precision: 8)
        guard shares > 0 else { throw limeError("Die Einlieferung muss eine positive Stückzahl ausweisen.") }
        return LimeBooking(activity: .delivery, type: "DELIVERY_INBOUND", date: date, amount: 0,
            shares: shares, cusip: delivery[2], name: delivery[1] + " " + continued)
    }
    if let allocation = regexFirst(line, "^Cil Allocation " + limeCUSIP + " Journal " + limeAmount + "$"),
       let name = try limeContinuation(block, required: true) {
        let amount = try limeValue(allocation[2])
        guard amount > 0 else { throw limeError("Die Barzuteilung muss positiv sein.") }
        return LimeBooking(activity: .allocation, type: "DIVIDENDS", date: date, amount: amount,
            cusip: allocation[1], name: name)
    }
    let feePattern = #"^Ca Fee_spinoff(?:_[A-Za-z0-9]+)+ ([A-Za-z0-9]+) "# + limeCUSIP + #" Journal \("# + limeAmount + #"\)$"#
    if block.count == 1, let fee = regexFirst(line, feePattern) {
        let amount = try limeValue(fee[3])
        guard amount > 0 else { throw limeError("Die Gebühr muss positiv sein.") }
        return LimeBooking(activity: .fee, type: "FEES", date: date, amount: amount, cusip: fee[2], name: fee[1])
    }
    let cash: [(pattern: String, activity: LimeActivity, type: String)] = [
        (#"^Wire In Ref #: [A-Za-z0-9-]+ Journal "# + limeAmount + "$", .deposit, "DEPOSIT"),
        ("^.+ Credit Interest " + limeAmount + "$", .interest, "INTEREST"),
    ]
    if block.count == 1 {
        for rule in cash {
            if let row = regexFirst(line, rule.pattern) {
                let amount = try limeValue(row[1])
                guard amount > 0 else { throw limeError("Die Gutschrift muss positiv sein.") }
                return LimeBooking(activity: rule.activity, type: rule.type, date: date, amount: amount)
            }
        }
    }
    throw limeError("Eine Buchungszeile hat keinen belegten Typ oder keine eindeutigen Angaben.")
}
