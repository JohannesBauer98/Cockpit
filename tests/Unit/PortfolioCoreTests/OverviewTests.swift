import XCTest

@testable import PortfolioCore

final class OverviewTests: XCTestCase {
  private func synthetic() -> PortfolioDocument {
    let security = Security(
      id: "s", name: "Equity", currency: "EUR",
      prices: [
        Price(date: "2025-01-01", value: "100"), Price(date: "2025-06-30", value: "125.125"),
      ])
    let account = Account(id: "a", name: "Cash", currency: "EUR")
    let portfolio = Portfolio(id: "p", name: "Brokerage", referenceAccountId: account.id)
    func transaction(
      _ id: String, _ owner: String, _ type: String, _ date: String, _ amount: String,
      _ shares: String = "0", _ securityId: String? = nil
    ) -> Transaction {
      Transaction(
        id: id, ownerType: owner, ownerId: owner == "account" ? account.id : portfolio.id,
        type: type, date: date, amount: amount, currency: "EUR", shares: shares,
        securityId: securityId)
    }

    var purchase = transaction(
      "p1", "portfolio", "BUY", "2025-01-02T10:00", "1005", "10", security.id)
    purchase.units = [TransactionUnit(type: "FEE", amount: "5", currency: "EUR")]
    return PortfolioDocument(
      securities: [security], accounts: [account], portfolios: [portfolio],
      transactions: [
        transaction("a1", "account", "DEPOSIT", "2025-01-01T00:00", "2000"),
        transaction("a2", "account", "BUY", "2025-01-02T10:00", "1005", "10", security.id),
        transaction("a3", "account", "SELL", "2025-05-01T10:00", "300", "2.5", security.id),
        transaction("a4", "account", "DIVIDENDS", "2025-06-01T10:00", "12.34", "0", security.id),
        transaction("a5", "account", "FEES", "2025-06-02T10:00", "1.23"),
        purchase,
        transaction("p2", "portfolio", "SELL", "2025-05-01T10:00", "300", "2.5", security.id),
      ])
  }

  func testPPReferenceValuationAndPerformance() throws {
    let result = try calculateOverview(
      synthetic(), options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
    XCTAssertEqual(result.totalValue, "2244.55")
    XCTAssertEqual(result.balances.first?.balance, "1306.11")
    XCTAssertEqual(result.holdings.first?.shares, "7.5")
    XCTAssertEqual(result.holdings.first?.value, "938.44")
    XCTAssertEqual(result.holdings.first?.costBasis, "753.75")
    XCTAssertEqual(try XCTUnwrap(result.irr), 26.35435760737739, accuracy: 0.00000001)
    XCTAssertEqual(try XCTUnwrap(result.twr), 12.2275, accuracy: 0.00000001)
  }
  func testMissingFXNeverInventsRate() throws {
    let d = PortfolioDocument(
      accounts: [Account(id: "a", name: "USD", currency: "USD")],
      transactions: [
        Transaction(
          id: "x", ownerType: "account", ownerId: "a", type: "DEPOSIT", date: "2025-01-02T00:00",
          amount: "120", currency: "USD", shares: "0")
      ])
    let x = try calculateOverview(d, options: OverviewOptions(date: "2025-01-10"))
    XCTAssertNil(x.totalValue)
    XCTAssertFalse(x.warnings.isEmpty)
  }
  func testHistoricalFX() throws {
    let d = PortfolioDocument(
      accounts: [Account(id: "a", name: "USD", currency: "USD")],
      transactions: [
        Transaction(
          id: "x", ownerType: "account", ownerId: "a", type: "DEPOSIT", date: "2025-01-02T00:00",
          amount: "120", currency: "USD", shares: "0")
      ],
      exchangeRates: [
        ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
        ExchangeRate(date: "2025-01-20", baseCurrency: "EUR", currency: "USD", rate: "1.5"),
      ])
    let x = try calculateOverview(d, options: OverviewOptions(date: "2025-01-10"))
    XCTAssertEqual(x.totalValue, "100")
  }
  func testFIFOTransfersCarryBasis() throws {
    let d = PortfolioDocument(
      securities: [
        Security(
          id: "s", name: "A", currency: "EUR", prices: [Price(date: "2024-01-01", value: "20")])
      ], portfolios: [Portfolio(id: "p", name: "A"), Portfolio(id: "q", name: "B")],
      transactions: [
        Transaction(
          id: "buy", ownerType: "portfolio", ownerId: "p", type: "BUY", date: "2024-01-01T00:00",
          amount: "100", currency: "EUR", shares: "10", securityId: "s"),
        Transaction(
          id: "in", ownerType: "portfolio", ownerId: "q", type: "TRANSFER_IN",
          date: "2024-01-02T00:00", amount: "50", currency: "EUR", shares: "5", securityId: "s",
          crossEntryId: "g"),
        Transaction(
          id: "out", ownerType: "portfolio", ownerId: "p", type: "TRANSFER_OUT",
          date: "2024-01-02T00:00", amount: "50", currency: "EUR", shares: "5", securityId: "s",
          crossEntryId: "g"),
      ])
    let x = try calculateOverview(d, options: OverviewOptions(date: "2024-01-10", portfolioId: "q"))
    XCTAssertEqual(x.holdings.first?.costBasis, "50")
    XCTAssertEqual(x.holdings.first?.value, "100")
  }
}
