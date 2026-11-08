import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData

struct IndexCurrencyRepairCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.indexcurrency"
  static func run() async throws -> Int {
    var count = 0
    func expect(_ value: Bool, _ message: String) throws { try require(value, message); count += 1 }
    let body = Data(#"{"chart":{"result":[{"meta":{"currency":"USD","regularMarketTime":1736121600,"exchangeTimezoneName":"UTC","regularMarketPrice":130,"regularMarketDayHigh":143,"regularMarketDayLow":0,"regularMarketVolume":123},"timestamp":[1735776000,1736121600],"indicators":{"quote":[{"close":[120,130]}]}}]}}"#.utf8)
    for latest in [false, true] {
      do {
        if latest { _ = try parseYahooLatestQuote(body, currency: "EUR") }
        else { _ = try parseYahooQuotes(body, currency: "EUR") }
        throw CheckFailure(description: "Yahoo USD/EUR conflict was accepted")
      } catch let error as QuoteCurrencyConflict {
        try expect(error == QuoteCurrencyConflict(provider: "Yahoo", quoted: "USD", expected: "EUR"),
          "Both paths expose structured currency conflicts")
      }
    }
    let security = Security(id: "index", name: "S&P 500", currency: "EUR", ticker: "^GSPC",
      feed: "YAHOO", note: "Preserve metadata", feedProperties: ["custom-feed-option": "unchanged"], prices: [Price(date: "2025-01-02", value: "100")],
      latest: Price(date: "2025-01-06", value: "100"),
      latestDetails: .init(high: "110", low: "0", volume: "123"))
    let doc = PortfolioDocument(securities: [security], exchangeRates: [
      ExchangeRate(date: "2025-01-02", baseCurrency: "EUR", currency: "USD", rate: "1.2"),
      ExchangeRate(date: "2025-01-06", baseCurrency: "EUR", currency: "USD", rate: "1.3")])
    func repair(_ treatment: IndexQuoteTreatment, _ document: PortfolioDocument = doc,
      history: QuoteResult? = nil, latest: LatestQuote? = nil) throws -> PortfolioDocument {
      try repairingYahooIndexCurrency(in: document, securityId: "index", treatment: treatment,
        history: history, latest: latest, asOf: "2025-01-06")
    }
    let retained = try repair(.alreadyUSD)
    try expect(retained.securities[0].currency == "USD" && retained.securities[0].prices == security.prices,
      "Explicit USD confirmation changes metadata without FX")
    var decimalText = doc
    decimalText.securities[0].prices[0].value = "100.00000000"
    let confirmed = try repair(.alreadyUSD, decimalText)
    try expect(confirmed.securities[0].prices[0].value == "100.00000000",
      "Confirming USD preserves the stored decimal representation exactly")
    let converted = try repair(.convert)
    try expect(converted.securities[0].prices[0].value == "120" && converted.securities[0].latest?.value == "130",
      "Explicit configured-currency confirmation converts once")
    var expected = security
    expected.currency = "USD"
    expected.prices[0].value = "120"
    expected.latest?.value = "130"
    expected.latestDetails?.high = "143"
    try expect(converted.securities[0] == expected && converted.transactions == doc.transactions,
      "Only prices and currency change; metadata and IDs survive")
    do { _ = try repair(.convert, converted); throw CheckFailure(description: "Double conversion accepted") }
    catch IndexCurrencyRepairError.unavailable { count += 1 }
    let history = try parseYahooQuotes(body, currency: "USD")
    let latest = try parseYahooLatestQuote(body, currency: "USD")!
    let reloaded = try repair(.reload, history: history, latest: latest)
    try expect(reloaded.securities[0].prices == history.prices && reloaded.securities[0].latest == latest.price,
      "Reload replaces old values, including overlapping dates")
    for invalid in [QuoteResult(prices: [], source: "fixture"),
      QuoteResult(prices: history.prices, warnings: ["partial"], source: "fixture"),
      QuoteResult(prices: [history.prices.last!], source: "fixture"),
      QuoteResult(prices: history.prices + [history.prices[0]], source: "fixture")] {
      do { _ = try repair(.reload, history: invalid, latest: latest); throw CheckFailure(description: "Partial replacement accepted") }
      catch IndexCurrencyRepairError.incomplete { count += 1 }
    }
    var gap = doc
    gap.securities[0].prices.append(Price(date: "2025-01-03", value: "101"))
    do { _ = try repair(.reload, gap, history: history, latest: latest)
      throw CheckFailure(description: "Internal hole in replacement history accepted")
    } catch IndexCurrencyRepairError.incomplete { count += 1 }
    var noFX = doc
    noFX.exchangeRates = nil
    do { _ = try repair(.convert, noFX); throw CheckFailure(description: "Missing FX accepted") }
    catch QuoteCurrencyConversionError.missingRate { count += 1 }
    for ticker in ["BTC-EUR", "^DJI", "AAPL"] {
      var other = doc
      other.securities[0].ticker = ticker
      try expect(!canRepairYahooIndexCurrency(other.securities[0], in: other), "Unreviewed ticker excluded")
    }
    for change in 0..<4 {
      var other = doc
      switch change {
      case 0: other.securities[0].feed = "KRAKEN"
      case 1: other.securities[0].latestFeed = "GENERIC-JSON"
      case 2: other.securities[0].feedProperties = ["TICKER-SYMBOL-LATEST": "OTHER"]
      default: other.transactions = [Transaction(id: "booked", ownerType: "portfolio", ownerId: "p",
        type: "DELIVERY_INBOUND", date: "2025-01-02", amount: "100", currency: "EUR", shares: "1", securityId: "index")]
      }
      try expect(!canRepairYahooIndexCurrency(other.securities[0], in: other), "Unsafe repair scope excluded")
    }
    var ndx = doc
    ndx.securities[0].ticker = "^NDX"
    ndx.securities[0].feed = "YAHOO-ADJUSTEDCLOSE"
    try expect(canRepairYahooIndexCurrency(ndx.securities[0], in: ndx), "NASDAQ adjusted feed is supported")
    let xml = try exportPortfolioXML(converted)
    let roundtrip = try parsePortfolioXML(xml)
    try expect(roundtrip.securities[0].id == "index" && roundtrip.securities[0].currency == "USD"
      && roundtrip.securities[0].prices == converted.securities[0].prices
      && roundtrip.securities[0].note == "Preserve metadata",
      "Corrected quotes and identity survive PP XML interchange")
    try expect(doc.securities[0] == security, "Every preview leaves its input unchanged")
    return count
  }
}
