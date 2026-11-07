import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runIBFlexCategoriesChecks() throws -> Int {
    struct Golden: Decodable {
        struct Case: Decodable {
            struct Entry: Decodable {
                var type: String; var date: String; var currency: String; var amount: String
                var shares: String; var fees: String; var taxes: String; var isin: String?
            }
            var file: String; var transactions: [Entry]; var errors: [String]
        }
        var cases: [Case]
    }
    let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: ReferenceCase(id: "flex/ibflex-trade-categories").file("oracle/ibflex-trade-categories")))
    var count = 0
    let context = ImportContext(accountId: "a", portfolioId: "p", baseCurrency: "EUR")
    func scaled(_ value: String, factor: Decimal) -> String {
        NSDecimalNumber(decimal: Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))! * factor).stringValue
    }
    for sample in golden.cases {
        let text = try String(contentsOf: ReferenceCase.resolve("reference/ibflex-trade-categories/" + sample.file), encoding: .utf8)
        let result = parseIBFlexXML(text, context: context)
        let trades = result.transactions.filter { $0.ownerType == "portfolio" && $0.type == "BUY" }
        let expected = sample.transactions.filter { $0.type == "BUY" }
        try require(!expected.isEmpty && trades.count == expected.count && sample.errors.isEmpty && result.errors.isEmpty, "IB category original trade count: \(sample.file)")
        count += 1
        for (trade, original) in zip(trades, expected) {
            let security = result.securities.first { $0.id == trade.securityId }
            let fee = trade.units.first { $0.type == "FEE" }?.amount ?? "0"
            let tax = trade.units.first { $0.type == "TAX" }?.amount ?? "0"
            try require(trade.currency == original.currency && scaled(trade.amount, factor: 100) == original.amount && scaled(trade.shares, factor: 100_000_000) == original.shares && scaled(fee, factor: 100) == original.fees && scaled(tax, factor: 100) == original.taxes && trade.date == original.date && security?.isin == original.isin, "PP IB transaction values: \(sample.file)")
            count += 1
            let peer = result.transactions.first { $0.ownerType == "account" && $0.crossEntryId == trade.crossEntryId }
            try require(peer?.amount == trade.amount && peer?.shares == "0" && peer?.units.isEmpty == true, "IB linked account transfer \(sample.file)")
            count += 1
        }
    }
    return count
}

struct IBFlexCategoriesCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.flex.ibflexcategories"
  static func run() async throws -> Int { try runIBFlexCategoriesChecks() }
}
