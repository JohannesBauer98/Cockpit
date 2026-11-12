// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// Both providers use UTC candle-open timestamps and PP's legacy signed 32-bit volume.
/// Reject malformed responses before converting timestamps to Foundation dates.
private func exchangeRows(_ data: Data, provider: String) throws -> [[Any]] {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [Any] else {
    throw MarketDataError.invalid("\(provider) hat keine Tageskurse geliefert.")
  }
  guard !root.isEmpty else { return [] }
  let rows = root.first is [Any] ? root : [root]
  return try rows.map { element in
    guard let row = element as? [Any], row.count >= 6,
      let raw = quoteDecimal(row[0]), raw >= 0, raw <= 253_402_300_799_999,
      raw == Decimal(NSDecimalNumber(decimal: raw).int64Value),
      [2, 3, 4].allSatisfy({ quoteValue(row[$0]) != nil }),
      quoteDecimal(row[5]) != nil
    else { throw MarketDataError.invalid("\(provider) liefert eine ungültige Tageskurszeile.") }
    return row
  }
}

public func parseBitfinexQuotes(_ data: Data) throws -> QuoteResult {
  let rows = try exchangeRows(data, provider: "Bitfinex")
  // Bitfinex: MTS, OPEN, CLOSE, HIGH, LOW, VOLUME. Binance/MEXC: OPEN, HIGH, LOW, CLOSE.
  let converted = rows.map { [$0[0], $0[1], $0[3], $0[4], $0[2], $0[5]] }
  var result = try parseBinanceQuotes(JSONSerialization.data(withJSONObject: converted))
  result.source = "Bitfinex"
  result.latestQuote?.source = result.source
  return result
}

public func parseMEXCQuotes(_ data: Data) throws -> QuoteResult {
  let rows = try exchangeRows(data, provider: "MEXC")
  var result = try parseBinanceQuotes(JSONSerialization.data(withJSONObject: rows))
  result.source = "MEXC"
  result.latestQuote?.source = result.source
  return result
}

func downloadExchangeQuotes(for security: Security, from: String) async throws -> QuoteResult {
  let bitfinex = security.feed == "BITFINEX"
  let provider = bitfinex ? "Bitfinex" : "MEXC"
  guard ["BITFINEX", "MEXC"].contains(security.feed ?? ""),
    let ticker = security.ticker,
    ticker.range(of: bitfinex ? "^[A-Za-z0-9:]+$" : "^[A-Z0-9_]+$", options: .regularExpression)
      != nil
  else { throw MarketDataError.invalid("Für \(provider) fehlt ein gültiges Handelspaar.") }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  guard let requested = format.date(from: from), format.string(from: requested) == from else {
    throw MarketDataError.invalid("Ungültiger Beginn der \(provider)-Kurshistorie.")
  }
  let today = quoteDay(Date().timeIntervalSince1970, timeZone: .current)
  var url: URLComponents
  if bitfinex {
    url = URLComponents(string: "https://api-pub.bitfinex.com")!
    url.path = "/v2/candles/trade:1D:t" + ticker + (from == today ? "/last" : "/hist")
    // PP 0.90 passes seconds to an API expecting milliseconds. Use the documented unit;
    // the returned daily candle prices still follow its parser exactly.
    url.queryItems = [
      .init(name: "limit", value: "1000"),
      .init(name: "start", value: String(Int64(requested.timeIntervalSince1970 * 1000))),
    ]
  } else {
    let oldest = format.date(from: today)!.addingTimeInterval(-499 * 86400)
    let start = security.prices.isEmpty ? max(requested, oldest) : requested
    url = URLComponents(string: "https://api.mexc.com/api/v3/klines")!
    url.queryItems = [
      .init(name: "symbol", value: ticker), .init(name: "interval", value: "1d"),
      .init(name: "startTime", value: String(Int64(start.timeIntervalSince1970 * 1000))),
      .init(name: "limit", value: "500"),
    ]
  }
  let data = try await latestResponse(url.url!)
  var result = try bitfinex ? parseBitfinexQuotes(data) : parseMEXCQuotes(data)
  let limit = bitfinex ? 1000 : 500
  if result.prices.count == limit {
    result.warnings.append(
      "\(provider) liefert höchstens \(limit) Tageskurse pro Abruf. Die Kurshistorie kann unvollständig sein."
    )
  }
  return result
}
