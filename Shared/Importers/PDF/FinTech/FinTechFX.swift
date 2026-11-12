import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 ExtrExchangeRate: original-rate money conversion, separately rounded stored inverse.
import Foundation
import PortfolioCore

struct FinTechFX {
    let quoted: Decimal
    let inverse: String

    init(_ text: String) throws {
        guard regexFirst(text, "^[0-9.]+(?:,[0-9]{1,10})?$") != nil else { throw PortfolioIOError.invalid("Flatex: Wechselkurspräzision nicht unterstützt") }
        quoted = decimalValue(try importNumber(text, locale: "de", precision: 10))
        guard quoted >= Decimal(string: "0.000001")!, quoted <= 1_000_000 else {
            throw PortfolioIOError.invalid("Flatex: Wechselkurs außerhalb des geprüften Zahlenbereichs")
        }
        let value = 1 / quoted, lower = rounded(value, scale: 10, mode: .down)
        // HALF_DOWN: an exact midpoint stays at the smaller positive value.
        let roundedInverse = value - lower <= Decimal(string: "0.00000000005")! ? lower : lower + Decimal(string: "0.0000000001")!
        let parts = decimalString(roundedInverse).split(separator: ".", omittingEmptySubsequences: false)
        inverse = String(parts[0]) + "." + (parts.count == 2 ? String(parts[1]) : "").padding(toLength: 10, withPad: "0", startingAt: 0)
    }

    func euro(_ usd: String) throws -> String {
        let minor = try checked(usd) * 100 / quoted
        guard minor != 0 else { return "0" }
        var normalized = minor, order = 0
        while normalized >= 10 { normalized /= 10; order += 1 }
        while normalized < 1 { normalized *= 10; order -= 1 }
        return decimalString(rounded(rounded(minor, scale: 9 - order), scale: 0) / 100)
    }

    func dollars(_ eur: String) throws -> String { decimalString(rounded(try checked(eur) * quoted)) }

    private func checked(_ value: String) throws -> Decimal {
        let amount = decimalValue(value)
        guard amount >= 0, amount <= 1_000_000_000_000 else { throw PortfolioIOError.invalid("Flatex: FX-Betrag außerhalb des geprüften Zahlenbereichs") }
        return amount
    }
}
