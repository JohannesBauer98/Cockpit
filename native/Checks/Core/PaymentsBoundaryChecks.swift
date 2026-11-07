import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runPaymentsBoundaryChecks() throws -> Int {
    struct Golden: Decodable {
        struct Matrix: Decodable {
            struct Row: Decodable { let vehicleId: String; let month: String; let amount: String }
            let mode: String; let gross: Bool; let costMethod: String; let rows: [Row]
        }
        let payments: [Matrix]
    }
    let document = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "payments/payments-multidepot-transfer").file("input/payments-multidepot-transfer"), encoding: .utf8))
    let samples: [(String, String?)] = [("transfer", nil), ("source", "27d5c2a5-f5b3-48b0-a94a-a0aa096885d6"), ("destination", "33333333-3333-4333-8333-333333333333")]
    var count = 0
    for (scope, portfolioId) in samples {
        let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: ReferenceCase.resolve("reference/payments-multidepot-\(scope).pp-0.90.0.json")))
        for sample in golden.payments where ["TRADES", "ALL"].contains(sample.mode) {
            let method = sample.costMethod == "FIFO" ? "fifo" : "movingAverage"
            let options = OverviewOptions(date: "2025-12-31", from: "2023-12-31", portfolioId: portfolioId, costMethod: method, includeReferenceAccount: false)
            let result = try calculatePayments(document, options: options, mode: PaymentMode(rawValue: sample.mode)!, gross: sample.gross)
            var actual: [String: Decimal] = [:]
            for row in result.entries {
                guard let amount = row.amount, let value = Decimal(string: amount) else { throw NSError(domain: "Missing payment value", code: 1) }
                actual[row.vehicleId + "|" + String(row.date.prefix(7)), default: 0] += value * 100
            }
            let expected = Dictionary(uniqueKeysWithValues: sample.rows.map { ($0.vehicleId + "|" + $0.month, Decimal(string: $0.amount)!) })
            try require(actual == expected && result.warnings.isEmpty, "PP Payments \(scope) \(sample.mode) \(method) gross=\(sample.gross): \(actual) expected \(expected)")
            count += 1
        }
    }
    let shortDocument = try parsePortfolioXML(String(contentsOf: ReferenceCase(id: "payments/payments-long-then-short").file("input/payments-long-then-short"), encoding: .utf8))
    let shortGolden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: ReferenceCase(id: "payments/payments-long-then-short").file("oracle/payments-long-then-short")))
    for sample in shortGolden.payments where ["TRADES", "ALL"].contains(sample.mode) {
        let method = sample.costMethod == "FIFO" ? "fifo" : "movingAverage"
        let result = try calculatePayments(shortDocument, options: OverviewOptions(date: "2025-12-31", from: "2023-12-31", costMethod: method), mode: PaymentMode(rawValue: sample.mode)!, gross: sample.gross)
        var actual: [String: Decimal] = [:]
        for row in result.entries {
            guard let amount = row.amount, let value = Decimal(string: amount) else { throw NSError(domain: "Missing payment value", code: 1) }
            actual[row.vehicleId + "|" + String(row.date.prefix(7)), default: 0] += value * 100
        }
        let expected = Dictionary(uniqueKeysWithValues: sample.rows.map { ($0.vehicleId + "|" + $0.month, Decimal(string: $0.amount)!) })
        try require(actual == expected, "PP Payments long then short \(sample.mode) \(method)")
        count += 1
    }
    for index in 0...2 {
        let input = "reference/payments-sameday-lot-\(index)"
        let document = try parsePortfolioXML(String(contentsOf: ReferenceCase.resolve(input + ".xml"), encoding: .utf8))
        let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: ReferenceCase.resolve(input + ".pp-0.90.0.json")))
        let original = golden.payments.first { $0.mode == "TRADES" && $0.costMethod == "FIFO" && !$0.gross }!
        let payments = try calculatePayments(document, options: OverviewOptions(date: "2025-12-31", from: "2023-12-31"), mode: .trades, gross: false)
        let value = payments.entries.first?.amount.flatMap { Decimal(string: $0) }
        try require(payments.entries.count == 1 && original.rows.count == 1 && value.map { $0 * 100 } == Decimal(string: original.rows[0].amount), "Original same-day transferred FIFO lot order \(index)")
        count += 1
    }
    return count
}

struct PaymentsBoundaryCheckSuite: CheckSuite {
  static let module: CheckModule = .core
  static let name = "core.paymentsboundary"
  static func run() async throws -> Int { try runPaymentsBoundaryChecks() }
}
