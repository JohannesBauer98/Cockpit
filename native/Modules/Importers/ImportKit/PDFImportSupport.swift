// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

package let pdfNumber = "[+-]?[0-9.]+(?:,[0-9]+)?"
package let pdfDay = "(?:[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}|[0-9]{4}-[0-9]{2}-[0-9]{2})"
package func pdfMatch(_ text: String, _ pattern: String, _ label: String, last: Bool = false) throws -> [String] {
    let matches = regexMatches(text, pattern, options: [.anchorsMatchLines])
    guard let match = last ? matches.last : matches.first else { throw PortfolioIOError.invalid("\(label) wurde nicht eindeutig erkannt") }; return match
}
package func pdfAmount(_ text: String) throws -> String { decimalString(rounded(abs(decimalValue(try importNumber(text, locale: "de"))))) }
package func pdfISIN(_ text: String) throws -> String {
    let ids = Set(regexMatches(text, "\\b[A-Z]{2}[A-Z0-9]{9}[0-9]\\b").map { $0[0] })
    guard ids.count == 1 else { throw PortfolioIOError.invalid("Genau eine ISIN erwartet, \(ids.count) erkannt") }; return ids.first!
}
// Matches ExtractorUtils.fixGrossValue and the rounding tolerance of Transaction.Unit.
package func adjustedPDFGrossUnit(_ unit: TransactionUnit, gross: String) -> TransactionUnit {
    var result = unit; result.amount = gross
    guard let foreign = unit.forexAmount, let rate = unit.exchangeRate else { return result }
    let amount = decimalValue(gross) * 100, forex = decimalValue(foreign) * 100, exchange = decimalValue(rate)
    guard exchange > 0 else { return result }
    let lower = rounded((exchange - Decimal(string: "0.003")!) * forex, scale: 0), upper = rounded((exchange + Decimal(string: "0.003")!) * forex, scale: 0)
    let reverseLower = rounded((amount - 1) / exchange, scale: 0, mode: .bankers), reverseUpper = rounded((amount + 1) / exchange, scale: 0, mode: .bankers)
    if !(lower...upper).contains(amount) && !(reverseLower...reverseUpper).contains(forex) { result.forexAmount = decimalString(rounded(amount / exchange, scale: 0, mode: .bankers) / 100) }
    return result
}
