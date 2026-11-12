import ImportKit
import Foundation
import PortfolioCore

// PP 0.90.0 LatestSecurityPrice: high/low use quote scale, volume is unscaled.
// -1 alone means NOT_AVAILABLE; absent legacy XML fields have Java's zero default.
func parseLatestDetails(_ node: XMLNodeModel?) throws -> LatestQuoteDetails? {
    guard let node else { return nil }
    func value(_ field: String, quote: Bool) throws -> String? {
        let raw = node.value(field) ?? "0"
        guard let number = Int64(raw), !quote || number >= -1 else { throw PortfolioIOError.invalid("Ungültiges aktuelles Kursfeld: \(field)") }
        if number == -1 { return nil }
        return try quote ? scaled(raw, exponent: -8) : String(number)
    }
    return try LatestQuoteDetails(high: value("high", quote: true), low: value("low", quote: true), volume: value("volume", quote: false))
}

func writeLatestDetails(_ details: LatestQuoteDetails?, node: XMLNodeModel) throws {
    let details = details ?? LatestQuoteDetails()
    for (field, input, quote) in [("high", details.high, true), ("low", details.low, true), ("volume", details.volume, false)] {
        let raw = try input.map { quote ? try scaledInteger($0, exponent: 8) : $0 } ?? "-1"
        guard let integer = Int64(raw), input == nil || (quote ? integer >= 0 : integer != -1) else { throw PortfolioIOError.invalid("Ungültiges aktuelles Kursfeld: \(field)") }
        node.set(field, String(integer))
    }
}
