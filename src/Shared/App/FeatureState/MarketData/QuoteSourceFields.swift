import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import PortfolioMarketData

func optionalQuoteField(_ value: String) -> String? {
  let value = WorkbenchFormat.trimmed(value)
  return value.isEmpty ? nil : value
}

package let quoteProviders: [(String, String)] = [
  ("MANUAL", L10n.text("Manual")), ("YAHOO", "Yahoo Finance"),
  ("YAHOO-ADJUSTEDCLOSE", L10n.text("Yahoo Finance (Adjusted)")),
  ("KRAKEN", "Kraken"), ("COINGECKO", "CoinGecko"),
  ("GENERIC_HTML_TABLE", L10n.text("HTML Quote Table")),
  ("PP", "Portfolio Performance"), ("GENERIC-JSON", L10n.text("JSON Quote Source")),
  ("ALPHAVANTAGE", "Alpha Vantage"), ("EODHISTORICALDATA", "EOD Historical Data"),
  ("BINANCE", "Binance"), ("BINANCEUSDSMFUTURE", "Binance USD-M Futures"),
  ("BITFINEX", "Bitfinex"), ("MEXC", "MEXC"),
  ("MFAPI", L10n.text("MFAPI (Indian Funds)")), ("TWELVEDATA", "Twelve Data"),
  ("AMFIINDIA", "AMFI India"),
  ("ECBSDW", L10n.text("ECB Data Portal")),
  ("EUROSTATHICP", L10n.text("Eurostat Consumer Price Index")),
  ("CREDITSUISSE_HTML_TABLE", "Credit Suisse NAV"), ("SIFTING", "Sifting"),
  ("LEEWAY", "Leeway"),
  ("FINNHUB-CANDLE", "Finnhub"), (QuandlQuoteDraft.feed, "Nasdaq Data Link (Quandl)"),
]

package let requiredQuoteKeys: Set<String> = [
  "ALPHAVANTAGE", "EODHISTORICALDATA", "TWELVEDATA", "SIFTING", "LEEWAY", "FINNHUB-CANDLE",
  QuandlQuoteDraft.feed,
]

package let siftingAssetClasses = [
  ("stocks", L10n.text("Stocks")), ("forex", L10n.text("Foreign Exchange")),
  ("crypto", L10n.text("Cryptocurrencies")),
  ("commodities", L10n.text("Commodities")),
]

package let quotePairExamples = [
  "BINANCE": "BTCUSDT", "BINANCEUSDSMFUTURE": "BTCUSDT", "BITFINEX": "BTCUSD", "MEXC": "BTCUSDT",
]

package let latestQuoteProviders = quoteProviders.filter {
  !["ECBSDW", "EUROSTATHICP"].contains($0.0)
}

package let latestJSONLabels: [(String, String)] = [
  ("HIGH", L10n.text("Path to Daily High")), ("LOW", L10n.text("Path to Daily Low")),
  ("VOLUME", L10n.text("Path to Volume")),
  ("DATE-FORMAT", L10n.text("Date Format")), ("DATE-TIMEZONE", L10n.text("Time Zone")),
  ("DATE-LOCALE", L10n.text("Locale")), ("FACTOR", L10n.text("Price Factor")),
]

package let marketCalendars: [(String, String)] = [
  ("default", L10n.text("Default")), ("minimum", L10n.text("Weekends")), ("TARGET2", "TARGET2"),
  ("de", L10n.text("Germany")), ("nyse", "New York Stock Exchange"), ("euronext", "Euronext"),
  ("six", "SIX Swiss Exchange"), ("asx", "Australian Securities Exchange"),
  ("lse", "London Stock Exchange"), ("sse", "Shanghai Stock Exchange"),
  ("tsx", "Toronto Stock Exchange"), ("empty", L10n.text("Every Day")),
  ("first-of-the-month", L10n.text("First Day of the Month")),
]

package func displayedColumn(_ raw: String?) -> String {
  guard let raw, let index = Int(raw), index >= 0, index < Int.max else { return "" }
  return String(index + 1)
}

package func storedColumn(_ raw: String, label: String) throws -> String? {
  guard let value = optionalQuoteField(raw) else { return nil }
  guard let index = Int(value), (1...512).contains(index) else {
    throw ViewInputError(L10n.text("%@: Enter a column number from 1 to 512.", label))
  }
  return String(index - 1)
}

package let discontinuedPortfolioReportFeed = "PORTFOLIO-REPORT"

package func quoteProviderTitle(_ feed: String) -> String {
  if feed == discontinuedPortfolioReportFeed {
    return L10n.text("Portfolio Report (discontinued since 20 November 2025)")
  }
  return quoteProviders.first { $0.0 == feed }?.1 ?? L10n.text("Imported source %@", feed)
}

package func canUpdateHistoricalQuotes(_ security: Security) -> Bool {
  guard !security.skipsQuoteUpdates, let feed = security.feed, feed != "MANUAL" else { return false }
  return quoteProviders.contains { $0.0 == feed }
}

package func canUpdateLatestQuote(_ security: Security) -> Bool {
  let feed = latestQuoteFeed(for: security)
  return !security.skipsQuoteUpdates && canRequestLatestQuote(for: security)
    && latestQuoteProviders.contains { $0.0 == feed }
}
