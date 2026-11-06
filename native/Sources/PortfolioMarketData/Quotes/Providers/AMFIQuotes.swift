// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// AMFI publishes one latest NAV per scheme, identified by either payout or reinvestment ISIN.
/// It is not a historical time-series endpoint. Match the first valid record as PP does.
public func parseAMFIQuotes(_ data: Data, isin: String, currency: String = "INR") throws
  -> QuoteResult
{
  guard currency == "INR" else {
    throw MarketDataError.invalid(
      "AMFI veröffentlicht Fondspreise in INR. Bitte die Wertpapierwährung prüfen.")
  }
  guard isin.range(of: "^[A-Z]{2}[A-Z0-9]{9}[0-9]$", options: .regularExpression) != nil else {
    throw MarketDataError.invalid("Für AMFI fehlt eine gültige ISIN.")
  }
  guard let text = String(data: data, encoding: .utf8) else {
    throw MarketDataError.invalid("AMFI hat keine lesbare NAV-Datei geliefert.")
  }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.calendar = Calendar(identifier: .gregorian)
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "dd-MMM-yyyy"
  format.isLenient = false
  for line in text.components(separatedBy: .newlines) {
    let fields = line.trimmingCharacters(in: .newlines).components(separatedBy: ";")
    guard fields.count >= 8, fields[1] == isin || fields[2] == isin,
      let value = quoteValue(fields[6]), Decimal(string: value)! > 0,
      let date = format.date(from: fields[7]), format.string(from: date) == fields[7]
    else { continue }
    let price = Price(date: quoteDay(date.timeIntervalSince1970), value: value)
    return QuoteResult(
      prices: [price],
      warnings: [
        "AMFI liefert den zuletzt veröffentlichten Fondspreis. Frühere Kurse werden durch wiederholte Abrufe gesammelt."
      ], source: "AMFI India", latestQuote: LatestQuote(price: price, source: "AMFI India"))
  }
  return QuoteResult(
    prices: [], warnings: ["Für diese ISIN enthält die AMFI-Datei keinen gültigen Fondspreis."],
    source: "AMFI India")
}

private actor AMFINAVCache {
  static let shared = AMFINAVCache()
  private var cached: (Date, Data)?
  func data() async throws -> Data {
    if let cached, Date().timeIntervalSince(cached.0) < 60 { return cached.1 }
    // The original www host now redirects to this official AMFI portal. A fixed URL
    // avoids changing the no-redirect policy shared with API-key providers.
    let data = try await latestResponse(
      URL(string: "https://portal.amfiindia.com/spages/NAVAll.txt")!)
    cached = (Date(), data)
    return data
  }
}

func downloadAMFIQuotes(for security: Security) async throws -> QuoteResult {
  guard let isin = security.isin else { throw MarketDataError.invalid("Für AMFI fehlt die ISIN.") }
  guard security.currency == "INR" else {
    throw MarketDataError.invalid("AMFI veröffentlicht Fondspreise ausschließlich in INR.")
  }
  return try parseAMFIQuotes(
    await AMFINAVCache.shared.data(), isin: isin, currency: security.currency)
}
