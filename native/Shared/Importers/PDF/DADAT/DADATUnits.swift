import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

struct DADATExchange {
    let quote: Decimal
    let rate: Decimal
    let foreign: String
    let local: String

    init(quoted: String, foreign: String, local: String) throws {
        let quote = try dadatValue(quoted, precision: 10)
        guard quote > 0, foreign != local else { throw dadatError("Devisenkurs oder Währungspaar ist ungültig.") }
        self.quote = quote
        self.rate = rounded(1 / quote, scale: 10)
        self.foreign = foreign
        self.local = local
    }

    func unit(_ type: String, localAmount: Decimal, foreignAmount: Decimal) -> TransactionUnit {
        TransactionUnit(type: type, amount: decimalString(localAmount), currency: local,
            forexAmount: decimalString(foreignAmount), forexCurrency: foreign, exchangeRate: decimalString(rate))
    }
}

func dadatCharges(
    _ lines: [String], settlement: String, securityCurrency: String, fx: DADATExchange? = nil
) throws -> [TransactionUnit] {
    let taxes = [#"\bQuellensteuer:?"#, #"\bAuslands-KESt:?"#, #"(?<!Auslands-)\bKEST"#, #"\bKapitalertragsteuer"#]
    let fees = [#"\bDADAT Handelsspesen"#, #"(?<!DADAT )\bHandelsspesen"#, #"\bClearing Gebühr"#]
    var result: [TransactionUnit] = []
    for (type, labels) in [("TAX", taxes), ("FEE", fees)] {
        for label in labels {
            let pattern = "(?i)" + label + " +-(" + dadatNumber + ") ([A-Z]{3})(?: |$)"
            guard let charge = try dadatOptional(lines, pattern, label: "Steuer oder Gebühr") else { continue }
            let amount = try dadatValue(charge[1])
            if charge[2] == settlement {
                result.append(TransactionUnit(type: type, amount: decimalString(amount), currency: settlement))
            } else {
                guard let fx, fx.foreign == charge[2] else { throw dadatError("Fremdwährungskosten benötigen einen belegten Kurs.") }
                let local = rounded(amount * fx.rate)
                result.append(securityCurrency == settlement
                    ? TransactionUnit(type: type, amount: decimalString(local), currency: settlement)
                    : fx.unit(type, localAmount: local, foreignAmount: amount))
            }
        }
    }
    return result
}

func dadatUnitTotal(_ units: [TransactionUnit]) -> Decimal {
    units.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
}
