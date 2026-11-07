import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout references are LimeTradingCorpPDFExtractor and ScorePriorityIncPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

enum VisionFinancialIssuer: String {
    case limeTrading = "Lime Trading Corp."
    case scorePriority = "Score Priority Corp. / Just2Trade US"

    var documentName: String {
        switch self {
        case .limeTrading: "Lime Trading Corp"
        case .scorePriority: "Score Priority Corp"
        }
    }

    func identifies(_ raw: String) -> Bool {
        raw.contains(documentName) && raw.contains("ACCOUNT STATEMENT")
    }
}
private let visionHeading = "Account Activity Details"
private let visionContinuedHeading = "Account Activity Details (Continued from previous page)"
private let visionColumns = "Effective Description CUSIP Type of Activity Quantity Market Price Net Settlement"
private let visionNumber = #"(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]+)?"#
private let visionMoney = #"(?:\("# + visionNumber + #"\)|"# + visionNumber + ")"
private let visionAmount = "(" + visionNumber + ")"
private let visionCUSIP = #"([A-Z0-9]{9})"#
private let visionRowDate = #"^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) ([0-9]{1,2}) (.+)$"#
private let visionActivityRowPrefix = #"^[A-Z][a-z]{2} [0-9]{1,2} "#

private let visionPeriodPattern = #"(?:^| )STATEMENT PERIOD: ([A-Za-z]+) ([0-9]{1,2}) - ([0-9]{1,2}), ([0-9]{4})$"#
private let visionRefundStart = "Any Nra Withholding Adjustment"

private enum VisionActivity: CaseIterable {
    case trade, dividend, refund, delivery, fee, allocation, deposit, interest
}

private struct VisionBooking {
    let activity: VisionActivity
    let type: String
    let date: String
    let amount: Decimal
    var shares: Decimal = 0
    var cusip: String? = nil
    var name: String? = nil
    var tax: Decimal = 0
    var note: String? = nil
}

func parseVisionFinancialStatement(_ raw: String, context: ImportContext, issuer: VisionFinancialIssuer) -> ImportPreview {
    do {
        let rows = try visionActivityRows(raw, issuer: issuer)
        let bookings = try visionBookings(rows.blocks, period: rows.period, issuer: issuer)
        guard !bookings.isEmpty else { throw visionError("Der Auszug enthält keine importierbare Buchung.") }
        var preview = ImportPreview(source: issuer.rawValue)
        for activity in VisionActivity.allCases {
            for booking in bookings where booking.activity == activity {
                try Task.checkCancellation()
                var securityID: String?
                if let cusip = booking.cusip, let name = booking.name {
                    securityID = try visionSecurity(cusip: cusip, name: name, context: context, preview: &preview)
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
        var preview = ImportPreview(source: issuer.rawValue)
        preview.errors = [error.localizedDescription]
        return preview
    }
}

private func visionError(_ message: String) -> PortfolioIOError { .invalid(message) }

private func visionValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "en", precision: precision))
}

private func visionDate(month: String, day: String, year: String) throws -> String {
    let months = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
    guard let number = months.firstIndex(where: { $0 == month || $0.prefix(3) == month }), let day = Int(day) else {
        throw visionError("Ungültiges Buchungsdatum.")
    }
    return try importDate(String(format: "%@-%02d-%02d", year, number + 1, day))
}

private struct VisionPeriod {
    let year: String
    let range: ClosedRange<String>

    func date(_ row: [String]) throws -> String {
        let date = try visionDate(month: row[1], day: row[2], year: year)
        guard range.contains(date) else { throw visionError("Eine Buchung liegt außerhalb des Auszugszeitraums.") }
        return date
    }
}

private let visionPageNumber = #"^Page ([0-9]+) of ([0-9]+)$"#

private func visionPageMetadata(_ lines: [String], before header: Int) -> (account: String, period: [String])? {
    let pageStart = (lines[..<header].lastIndex { regexFirst($0, visionPageNumber) != nil } ?? -1) + 1
    let accounts = (pageStart..<header).filter { regexFirst(lines[$0], #"^ACCOUNT NUMBER: [0-9]+$"#) != nil }
    guard accounts.count == 1, let account = accounts.first, account + 1 < header,
          let period = regexFirst(lines[account + 1], visionPeriodPattern) else { return nil }
    return (lines[account], period)
}

private func visionActivityRows(_ raw: String, issuer: VisionFinancialIssuer) throws -> (blocks: [[String]], period: VisionPeriod) {
    guard issuer.identifies(raw) else { throw visionError("Absender oder Belegtyp fehlt.") }
    let lines = raw.components(separatedBy: .newlines).map {
        $0.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    let starts = lines.indices.filter { lines[$0] == visionHeading || lines[$0] == visionContinuedHeading }
    guard let start = starts.first, start >= 2, lines[start] == visionHeading,
          issuer == .scorePriority || starts.count == 1,
          lines.filter({ $0 == visionColumns }).count == starts.count,
          let metadata = visionPageMetadata(lines, before: start),
          lines.compactMap({ regexFirst($0, visionPeriodPattern) }).allSatisfy({ $0.dropFirst() == metadata.period.dropFirst() }) else {
        throw visionError("Auszugszeitraum oder Transaktionstabelle ist nicht eindeutig.")
    }
    let period = metadata.period
    let first = try visionDate(month: period[1], day: period[2], year: period[4])
    let last = try visionDate(month: period[1], day: period[3], year: period[4])
    guard first <= last else { throw visionError("Auszugszeitraum ist ungültig.") }
    func isRow(_ line: String) -> Bool {
        regexFirst(line, visionRowDate) != nil || line.hasPrefix(visionRefundStart)
    }
    let nextStarts: [Int?] = starts.dropFirst().map(Optional.some) + [nil]
    var blocks: [[String]] = []
    var matchedRows = 0
    var previousPage: (number: Int, total: Int)?
    for (header, nextHeader) in zip(starts, nextStarts) {
        guard header + 4 < lines.count,
              let pageMetadata = visionPageMetadata(lines, before: header),
              pageMetadata.account == metadata.account, pageMetadata.period.dropFirst() == period.dropFirst(),
              header == start || lines[header] == visionContinuedHeading,
              lines[header + 1] == "Settlement", lines[header + 2] == visionColumns, lines[header + 3] == "Date Amount",
              let end = lines.indices.dropFirst(header + 4).first(where: { lines[$0].hasPrefix("Page ") }),
              let page = regexFirst(lines[end], visionPageNumber),
              let number = Int(page[1]), let total = Int(page[2]), number > 0, number <= total else {
            throw visionError("Konto, Zeitraum oder Kopf einer Aktivitätsseite ist nicht eindeutig.")
        }
        if let previousPage, number - previousPage.number != 1 || total != previousPage.total {
            throw visionError("Die Aktivitätsseiten sind nicht fortlaufend.")
        }
        previousPage = (number, total)
        let continues = lines[end - 1] == "Continued on next page"
        guard continues == (nextHeader != nil), nextHeader == nil || nextHeader == end + 3 else {
            throw visionError("Eine Fortsetzungsseite fehlt oder ist nicht eindeutig zugeordnet.")
        }
        let tableEnd = end - (continues ? 1 : 0)
        let table = (header + 4)..<tableEnd
        let rows = table.filter { regexFirst(lines[$0], visionActivityRowPrefix) != nil || lines[$0].hasPrefix(visionRefundStart) }
        guard rows.first == table.lowerBound else { throw visionError("Der Anfang der Buchungstabelle fehlt.") }
        let ends = Array(rows.dropFirst()) + [tableEnd]
        blocks += zip(rows, ends).map { Array(lines[$0..<$1]) }
        matchedRows += rows.filter { isRow(lines[$0]) }.count
    }
    guard matchedRows == lines.filter(isRow).count else {
        throw visionError("Buchungen außerhalb der belegten Transaktionstabelle sind nicht zuordenbar.")
    }
    return (blocks, VisionPeriod(year: period[4], range: first...last))
}

private func visionSecurity(cusip: String, name: String, context: ImportContext, preview: inout ImportPreview) throws -> String {
    let matches = (context.existingSecurities + preview.securities).filter { $0.wkn == cusip }
    let active = matches.filter { $0.retired != true }
    let candidates = active.isEmpty ? matches : active
    guard candidates.count <= 1 else { throw visionError("Die CUSIP ist mehreren Wertpapieren zugeordnet.") }
    if let security = candidates.first {
        guard security.currency == "USD" else { throw visionError("Die Währung des vorhandenen Wertpapiers weicht ab.") }
        return security.id
    }
    // PP stores the nine-character CUSIP in the WKN field.
    let security = Security(id: UUID().uuidString.lowercased(), name: name, currency: "USD", wkn: cusip, feed: "MANUAL")
    preview.securities.append(security)
    return security.id
}

private func visionContinuation(_ block: [String], required: Bool) throws -> String? {
    let continuation = block.dropFirst()
    guard continuation.count <= 1,
          continuation.allSatisfy({ regexFirst($0, #"^[A-Za-z0-9][A-Za-z0-9 &.,/'()\-]*$"#) != nil }),
          !required || !continuation.isEmpty else {
        throw visionError("Fortgesetzte Wertpapierbezeichnung ist nicht eindeutig.")
    }
    return continuation.first
}

private struct VisionCapitalReturn: Hashable {
    let date: String
    let cusip: String
    let name: String
    let magnitude: Decimal
}

private func visionBookings(_ rows: [[String]], period: VisionPeriod, issuer: VisionFinancialIssuer) throws -> [VisionBooking] {
    var result: [VisionBooking] = []
    var capitalReturns: [VisionCapitalReturn: [Decimal]] = [:]
    var index = 0
    while index < rows.count {
        try Task.checkCancellation()
        let block = rows[index]
        index += 1
        if issuer == .limeTrading, let refund = regexFirst(block[0], "^" + visionRefundStart + " " + visionCUSIP + " Journal " + visionAmount + "$"),
           let name = try visionContinuation(block, required: true) {
            let amount = try visionValue(refund[2])
            guard amount > 0 else { throw visionError("Die Steuererstattung muss positiv sein.") }
            result.append(VisionBooking(activity: .refund, type: "TAX_REFUND", date: period.range.upperBound,
                amount: amount, cusip: refund[1], name: name, note: "Withholding Adjustment"))
            continue
        }
        guard let dated = regexFirst(block[0], visionRowDate) else { throw visionError("Buchungsdatum fehlt.") }
        let date = try period.date(dated)
        let line = dated[3]
        let capitalReturn = "^(.+?) (?:" + visionAmount + " )?" + visionCUSIP + " Return of Capital (" + visionMoney + ")$"
        if issuer == .scorePriority, block.count == 1, let correction = regexFirst(line, capitalReturn) {
            let signedAmount = try visionValue(correction[4])
            let shares = correction[2].isEmpty ? 0 : try visionValue(correction[2], precision: 8)
            guard signedAmount > 0 && shares > 0 || signedAmount < 0 && correction[2].isEmpty else {
                throw visionError("Betrag oder Stückzahl der Kapitalrückzahlung ist nicht eindeutig.")
            }
            let key = VisionCapitalReturn(date: date, cusip: correction[3], name: correction[1], magnitude: abs(signedAmount))
            capitalReturns[key, default: []].append(signedAmount)
            continue
        }
        let trade = "^(.+?) " + visionCUSIP + " (Buy|Sell) " + visionAmount + " " + visionAmount + " (" + visionMoney + ")$"
        if let values = regexFirst(line, trade), let continued = try visionContinuation(block, required: true) {
            let shares = try visionValue(values[4], precision: 8)
            let price = try visionValue(values[5], precision: 8)
            let settlement = try visionValue(values[6])
            let buy = values[3] == "Buy"
            let priceDigits = max(2, values[5].split(separator: ".").dropFirst().first?.count ?? 0)
            let tolerance = shares / (2 * pow(Decimal(10), priceDigits)) + Decimal(1) / 100
            guard shares > 0, price > 0, buy ? settlement < 0 : settlement > 0,
                  abs(rounded(shares * price) - abs(settlement)) <= tolerance else {
                throw visionError("Stückzahl, Marktpreis und Abrechnungsbetrag passen nicht zusammen.")
            }
            result.append(VisionBooking(activity: .trade, type: buy ? "BUY" : "SELL", date: date,
                amount: abs(settlement), shares: shares, cusip: values[2], name: values[1] + " " + continued))
            continue
        }
        let dividendKind = issuer == .limeTrading ? " (Dividend|Qualified Dividend|Lmtd Partner) " : " (Dividend|Qualified Dividend) "
        let dividend = "^(.+?) " + visionAmount + " " + visionCUSIP + dividendKind + visionAmount + "$"
        if let values = regexFirst(line, dividend) {
            _ = try visionContinuation(block, required: false)
            let shares = try visionValue(values[2], precision: 8)
            let gross = try visionValue(values[5])
            var tax: Decimal = 0
            if index < rows.count, let withholding = regexFirst(rows[index][0], visionRowDate),
               withholding[3].contains("Withhold") {
                let taxPattern = "^.+ " + visionCUSIP + #" (?:NRA Withhold|Foreign Withholding) \("# + visionAmount + #"\)$"#
                guard let withheld = regexFirst(withholding[3], taxPattern),
                      withheld[1] == values[3], try period.date(withholding) == date else {
                    throw visionError("Quellensteuer passt nicht zu Datum und CUSIP der Ausschüttung.")
                }
                _ = try visionContinuation(rows[index], required: false)
                tax = try visionValue(withheld[2])
                guard tax > 0 else { throw visionError("Quellensteuer muss positiv sein.") }
                index += 1
            }
            guard shares > 0, gross > tax, values[4] != "Lmtd Partner" || tax > 0 else {
                throw visionError("Ausschüttung und Quellensteuer ergeben keinen belegten Nettobetrag.")
            }
            result.append(VisionBooking(activity: .dividend, type: "DIVIDENDS", date: date, amount: gross - tax,
                shares: shares, cusip: values[3], name: values[1], tax: tax))
            continue
        }
        result.append(try visionJournalOrCash(line, block: block, date: date, issuer: issuer))
    }
    guard capitalReturns.values.allSatisfy({ $0.count == 2 && $0.reduce(0, +) == 0 }) else {
        throw visionError("Eine Kapitalrückzahlung hat keine eindeutige Gegenbuchung.")
    }
    return result
}

private func visionJournalOrCash(_ line: String, block: [String], date: String, issuer: VisionFinancialIssuer) throws -> VisionBooking {
    if let delivery = regexFirst(line, "^(.+?) " + visionCUSIP + " Security Journal " + visionAmount + "$"),
       let continued = try visionContinuation(block, required: true) {
        let shares = try visionValue(delivery[3], precision: 8)
        guard shares > 0 else { throw visionError("Die Einlieferung muss eine positive Stückzahl ausweisen.") }
        return VisionBooking(activity: .delivery, type: "DELIVERY_INBOUND", date: date, amount: 0,
            shares: shares, cusip: delivery[2], name: delivery[1] + " " + continued)
    }
    if let allocation = regexFirst(line, "^Cil Allocation " + visionCUSIP + " Journal " + visionAmount + "$"),
       let name = try visionContinuation(block, required: true) {
        let amount = try visionValue(allocation[2])
        guard amount > 0 else { throw visionError("Die Barzuteilung muss positiv sein.") }
        return VisionBooking(activity: .allocation, type: "DIVIDENDS", date: date, amount: amount,
            cusip: allocation[1], name: name)
    }
    let feePattern = #"^Ca Fee_spinoff(?:_[A-Za-z0-9]+)+ ([A-Za-z0-9]+) ([A-Z0-9]+) Journal \("# + visionAmount + #"\)$"#
    if block.count == 1, let fee = regexFirst(line, feePattern) {
        guard fee[2].count == 9 else { throw visionError("Die Spin-off-Gebühr enthält keine vollständige CUSIP.") }
        let amount = try visionValue(fee[3])
        guard amount > 0 else { throw visionError("Die Gebühr muss positiv sein.") }
        return VisionBooking(activity: .fee, type: "FEES", date: date, amount: amount, cusip: fee[2], name: fee[1])
    }
    let incomingWire = issuer == .scorePriority ? "^Incoming Wire .+ Journal " : #"^Wire In Ref #: [A-Za-z0-9-]+ Journal "#
    let cash: [(pattern: String, activity: VisionActivity, type: String)] = [
        (incomingWire + visionAmount + "$", .deposit, "DEPOSIT"),
        ("^.+ Credit Interest " + visionAmount + "$", .interest, "INTEREST"),
    ]
    if block.count == 1 {
        for rule in cash {
            if let row = regexFirst(line, rule.pattern) {
                let amount = try visionValue(row[1])
                guard amount > 0 else { throw visionError("Die Gutschrift muss positiv sein.") }
                return VisionBooking(activity: rule.activity, type: rule.type, date: date, amount: amount)
            }
        }
    }
    throw visionError("Eine Buchungszeile hat keinen belegten Typ oder keine eindeutigen Angaben.")
}
