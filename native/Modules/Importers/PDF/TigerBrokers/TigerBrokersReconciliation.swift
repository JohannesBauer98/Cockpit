import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// The wrapped commission layout needs the complete measured USD report so an omitted row
/// or fee cannot turn a partial statement into a successful import.
func tigerReconcileWrappedStatement(_ rows: [String], trades: [TigerBooking], dividends: [TigerBooking],
                                     otherCash: [TigerBooking]) throws {
    guard otherCash.isEmpty, rows.filter({ $0 == "Cash Report" }).count == 1 else {
        throw tigerError("The wrapped purchase requires a complete cash report without unverified additional cash activity.")
    }
    let report = tigerSection(rows, start: "Cash Report", end: ["Trades"])
    let labels = ["Starting Cash", "Commissions", "Platform Fees", "Dividends", "Net Trades (Purchase)",
                  "Settlement Fees", "Withholding Tax", "Ending Cash", "Ending Settled Cash"]
    let number = "-?" + tigerNumber
    var amounts: [String: Decimal] = [:]
    guard report.filter({ $0 == "Currency: USD" }).count == 1 else {
        throw tigerError("The wrapped purchase requires one USD cash report.")
    }
    for label in labels {
        let matches = report.compactMap { regexFirst($0, "^" + NSRegularExpression.escapedPattern(for: label)
                                                     + " (" + number + ") (" + number + ") (0(?:\\.0+)?)$") }
        guard matches.count == 1, try tigerValue(matches[0][1]) == tigerValue(matches[0][2]) else {
            throw tigerError("A cash report component is missing, repeated or disagrees with its securities subtotal.")
        }
        amounts[label] = try tigerValue(matches[0][1])
    }
    for line in report where regexFirst(line, " (" + number + ") (" + number + ") (" + number + ")$") != nil {
        guard labels.contains(where: { line.hasPrefix($0 + " ") }) else {
            throw tigerError("The cash report contains an unverified additional component.")
        }
    }
    guard trades.count == 2, Set(trades.compactMap(\.ticker)).count == 1,
          trades.allSatisfy({ $0.type == "BUY" && $0.units.allSatisfy { $0.type == "FEE" && $0.currency == "USD" } }),
          trades[0].units.count == 3, trades[1].units.count == 2 else {
        throw tigerError("The wrapped statement needs both purchases and their separately printed fees.")
    }
    func unit(_ row: Int, _ index: Int) -> Decimal { decimalValue(trades[row].units[index].amount) }
    let platform = unit(0, 0) + unit(1, 0), commission = unit(0, 1) + unit(1, 1), settlement = unit(0, 2)
    let fees = platform + commission + settlement
    let gross = trades.reduce(Decimal.zero) { $0 + $1.amount } - fees
    let dividendTax = dividends.flatMap(\.units).reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    let dividendNet = dividends.reduce(Decimal.zero) { $0 + $1.amount }
    guard dividends.allSatisfy({ $0.type == "DIVIDENDS" && $0.units.allSatisfy { $0.type == "TAX" && $0.currency == "USD" } }),
          amounts["Commissions"] == -commission, amounts["Platform Fees"] == -platform,
          amounts["Settlement Fees"] == -settlement, amounts["Net Trades (Purchase)"] == -gross,
          amounts["Dividends"] == dividendNet + dividendTax, amounts["Withholding Tax"] == -dividendTax,
          amounts["Starting Cash"]! + dividendNet - gross - fees == amounts["Ending Cash"],
          amounts["Ending Cash"] == amounts["Ending Settled Cash"] else {
        throw tigerError("Purchases, paid dividends, fees and taxes do not reconcile with the USD cash report.")
    }
    let section = tigerSection(rows, start: "Trades", end: ["Holdings"])
    let totals = section.compactMap { regexFirst($0, "^Total (" + tigerNumber + ") 0\\.00 -(" + tigerNumber + ") 0\\.00 0\\.00 USD$") }
    let detail = section.compactMap { regexFirst($0, "^(" + tigerNumber + ") (" + tigerNumber + ") 0\\.00 -(" + tigerNumber + ") 0\\.00 0\\.00 USD$") }
    guard totals.count == 1, detail.count == 1,
          try tigerValue(totals[0][1]) == gross, try tigerValue(totals[0][2]) == fees,
          try tigerValue(detail[0][2]) == gross, try tigerValue(detail[0][3]) == fees,
          try tigerValue(detail[0][1], precision: 8) == trades.reduce(Decimal.zero, { $0 + decimalValue($1.shares) }) else {
        throw tigerError("The purchase quantity, principal and fees disagree with the printed trade totals.")
    }
}
