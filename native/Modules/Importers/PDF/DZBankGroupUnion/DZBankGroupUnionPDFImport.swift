import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Union Investment statements based on DZBankGruppePDFExtractor (PP 0.90.0).
import Foundation
import PortfolioCore

private struct UnionFund: Equatable, Hashable {
    let name: String
    let isin: String
}

// PP processes transaction types in separate passes.
private enum UnionBookingGroup: CaseIterable {
    case trade, distribution, taxAdjustment, delivery, custodyFee, capitalTaxRefund, churchTaxRefund
}

private struct UnionBooking {
    let group: UnionBookingGroup
    let type: String
    let date: String
    let amount: Decimal
    var shares: Decimal = 0
    var fund: UnionFund?
    var units: [TransactionUnit] = []
    var note: String?
}

private let unionDate = #"[0-9] ?[0-9]\.[0-9]{2}\.[0-9]{4}"#
private let unionISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let unionHeading = "Buchungs-/ Umsatzart Betrag/EUR Ausgabe- Preis/EUR Anteile"
private let unionActivity = "^(\(unionDate)) (.+)$"

func parseDZUnionStatement(_ lines: [String], context: ImportContext, result: inout ImportPreview) throws {
    let reallocations = lines.indices.filter { lines[$0].hasPrefix("Umschichtungen in Ihrem ") }
    let numbers = lines.indices.filter { regexFirst(lines[$0], #"^Abrechnung Nr\. [0-9]+$"#) != nil }
    guard reallocations.count + numbers.count == 1,
        lines.contains(where: { $0.hasPrefix("Union Investment Service Bank AG · ") })
    else { throw dzError("Die Union-Investment-Abrechnung ist nicht eindeutig abgegrenzt.") }

    let bookings: [UnionBooking]
    if let heading = reallocations.first {
        bookings = try unionReallocations(Array(lines.dropFirst(heading + 1)))
    } else {
        let number = numbers[0]
        let body = lines.dropFirst(number + 1)
        let end = try body.firstIndex {
            $0.hasPrefix("Depotübersicht zum ") || $0.hasPrefix("Depotauszug zum ")
        }.unwrapUnion("Die Depotübersicht nach der Abrechnung fehlt.")
        bookings = try unionBookings(Array(lines[(number + 1)..<end]), note: lines[number])
    }

    guard !bookings.isEmpty else { throw dzError("Die Union-Investment-Abrechnung enthält keine Buchungen.") }
    var securities: [UnionFund: Security] = [:]
    for group in UnionBookingGroup.allCases {
        for booking in bookings where booking.group == group {
            if let fund = booking.fund, securities[fund] == nil {
                let security = try importSecurity(&result, context, name: fund.name, isin: fund.isin, currency: "EUR")
                guard security.currency == "EUR" else {
                    throw dzError("Die vorhandene Fondswährung passt nicht zur EUR-Abrechnung.")
                }
                securities[fund] = security
            }
            let date = try importDate(booking.date)
            try appendImportTransaction(&result, context, type: booking.type, date: date,
                amount: decimalString(booking.amount), currency: "EUR", shares: decimalString(booking.shares),
                securityID: booking.fund.flatMap { securities[$0]?.id }, units: booking.units, note: booking.note)
        }
    }
}

private func unionBookings(_ lines: [String], note: String) throws -> [UnionBooking] {
    let fundPattern = "^(?:Fonds: )?(.+?) ISIN: (\(unionISIN))(?: Verwaltungsvergütung: .*)?$"
    let buy = "^Kauf( aus Zulage\\*[0-9]+)? (\(dzMoney))$"
    let sale = "^Verkauf \\*[0-9]+ (\(dzMoney)) (\(dzNumber)) -(\(dzNumber))$"
    let invest = "^Anlage (\(dzMoney)) (\(dzNumber)) (\(dzNumber)) (\(dzNumber))$"
    let reinvest = "^Wiederanlage (\(dzMoney)) (\(dzNumber)) (\(dzNumber)) (\(dzNumber))$"
    let namedInvest = "^Anlage (\(dzMoney)) (\(dzNumber)) (\(dzNumber))$"
    let distribution = "^(?:Gesamtausschüttung|Ausschüttung) \\*[0-9]+ (\(dzMoney))$"
    let payout = "^Auszahlung (\(dzMoney))$"
    let debit = "^Kapitalertragsteuer -(\(dzMoney))$"
    let withholding = "^abgeführte (?:Kapitalertragsteuer|Kirchensteuer) (\(dzMoney))$"
    let refund = "^Erstattung (Kapitalertragsteuer|Kirchensteuer) (\(dzMoney))$"
    let fee = "^Depotgebühr .+ -(\(dzMoney))$"
    let balance = "^Bestand(?: .+?)? am (\(dzDay)) \(dzNumber)$"
    let settlement = #"(?:^zu Gunsten IBAN |^zugunsten IBAN )(.+)$"#

    guard lines.contains(unionHeading), !lines.contains(where: {
        $0.hasPrefix("Buchungs-/ Umsatzart") && $0 != unionHeading
    }) else { throw dzError("Die Union-Investment-Umsatztabelle in EUR fehlt.") }

    var bookings: [UnionBooking] = []
    var currentFunds: [String: UnionFund] = [:]
    var fund: UnionFund?
    var pendingDistribution: (amount: Decimal, taxes: [TransactionUnit])?
    var currentSubaccount: String?
    var consumed: Set<Int> = []
    var settlementAccounts: Set<String> = []
    var namedBuyTotal: Decimal = 0
    var namedBuySummary: Decimal?
    var exchanges: [String: Int] = [:]

    for (index, row) in lines.enumerated() {
        if row.hasPrefix("Unterdepot-Nr.: ") {
            guard pendingDistribution == nil, let account = regexFirst(row, #"^Unterdepot-Nr\.: ([0-9X]+)$"#)?[1] else {
                throw dzError("Der Wechsel zwischen Unterdepots ist nicht eindeutig.")
            }
            currentSubaccount = account
            currentFunds.removeAll()
            fund = nil
        } else if let header = regexFirst(row, fundPattern) {
            let newFund = UnionFund(name: header[1], isin: header[2])
            guard currentFunds[header[1]] == nil, pendingDistribution == nil else {
                throw dzError("Eine Fondsbezeichnung oder Ausschüttung ist mehrdeutig.")
            }
            currentFunds[header[1]] = newFund
            fund = currentFunds.count == 1 ? newFund : nil
        } else if let named = currentFunds[row] {
            fund = named
        } else if let fields = regexFirst(row, distribution) {
            guard pendingDistribution == nil else { throw dzError("Ausschüttungen überschneiden sich.") }
            var taxes: [TransactionUnit] = []
            for laterIndex in (index + 1)..<lines.count {
                guard let line = regexFirst(lines[laterIndex], withholding) else { break }
                let amount = try dzDecimal(line[1])
                guard amount == 0 else {
                    throw dzError("Eine steuerpflichtige Fondsausschüttung benötigt eine gesonderte Abstimmung.")
                }
                taxes.append(unionUnit("TAX", amount))
                consumed.insert(laterIndex)
            }
            pendingDistribution = (try dzDecimal(fields[1]), taxes)
        } else if let fields = regexFirst(row, unionActivity) {
            let date = fields[1].replacingOccurrences(of: " ", with: "")
            let activity = fields[2]
            let security = try fund.unwrapUnion("Die Zeile „\(activity)“ kann keinem Fonds zugeordnet werden.")
            let following = unionFollowing(lines, after: index)
            if let order = regexFirst(activity, buy) {
                let detail = try unionDetail(following, pattern: invest, label: "Anlage")
                let amount = try dzDecimal(order[2])
                guard try amount == dzDecimal(detail.fields[1]) else {
                    throw dzError("Kaufbetrag und Anlagebetrag stimmen nicht überein.")
                }
                consumed.insert(detail.index)
                bookings.append(try unionPurchase(date: date, amount: amount, rate: detail.fields[2],
                    shares: detail.fields[4], fund: security, note: order[1].isEmpty ? nil : "Kauf aus Zulage"))
            } else if let order = regexFirst(activity, namedInvest) {
                let amount = try dzDecimal(order[1])
                namedBuyTotal += amount
                let times = following.filter { $0.line.hasPrefix("Handelszeit:") }
                let tradeTime = try unionOptionalDetail(times,
                    pattern: #"^Handelszeit: ([0-9]{2}:[0-9]{2}) UTC, Handelsort: .+$"#, label: "Handelszeit")
                guard times.count == (tradeTime == nil ? 0 : 1) else {
                    throw dzError("Die Handelszeit ist nicht eindeutig in UTC ausgewiesen.")
                }
                if let tradeTime { consumed.insert(tradeTime.index) }
                let tradeDate = tradeTime.map { date + " " + $0.fields[1] + ":00" } ?? date
                bookings.append(try unionPurchase(date: tradeDate, amount: amount, rate: "0",
                    shares: order[3], fund: security, note: "Anlage"))
            } else if let order = regexFirst(activity, reinvest) {
                let declared = try pendingDistribution.unwrapUnion("Eine Wiederanlage ohne Ausschüttung ist mehrdeutig.")
                let amount = try dzDecimal(order[1])
                guard amount == declared.amount - declared.taxes.reduce(0, { $0 + decimalValue($1.amount) }) else {
                    throw dzError("Ausschüttung, Steuern und Wiederanlage stimmen nicht überein.")
                }
                let booking = try unionPurchase(date: date, amount: amount, rate: order[2],
                    shares: order[4], fund: security, note: "Wiederanlage")
                bookings.append(booking)
                bookings.append(UnionBooking(group: .distribution, type: "DIVIDENDS", date: date, amount: amount,
                    shares: booking.shares, fund: security, units: declared.taxes))
                pendingDistribution = nil
            } else if let order = regexFirst(activity, sale) {
                let gross = try dzDecimal(order[1])
                let shares = try dzDecimal(order[3], precision: 8)
                guard gross > 0, shares > 0 else { throw dzError("Der Verkauf enthält keinen positiven Betrag oder Bestand.") }
                let taxes = try unionOptionalDetail(following, pattern: debit, label: "Kapitalertragsteuer")
                let paid = try unionOptionalDetail(following, pattern: payout, label: "Auszahlung")
                let feeLine = try unionOptionalDetail(following, pattern: fee, label: "Depotgebühr")
                let refundRows = try following.compactMap { row -> (index: Int, group: UnionBookingGroup, amount: Decimal)? in
                    guard let fields = regexFirst(row.line, refund) else { return nil }
                    return (row.index, fields[1] == "Kapitalertragsteuer" ? .capitalTaxRefund : .churchTaxRefund,
                        try dzDecimal(fields[2]))
                }
                let tax = try taxes.map { try dzDecimal($0.fields[1]) } ?? 0
                let refunded = refundRows.reduce(Decimal.zero) { $0 + $1.amount }
                var amount = gross
                if let paid {
                    let actual = try dzDecimal(paid.fields[1])
                    guard feeLine == nil, actual == gross - tax + refunded else {
                        throw dzError("Verkauf, Steuer und Auszahlung stimmen nicht überein.")
                    }
                    consumed.insert(paid.index)
                    let account = try unionDetail(following, pattern: settlement, label: "Auszahlungskonto")
                    settlementAccounts.insert(account.fields[1].replacingOccurrences(of: " ", with: ""))
                    consumed.insert(account.index)
                    amount = gross - tax
                } else {
                    guard let feeLine, tax == 0, try dzDecimal(feeLine.fields[1]) == gross + refunded else {
                        throw dzError("Der Verkauf lässt sich nicht gegen Auszahlung oder Depotgebühr abstimmen.")
                    }
                }
                if let taxes { consumed.insert(taxes.index) }
                guard amount > 0 else { throw dzError("Der Verkaufserlös muss positiv sein.") }
                bookings.append(UnionBooking(group: .trade, type: "SELL", date: date, amount: amount, shares: shares,
                    fund: security, units: tax > 0 ? [unionUnit("TAX", tax)] : []))
                if paid != nil {
                    for item in refundRows {
                        let balanceDate = try unionClosingDate(lines, after: item.index, pattern: balance)
                        bookings.append(UnionBooking(group: item.group, type: "TAX_REFUND",
                            date: balanceDate, amount: item.amount,
                            shares: shares, fund: security, note: note))
                        consumed.insert(item.index)
                    }
                }
            } else if let order = regexFirst(activity, "^Ausgleichsbuchung Steuer\\*[0-9]+ (\(dzMoney))$") {
                let detail = try unionDetail(following, pattern: invest, label: "Anlage")
                let amount = try dzDecimal(order[1])
                guard try amount == dzDecimal(detail.fields[1]), try dzDecimal(detail.fields[2]) == 0 else {
                    throw dzError("Der steuerliche Fondsausgleich ist widersprüchlich.")
                }
                consumed.insert(detail.index)
                bookings.append(try unionDelivery(group: .taxAdjustment, outbound: false, date: date, amount: amount,
                    shares: detail.fields[4], fund: security, note: "Ausgleichsbuchung Steuer"))
            } else if let order = regexFirst(activity, "^Umtausch (\(dzMoney))(?: (\(dzNumber)) -(\(dzNumber)))?$") {
                let amount = try dzDecimal(order[1])
                let own = try currentSubaccount.unwrapUnion("Beim Umtausch fehlt das eigene Unterdepot.")
                let outbound = !order[3].isEmpty
                let link = try unionDetail(following,
                    pattern: outbound ? #"^zugunsten Unterdepot ([0-9]+)$"# : #"^aus Unterdepot ([0-9]+)$"#,
                    label: "Unterdepot des Umtauschs")
                let other = link.fields[1]
                guard own != other else { throw dzError("Der Umtausch nennt dasselbe Quell- und Zieldepot.") }
                consumed.insert(link.index)
                var shares = order[3]
                if outbound {
                    let detail = try unionDetail(following, pattern: "^Umtauschbetrag (\(dzMoney))$", label: "Umtauschbetrag")
                    guard try dzDecimal(detail.fields[1]) == amount else { throw dzError("Der Umtauschbetrag ist widersprüchlich.") }
                    consumed.insert(detail.index)
                } else {
                    let detail = try unionDetail(following, pattern: invest, label: "Anlage")
                    guard try dzDecimal(detail.fields[1]) == amount, try dzDecimal(detail.fields[2]) == 0 else {
                        throw dzError("Der Einbuchungsbetrag des Umtauschs ist widersprüchlich.")
                    }
                    consumed.insert(detail.index)
                    shares = detail.fields[4]
                }
                let key = [date, outbound ? own : other, outbound ? other : own, decimalString(amount)].joined(separator: "/")
                exchanges[key, default: 0] += outbound ? -1 : 1
                let movement = "Umtausch " + (outbound ? "zugunsten" : "aus") + " Unterdepot " + other
                bookings.append(try unionDelivery(group: .delivery, outbound: outbound, date: date, amount: amount,
                    shares: shares, fund: security, note: movement))
            } else {
                throw dzError("Nicht unterstützte Umsatzzeile „\(activity)“.")
            }
        } else if !consumed.contains(index), let fields = regexFirst(row, fee) {
            bookings.append(UnionBooking(group: .custodyFee, type: "FEES",
                date: try unionClosingDate(lines, after: index, pattern: balance), amount: try dzDecimal(fields[1]),
                note: "Depotgebühr"))
        } else if !consumed.contains(index), let fields = regexFirst(row, refund) {
            bookings.append(UnionBooking(group: fields[1] == "Kapitalertragsteuer" ? .capitalTaxRefund : .churchTaxRefund, type: "TAX_REFUND",
                date: try unionClosingDate(lines, after: index, pattern: balance), amount: try dzDecimal(fields[2]), note: note))
        } else if let summary = regexFirst(row, "^Kauf (\(dzMoney)) 0,00$") {
            guard namedBuySummary == nil else { throw dzError("Die Kaufsumme ist mehrdeutig.") }
            namedBuySummary = try dzDecimal(summary[1])
        } else if !consumed.contains(index), regexFirst(row,
            #"^(?:Anlage|Kauf(?! ohne)|Verkauf|Wiederanlage|(?:Gesamt)?Ausschüttung|Erstattung|Auszahlung|Umtauschbetrag|Depotgebühr|Kapitalertragsteuer|abgeführte|Handelszeit:|zugunsten Unterdepot|aus Unterdepot|zu Gunsten IBAN) "#) != nil
        {
            throw dzError("Nicht zugeordnete Umsatzzeile „\(row)“.")
        }
    }
    guard settlementAccounts.count <= 1 else {
        throw dzError("Die Auszahlungen nennen mehr als ein Auszahlungskonto.")
    }
    guard pendingDistribution == nil, namedBuySummary == (namedBuyTotal == 0 ? nil : namedBuyTotal),
        exchanges.values.allSatisfy({ $0 == 0 }), bookings.allSatisfy({ $0.amount > 0 })
    else { throw dzError("Ausschüttung, Sammelkauf oder Umtausch ist nicht vollständig abgestimmt.") }
    return bookings
}

private func unionPurchase(date: String, amount: Decimal, rate: String, shares: String, fund: UnionFund,
    note: String?) throws -> UnionBooking {
    let fraction = try dzDecimal(rate, precision: 8) / 100
    let count = try dzDecimal(shares, precision: 8)
    guard count > 0, amount > 0, fraction >= 0, fraction < 1 else {
        throw dzError("Stückzahl, Anlagebetrag oder Ausgabeaufschlag sind ungültig.")
    }
    let fee = rounded(amount * fraction / (1 + fraction))
    return UnionBooking(group: .trade, type: "BUY", date: date, amount: amount,
        shares: count, fund: fund, units: fee > 0 ? [unionUnit("FEE", fee)] : [], note: note)
}

private func unionDelivery(group: UnionBookingGroup, outbound: Bool, date: String, amount: Decimal, shares: String,
    fund: UnionFund, note: String) throws -> UnionBooking {
    let count = try dzDecimal(shares, precision: 8)
    guard amount > 0, count > 0 else { throw dzError("Eine Lieferung ohne positiven Wert oder Bestand ist mehrdeutig.") }
    return UnionBooking(group: group, type: outbound ? "DELIVERY_OUTBOUND" : "DELIVERY_INBOUND",
        date: date, amount: amount, shares: count, fund: fund, note: note)
}

private func unionReallocations(_ lines: [String]) throws -> [UnionBooking] {
    let header = try dzField(lines, "^Preisdatum ISIN Fondsname Anteile Preis in EUR Anteilbestand$", "Umschichtungstabelle")
    guard let end = lines.indices.first(where: { $0 > header.index && lines[$0].hasPrefix("Depotstruktur Ihrer ") }) else {
        throw dzError("Die Depotstruktur nach den Umschichtungen fehlt.")
    }
    var bookings: [UnionBooking] = []
    var currentDate: String?
    var groupStart = 0
    var precisionAllowance: Decimal = 0
    let halfCent = Decimal(string: "0.005")!
    let halfShareDisplayUnit = Decimal(string: "0.0005")!
    var currentNote: String?
    let rowPattern = "^(?:(\(dzDay)) )?(\(unionISIN)) (.+?) (-?)(\(dzNumber)) (\(dzMoney)) \(dzNumber)$"
    func reconcile() throws {
        let group = bookings.dropFirst(groupStart)
        let inbound = group.filter { $0.type == "DELIVERY_INBOUND" }
        let outbound = group.filter { $0.type == "DELIVERY_OUTBOUND" }
        let net = inbound.reduce(0) { $0 + $1.amount } - outbound.reduce(0) { $0 + $1.amount }
        guard !inbound.isEmpty, !outbound.isEmpty, abs(net) <= precisionAllowance else {
            throw dzError("Ein- und Ausbuchungen der Umschichtung stimmen nicht überein.")
        }
    }
    for row in lines[(header.index + 1)..<end] {
        if row.hasPrefix("Umschichtung ") {
            if currentNote != nil { try reconcile() }
            currentNote = row
            currentDate = nil
            groupStart = bookings.count
            precisionAllowance = 0
        } else if let fields = regexFirst(row, rowPattern) {
            if !fields[1].isEmpty {
                guard currentDate == nil else { throw dzError("Das Kursdatum einer Umschichtung ist mehrdeutig.") }
                currentDate = fields[1]
            }
            let date = try currentDate.unwrapUnion("Das Kursdatum einer Umschichtung fehlt.")
            let note = try currentNote.unwrapUnion("Der Grund einer Umschichtung fehlt.")
            let shares = try dzDecimal(fields[5], precision: 8)
            let price = try dzDecimal(fields[6])
            let amount = rounded(shares * price)
            // The printed precision of shares (three decimal places) and prices (cents) bounds the rounding difference.
            precisionAllowance += halfCent * (shares + 1) + halfShareDisplayUnit * price
            bookings.append(try unionDelivery(group: .delivery, outbound: fields[4] == "-", date: date, amount: amount,
                shares: fields[5], fund: UnionFund(name: fields[3], isin: fields[2]), note: note))
        } else {
            throw dzError("Nicht unterstützte Umschichtungszeile.")
        }
    }
    try reconcile()
    return bookings
}

private func unionUnit(_ type: String, _ amount: Decimal) -> TransactionUnit {
    TransactionUnit(type: type, amount: decimalString(amount), currency: "EUR")
}

private func unionFollowing(_ lines: [String], after index: Int) -> [(index: Int, line: String)] {
    let next = lines.indices.dropFirst(index + 1)
    return next.prefix { position in
        let row = lines[position]
        return regexFirst(row, unionActivity) == nil && regexFirst(row, "^(\(dzDay))$") == nil
            && !row.hasPrefix("Bestand ") && !row.hasPrefix("Unterdepot-Nr.")
            && !row.hasPrefix("Ausschüttung ") && !row.hasPrefix("Gesamtausschüttung ")
    }.map { ($0, lines[$0]) }
}

private func unionOptionalDetail(_ rows: [(index: Int, line: String)], pattern: String,
    label: String) throws -> (index: Int, fields: [String])? {
    let matches = rows.compactMap { index, line in regexFirst(line, pattern).map { (index, $0) } }
    guard matches.count <= 1 else { throw dzError("\(label) ist mehrdeutig.") }
    return matches.first
}

private func unionDetail(_ rows: [(index: Int, line: String)], pattern: String,
    label: String) throws -> (index: Int, fields: [String]) {
    try unionOptionalDetail(rows, pattern: pattern, label: label).unwrapUnion("\(label) fehlt.")
}

private func unionClosingDate(_ lines: [String], after index: Int, pattern: String) throws -> String {
    let rest = lines.dropFirst(index + 1).prefix { !$0.hasPrefix("Unterdepot-Nr.") }
    let closing = rest.first { $0.hasPrefix("Bestand ") }
    return try closing.flatMap { regexFirst($0, pattern)?[1] }.unwrapUnion("Das Buchungsdatum der Abrechnung fehlt.")
}

private extension Optional {
    func unwrapUnion(_ message: String) throws -> Wrapped {
        guard let self else { throw dzError(message) }
        return self
    }
}
