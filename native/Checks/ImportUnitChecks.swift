import Foundation
import PortfolioCore

/// Vergleicht fachlich gleichartige Units aggregiert; die Aufteilung pro Steuerlabel
/// ist kein Bestandteil des PP-Unit-Modells. Forex und Kurse bleiben getrennt.
func canonicalImportUnits(_ units: [[String: Any]]) -> String {
    func decimal(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
    func str(_ d: Decimal) -> String { NSDecimalNumber(decimal: d).stringValue }
    var aggregate: [String: (Decimal, Decimal)] = [:]
    for unit in units {
        let amount = decimal(unit["amount"] as? String ?? "0"), forex = decimal(unit["forexAmount"] as? String ?? "0")
        if amount == 0 && forex == 0 { continue }
        let rate = (unit["exchangeRate"] as? String).map { str(decimal($0)) } ?? ""
        let key = [unit["type"] as? String ?? "", unit["currency"] as? String ?? "", unit["forexCurrency"] as? String ?? "", rate].joined(separator: "|")
        let old = aggregate[key] ?? (0, 0); aggregate[key] = (old.0 + amount, old.1 + forex)
    }
    return aggregate.keys.sorted().map { "\($0)=\(str(aggregate[$0]!.0));\(str(aggregate[$0]!.1))" }.joined(separator: "/")
}
func originalScaleImportUnits(_ tx: Transaction) -> [[String: Any]] {
    func money(_ s: String) -> String { NSDecimalNumber(decimal: Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! * 100).stringValue }
    return tx.units.map { unit in
        var row: [String: Any] = ["type": unit.type, "currency": unit.currency, "amount": money(unit.amount)]
        row["forexAmount"] = unit.forexAmount.map(money); row["forexCurrency"] = unit.forexCurrency; row["exchangeRate"] = unit.exchangeRate
        return row
    }
}
