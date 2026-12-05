import Foundation
import PortfolioCore

func runMarketDataFreshnessChecks() throws -> Int {
  var count = 0
  func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    try require(try condition(), message)
    count += 1
  }
  var security = Security(id: "held", name: "Held", currency: "USD", calendar: "nyse",
    feed: "MANUAL", prices: [Price(date: "2026-11-06", value: "100")])
  var document = PortfolioDocument(securities: [security],
    accounts: [Account(id: "cash", name: "Cash", currency: "EUR")],
    portfolios: [Portfolio(id: "portfolio", name: "Portfolio")], transactions: [
      Transaction(id: "buy", ownerType: "portfolio", ownerId: "portfolio", type: "DELIVERY_INBOUND",
        date: "2026-01-02", amount: "100", currency: "USD", shares: "1", securityId: "held")
    ], exchangeRates: [ExchangeRate(date: "2026-11-06", baseCurrency: "EUR", currency: "USD", rate: "1.1")])
  func snapshot(_ date: String = "2026-11-06", today: String = "2026-11-07") throws -> MarketDataFreshness {
    try calculateMarketDataFreshness(document,
      overview: calculateOverview(document, options: OverviewOptions(date: date)), today: today)
  }
  try expect(try snapshot().isCurrent, "Held quotes and required FX are current at the historical valuation date")
  try expect(try snapshot("2026-11-07").isCurrent, "Saturday uses Friday's completed trading session")
  try expect(try snapshot("2026-11-09", today: "2026-11-09").isCurrent,
    "An in-progress Monday does not require an unpublished closing quote")
  try expect(try !snapshot("2026-11-10").isCurrent, "Future valuation dates cannot be reported current")
  document.securities.append(Security(id: "unused", name: "Unused", currency: "CHF"))
  try expect(try snapshot().quotes.count == 1 && snapshot().exchangeRates.count == 1,
    "Unheld securities and unused currencies do not affect the valuation status")
  document.securities[0].prices = [Price(date: "2026-11-04", value: "100")]
  try expect(try snapshot().quotes[0].state == .outdated, "Manual feeds are still checked for old valuation quotes")
  let overviewBefore = try calculateOverview(document, options: OverviewOptions(date: "2026-11-06"))
  document.securities[0].skipsQuoteUpdates = true
  let manual = try snapshot()
  let overviewAfter = try calculateOverview(document, options: OverviewOptions(date: "2026-11-06"))
  try expect(manual.quotes.isEmpty && manual.exchangeRates.count == 1 && manual.isCurrent
    && overviewBefore.holdings == overviewAfter.holdings,
    "Excluding quotes from freshness keeps the manual valuation and required FX")
  document.securities[0].skipsQuoteUpdates = false
  document.securities[0].latest = Price(date: "2026-11-06", value: "105")
  try expect(try snapshot().isCurrent, "The selected latest quote makes the valuation current")
  // PP ignores latest when newer historical prices exist, even if they follow the valuation date.
  document.securities[0].prices.append(Price(date: "2026-11-10", value: "110"))
  try expect(try snapshot().quotes[0].date == "2026-11-04" && !snapshot().isCurrent,
    "Freshness follows PP valuation selection rather than simply the newest eligible quote")
  document.securities[0].prices = []
  document.securities[0].latest = Price(date: "2026-11-10", value: "110")
  try expect(try snapshot().quotes[0].state == .missing,
    "A future-only quote used by PP is not current for the requested valuation")
  document.securities[0].latest = nil
  try expect(try snapshot().quotes[0].state == .missing,
    "A transaction-derived unit price is not evidence of an available market quote")
  document.securities[0] = security
  document.securities[0].prices[0].value = "0"
  try expect(try snapshot().quotes[0].state == .missing, "Zero quotes are not current market data")
  document.securities[0] = security
  document.securities[0].calendar = "unsupported"
  try expect(try snapshot().quotes[0].state == .unknownCalendar,
    "Unknown trading calendars cannot produce a green status")
  document.securities[0] = security
  document.exchangeRates = nil
  try expect(try snapshot().exchangeRates[0].state == .missing, "Missing required FX prevents green")
  document.exchangeRates = [ExchangeRate(date: "2026-11-04", baseCurrency: "USD", currency: "EUR", rate: "0.9")]
  try expect(try snapshot().exchangeRates[0].state == .outdated, "Inverse FX uses the actual series date")
  document.baseCurrency = "CHF"
  document.exchangeRates = [
    ExchangeRate(date: "2026-11-06", baseCurrency: "EUR", currency: "USD", rate: "1.1"),
    ExchangeRate(date: "2026-11-04", baseCurrency: "EUR", currency: "CHF", rate: "0.95")]
  try expect(try snapshot().exchangeRates[0].date == "2026-11-04" && !snapshot().isCurrent,
    "Triangulated FX is only as current as its oldest leg")
  document.exchangeRates?.append(ExchangeRate(date: "2026-11-06", baseCurrency: "USD", currency: "CHF", rate: "0.9"))
  try expect(try snapshot().isCurrent, "The direct conversion path takes priority over an older triangulated leg")
  document.baseCurrency = "EUR"
  security.currency = "EUR"
  security.calendar = "de"
  security.prices = [Price(date: "2026-12-23", value: "100")]
  document.securities[0] = security
  try expect(try snapshot("2026-12-27", today: "2026-12-28").isCurrent,
    "German Christmas holidays and the weekend do not make the last market close stale")
  document.transactions = []
  try expect(try !snapshot().isRequired, "Empty holdings and zero balances need no market data")
  document.accounts[0].currency = "USD"
  document.transactions = [Transaction(id: "deposit", ownerType: "account", ownerId: "cash", type: "DEPOSIT",
    date: "2026-01-02", amount: "10", currency: "USD", shares: "0")]
  document.exchangeRates = nil
  try expect(try snapshot().quotes.isEmpty && snapshot().exchangeRates.count == 1 && !snapshot().isCurrent,
    "Foreign cash balances require FX even without security holdings")
  return count
}

struct MarketDataFreshnessCheckSuite: CheckSuite {
  static let module: CheckModule = .core
  static let name = "core.freshness"
  static func run() async throws -> Int { try runMarketDataFreshnessChecks() }
}
