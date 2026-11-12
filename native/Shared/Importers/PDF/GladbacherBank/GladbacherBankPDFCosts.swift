import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Tax and fee rules for Gladbacher Bank.
import Foundation
import PortfolioCore

func gladCosts(
    _ text: String, currency: String, rate: GladRate?, securityCurrency: String
) throws -> (units: [TransactionUnit], flatCreditable: Decimal?) {
    func unit(_ label: String, amount: Decimal, source: String, type: String) throws -> TransactionUnit {
        if source == currency {
            return TransactionUnit(type: type, amount: decimalString(amount), currency: currency)
        }
        guard let rate, source == rate.foreign else {
            throw gladInvalid("Fremdwährung für \(label) hat keinen belegten Devisenkurs.")
        }
        let converted = rounded(amount / rate.value)
        if securityCurrency == currency {
            return TransactionUnit(type: type, amount: decimalString(converted), currency: currency)
        }
        return rate.unit(type: type, amount: converted, foreignAmount: amount)
    }

    func percentage(_ label: String, debit: Bool) throws -> TransactionUnit? {
        let pattern = "^\(label) (\(gladNumber)) *% auf (\(gladNumber)) ([A-Z]{3}) (\(gladNumber))\(debit ? "-" : "") ([A-Z]{3})$"
        guard let row = try gladOptional(text, pattern, label) else {
            if debit, !gladMatches(text, "^\(label) ").isEmpty {
                throw gladInvalid("Steuerposition \(label) ist unvollständig.")
            }
            return nil
        }
        let percent = try gladDecimal(row[1], precision: 8)
        let basis = try gladDecimal(row[2])
        let amount = try gladDecimal(row[4])
        var expected = basis * percent / 100
        if row[3] != row[5] {
            guard let rate, row[3] == rate.foreign, row[5] == currency else {
                throw gladInvalid("Steuerbemessungsgrundlage hat keine belegte Währungsumrechnung.")
            }
            expected /= rate.value
        }
        guard percent <= 100, abs(rounded(expected) - amount) <= gladCent else {
            throw gladInvalid("Steuersatz und Steuerbetrag widersprechen einander.")
        }
        return try unit(label, amount: amount, source: row[5], type: "TAX")
    }

    var units = try ["Kapitalertragss?teuer", "Solidaritätszuschlag", "Kirchensteuer"].compactMap {
        try percentage($0, debit: true)
    }
    let withheld = try percentage("Einbehaltene Quellensteuer", debit: true)
    let credit = try percentage("Anrechenbare Quellensteuer", debit: false)
    let flat = try gladOptional(
        text, "^Anrechenbare Quellensteuer (\(gladNumber))- ([A-Z]{3})$", "Anrechenbare Quellensteuer")
    let flatUnit = try flat.map {
        try unit("anrechenbare Quellensteuer", amount: gladDecimal($0[1]), source: $0[2], type: "TAX")
    }
    let count = (credit == nil ? 0 : 1) + (flat == nil ? 0 : 1)
    guard gladMatches(text, #"^Anrechenbare Quellensteuer "#).count == count,
          withheld != nil || count <= 1 else {
        throw gladInvalid("Anrechenbare Quellensteuer ist unvollständig oder mehrdeutig.")
    }
    if let withheld {
        units.append(withheld)
    } else if let credit = flatUnit ?? credit {
        units.append(credit)
    }
    units += try ["Provision", "Übertragungs-/Liefergebühr"].compactMap { label in
        guard !gladMatches(text, "^\(label) ").isEmpty else { return nil }
        let row = try gladOne(text, "^\(label) (\(gladNumber))- ([A-Z]{3})$", label)
        return try unit(label, amount: gladDecimal(row[1]), source: row[2], type: "FEE")
    }
    let flatCreditable = withheld == nil ? flatUnit.map { decimalValue($0.amount) } : nil
    return (units, flatCreditable)
}
