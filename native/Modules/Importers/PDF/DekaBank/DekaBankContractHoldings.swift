import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

private struct DekaContractSnapshot {
    let fund: DekaReportFund
    let date: String
    let value: Decimal
    let shares: Decimal
}

private struct DekaContractMovement {
    let index: Int
    let fund: DekaReportFund
    let kind: String
    let date: String
    let amount: Decimal
    let shares: Decimal
    let sale: Bool
}

/// Contract reports print contributions and switches in separate tables. Reading their
/// physical order would assign later switches to earlier dividend entitlements.
func dekaContractEvidence(_ lines: [String]) throws -> (dividendShares: [Int: String], switchKeys: [Int: String]) {
    let starts = lines.indices.filter { regexFirst(lines[$0], "^ISIN: XF[A-Z0-9]{9}[0-9](?: |$)") != nil }
    var entitlements: [Int: String] = [:]
    var switchKeys: [Int: String] = [:]
    for start in starts {
        let following = lines.indices.first { $0 > start && regexFirst(lines[$0], "^(?:(.+)/ )?ISIN: ") != nil } ?? lines.count
        let candidate = Array(lines[start..<following])
        guard candidate.contains(where: { regexFirst($0, "^(?:Ausschüttung / Kauf aus Ertrag|Vertragspreis|Entgelt Auflösung|Steuerrückzahlung|Zulagenrückzahlung) .+" + dekaReportDatePair) != nil }) else { continue }
        guard let end = (start..<following).first(where: { regexFirst(lines[$0], "^Dieser (?:Report|Depotauszug) besteht aus [0-9]+ Seiten\\.$") != nil }),
              let pageCount = regexFirst(lines[end], "^Dieser (?:Report|Depotauszug) besteht aus ([0-9]+) Seiten\\.$").flatMap({ Int($0[1]) }),
              pageCount > 0,
              lines[max(0, start - 8)..<start].contains("Seite 1") else {
            throw dekaError("The contract needs a complete numbered report and a closing page count.")
        }
        let indices = Array(start..<end)
        let pageNumbers = indices.compactMap { regexFirst(lines[$0], "^Seite ([0-9]+)$").flatMap { Int($0[1]) } }
        guard pageCount == pageNumbers.count + 1,
              pageNumbers.enumerated().allSatisfy({ $0.element == $0.offset + 2 }) else {
            throw dekaError("The contract report has missing, repeated or reordered pages.")
        }
        let funds = Set(indices.compactMap { dekaReportContractFund(lines[$0]) })
        guard !funds.isEmpty, Set(funds.map(\.isin)).count == funds.count else {
            throw dekaError("The contract fund table is missing or repeats an ISIN with conflicting names.")
        }
        func fund(_ name: String) throws -> DekaReportFund {
            try dekaReportFund(name: name, sectionFund: nil, contractFunds: funds, inContract: true)
        }
        var snapshots: [DekaContractSnapshot] = [], movements: [DekaContractMovement] = []
        let kinds = dekaReportTradeKinds + "|Zulagenzahlung [0-9]{4}|Steuererstattung|Steuerrückzahlung|Zulagenrückzahlung"
        let movementPattern = "^(" + kinds + ") (.+?) (" + dekaNumber + ") (" + dekaNumber + ") ([+-]) *(" + dekaNumber + ") (" + dekaDay + ") (" + dekaDay + ")$"
        func halfQuantum(_ printed: String) -> Decimal {
            let places = printed.split(separator: ",").dropFirst().first?.count ?? 0
            var quantum = Decimal(1)
            for _ in 0..<places { quantum /= 10 }
            return quantum / 2
        }
        for index in indices {
            let line = lines[index]
            if let row = regexFirst(line, "^Bestand am (" + dekaDay + ") (.+?) (" + dekaNumber + ") (" + dekaNumber + ") (" + dekaNumber + ")$") {
                let value = try dekaAmount(row[3]), shares = decimalValue(try importNumber(row[5], locale: "de"))
                let price = decimalValue(try importNumber(row[4], locale: "de", precision: 10))
                let priceHalf = halfQuantum(row[4]), quantityHalf = halfQuantum(row[5])
                guard price >= 0, price <= 10_000_000_000, shares <= 10_000_000_000,
                      abs(value - price * shares) <= price * quantityHalf + shares * priceHalf
                        + priceHalf * quantityHalf + Decimal(string: "0.005")! else {
                    throw dekaError("The contract fund value contradicts its printed price and quantity.")
                }
                snapshots.append(DekaContractSnapshot(fund: try fund(row[2]), date: try importDate(row[1]),
                    value: value, shares: shares))
            } else if let row = regexFirst(line, movementPattern) {
                let amount = try dekaAmount(row[3]), quantity = decimalValue(try importNumber(row[6], locale: "de"))
                let sale = ["Verkauf", "Verkauf / Tausch", "Zulagenrückforderung", "Depotpreis", "Vertragspreis", "Schädliche Verwendung", "Entgelt Auflösung", "Steuerrückzahlung", "Zulagenrückzahlung"].contains(row[1])
                guard amount > 0, quantity > 0, sale == (row[5] == "-") else {
                    throw dekaError("The contract prints a nonzero movement without a positive, consistently signed quantity. Exact shares are required; rounded zero shares cannot be invented.")
                }
                let price = decimalValue(try importNumber(row[4], locale: "de", precision: 10))
                _ = try importDate(row[7])
                let priceHalf = halfQuantum(row[4]), quantityHalf = halfQuantum(row[6])
                guard price > 0, price <= 10_000_000_000, quantity <= 10_000_000_000,
                      abs(amount - price * quantity) <= price * quantityHalf + quantity * priceHalf
                        + priceHalf * quantityHalf + Decimal(string: "0.005")! else {
                    throw dekaError("The contract amount contradicts its unit price and the precision of the printed quantity.")
                }
                movements.append(DekaContractMovement(index: index, fund: try fund(row[2]), kind: row[1],
                    date: try importDate(row[8]), amount: amount, shares: quantity, sale: sale))
            } else if regexFirst(line, dekaReportDatePair) != nil {
                throw dekaError("The complete contract contains an unverified movement.")
            }
        }
        let totals = indices.compactMap { regexFirst(lines[$0], "^Gesamtbestand des Vertrages am (" + dekaDay + ") (" + dekaNumber + ")$") }
        guard totals.count == 2, let openingDate = snapshots.map(\.date).min(), let closingDate = snapshots.map(\.date).max(),
              openingDate < closingDate, !movements.isEmpty else {
            throw dekaError("Opening and closing contract holdings are not uniquely established.")
        }
        let opening = snapshots.filter { $0.date == openingDate }, closing = snapshots.filter { $0.date == closingDate }
        guard snapshots.count == opening.count + closing.count,
              Set(opening.map(\.fund)).count == opening.count,
              Set(closing.map(\.fund)) == funds && closing.count == funds.count,
              try dekaAmount(totals[0][2]) == opening.reduce(Decimal.zero, { $0 + $1.value }),
              try dekaAmount(totals[1][2]) == closing.reduce(Decimal.zero, { $0 + $1.value }),
              try importDate(totals[0][1]) >= openingDate,
              try importDate(totals[0][1]) <= movements.map(\.date).min()!,
              try importDate(totals[1][1]) == closingDate,
              movements.allSatisfy({ $0.date > openingDate && $0.date <= closingDate }) else {
            throw dekaError("The fund holdings, contract totals or movement dates disagree.")
        }
        // Missing opening fund rows represent zero only when the explicitly printed total
        // is exhausted by the listed, nonnegative opening fund values.
        var balances = Dictionary(uniqueKeysWithValues: funds.map { ($0, Decimal.zero) })
        for snapshot in opening { balances[snapshot.fund] = snapshot.shares }
        let chronological = movements.sorted { $0.date == $1.date ? $0.index < $1.index : $0.date < $1.date }
        for movement in chronological {
            let before = balances[movement.fund]!
            if movement.kind == "Ausschüttung / Kauf aus Ertrag" {
                guard before > 0, movements.filter({ $0.fund == movement.fund && $0.date == movement.date }).count == 1 else {
                    throw dekaError("The contract dividend entitlement is empty or has ambiguous same-day movements.")
                }
                entitlements[movement.index] = decimalString(before)
            }
            let after = before + (movement.sale ? -movement.shares : movement.shares)
            guard after >= 0 else { throw dekaError("A contract movement exceeds its reconstructed holding.") }
            balances[movement.fund] = after
        }
        guard closing.allSatisfy({ balances[$0.fund] == $0.shares }) else {
            throw dekaError("Chronological contract movements do not reproduce every closing fund holding.")
        }
        let switches = Dictionary(grouping: movements.filter { ["Kauf / Tausch", "Verkauf / Tausch"].contains($0.kind) }, by: \.date)
        for pair in switches.values {
            guard pair.count == 2, Set(pair.map(\.fund)).count == 2, pair.filter(\.sale).count == 1,
                  pair[0].amount == pair[1].amount else {
                throw dekaError("A contract switch lacks its equal-valued purchase or sale counterpart.")
            }
            let key = "Deka contract switch \(pair.map(\.index).min()!)"
            for movement in pair { switchKeys[movement.index] = key }
        }
    }
    return (entitlements, switchKeys)
}
