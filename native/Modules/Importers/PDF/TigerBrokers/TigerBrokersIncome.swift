import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func tigerDistributions(_ rows: [String]) throws -> (dividends: [TigerBooking], refunds: [TigerBooking]) {
    let date = "(" + tigerDay + ") "
    let symbol = "(" + tigerTicker + ") Cash Dividend "
    let dividendPattern = "^" + date + symbol + "(" + tigerNumber + ") USD per Share \\(([^)]+)\\) (" +
        tigerNumber + ")(?: USD)?$"
    let taxPattern = "^" + date + symbol + "(" + tigerNumber + ") USD per Share - Tax -(" + tigerNumber + ")(?: USD)?$"
    let refundPattern = "^" + date + "Cash Dividend USD per Share - Tax (" + tigerNumber + ") USD$"
    let candidates = rows.filter { regexFirst($0, "^" + tigerDay + " (?:" + tigerTicker + " )?Cash Dividend ") != nil }
    var taxes: [String: (perShare: Decimal, amount: Decimal)] = [:]
    var payouts: [[String]] = []
    var refunds: [TigerBooking] = []
    for line in candidates {
        if let tax = regexFirst(line, taxPattern) {
            let key = tax[1] + " " + tax[2]
            guard taxes[key] == nil else { throw tigerError("Quellensteuer lässt sich keiner einzelnen Ausschüttung zuordnen.") }
            taxes[key] = (try tigerValue(tax[3], precision: 10), try tigerValue(tax[4]))
        } else if let payout = regexFirst(line, dividendPattern) {
            payouts.append(payout)
        } else if let refund = regexFirst(line, refundPattern) {
            refunds.append(TigerBooking(type: "TAX_REFUND", date: try importDate(refund[1]), amount: try tigerValue(refund[2])))
        } else {
            throw tigerError("Der Auszug enthält eine noch nicht belegte Ertragszeile.")
        }
    }
    var dividends: [TigerBooking] = []
    var datedTitles: Set<String> = []
    for payout in payouts {
        let key = payout[1] + " " + payout[2]
        guard datedTitles.insert(key).inserted else { throw tigerError("Mehrere Ausschüttungen je Wertpapier und Tag sind mehrdeutig.") }
        let gross = try tigerValue(payout[5])
        let printedRate = try tigerValue(payout[3], precision: 10)
        let referenceRate = rounded(printedRate)
        guard printedRate > 0, referenceRate > 0, gross > 0 else {
            throw tigerError("Ausschüttung oder Betrag je Anteil ist ungültig.")
        }
        let shares = rounded(gross / printedRate, scale: 0)
        let originalShares = rounded(gross / referenceRate, scale: 0)
        guard shares > 0, shares == originalShares, rounded(shares * printedRate) == gross else {
            throw tigerError("Die Rundung des Originalimports ändert die anhand des Belegs ermittelte Stückzahl.")
        }
        let withholding = taxes.removeValue(forKey: key)
        guard withholding == nil || withholding?.perShare == printedRate else {
            throw tigerError("Quellensteuer und Ausschüttung weisen unterschiedliche Beträge je Anteil aus.")
        }
        let tax = withholding?.amount
        dividends.append(TigerBooking(type: "DIVIDENDS", date: try importDate(payout[1]), amount: gross - (tax ?? 0),
            shares: decimalString(shares), ticker: payout[2], note: payout[4], units: tax.map { [tigerUnit("TAX", $0)] } ?? []))
    }
    guard taxes.isEmpty else { throw tigerError("Quellensteuer ohne zugeordnete Ausschüttung.") }
    let late = try tigerPaidDistributions(rows)
    guard dividends.isEmpty || late.isEmpty else { throw tigerError("Der Auszug vermischt zwei Ausschüttungslayouts.") }
    return (dividends + late, refunds)
}

private func tigerPaidDistributions(_ rows: [String]) throws -> [TigerBooking] {
    let section = tigerSection(rows, start: "Dividends", end: ["Withholding Tax", "Change in Dividend Accruals",
        "Financial Instrument Information"])
    let quantityPattern = "(?:^| )Quantity: (" + tigerNumber + ")$"
    let paidPattern = " Paid (" + tigerNumber + ") (" + tigerNumber + ") Dividend tax: (" + tigerNumber +
        ") (" + tigerNumber + ") (USD)$"
    let positions = section.indices.filter { regexFirst(section[$0], quantityPattern) != nil }
    var bookings: [TigerBooking] = []
    for (index, start) in positions.enumerated() {
        let end = index + 1 < positions.count ? positions[index + 1] : section.count
        let block = Array(section[start..<end])
        let paid = block.compactMap { regexFirst($0, paidPattern) }
        if paid.isEmpty, block.contains(where: { $0.contains("Dividend Accruals") }) { continue }
        guard paid.count == 1, let amounts = paid.first,
              let quantity = regexFirst(section[start], quantityPattern) else {
            throw tigerError("Ausgeschütteter Ertrag lässt sich keiner Stückzahl zuordnen.")
        }
        let symbols = Set(block.compactMap { regexFirst($0, "\\((" + tigerTicker + ")\\)")?[1] })
        guard symbols.count == 1, let ticker = symbols.first else {
            throw tigerError("Wertpapier der Ausschüttung ist nicht eindeutig.")
        }
        let full = block.compactMap { regexFirst($0, "^(" + tigerDay + ") ")?[1] }
        let parts = block.compactMap { regexFirst($0, #"^([0-9]{4}-[0-9]{2})-(?: |$)"#)?[1] }
        let days = block.compactMap { regexFirst($0, #"^([0-9]{2})(?: |$)"#)?[1] }
        let date: String
        if full.count == 1 && parts.isEmpty {
            date = full[0]
        } else if full.isEmpty, parts.count == 1, days.count == 1 {
            date = parts[0] + "-" + days[0]
        } else {
            throw tigerError("Ausschüttungsdatum ist nicht eindeutig.")
        }
        let shares = try tigerValue(quantity[1], precision: 8)
        let gross = try tigerValue(amounts[1])
        let reinvested = try tigerValue(amounts[2], precision: 8)
        let tax = try tigerValue(amounts[3])
        let amount = try tigerValue(amounts[4])
        guard shares > 0, reinvested == 0, amount + tax == gross else {
            throw tigerError("Ausschüttungsbrutto, Steuern und Nettobetrag stimmen nicht überein.")
        }
        bookings.append(TigerBooking(type: "DIVIDENDS", date: try importDate(date), amount: amount,
            shares: decimalString(shares), ticker: ticker, units: [tigerUnit("TAX", tax)]))
    }
    let shown = section.filter { $0.contains(" Paid ") }.count
    guard shown == bookings.count else { throw tigerError("Eine Ausschüttungszeile wurde nicht vollständig erfasst.") }
    return bookings
}
