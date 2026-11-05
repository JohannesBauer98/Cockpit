// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

public func creditSuisseQuoteURL(_ original: String) throws -> String {
  guard original.hasPrefix("https://amfunds.credit") else { return original }
  guard let range = original.range(of: "CH[A-Z0-9]{9}[0-9]", options: .regularExpression) else {
    throw MarketDataError.invalid(
      "Die ältere Credit-Suisse-Adresse enthält keine gültige Fonds-ISIN.")
  }
  return "https://am.credit-suisse.com/content/dam/fund-related-documents/nav-history/NAVHistory_"
    + original[range] + ".csv"
}

public func parseCreditSuisseQuotes(_ data: Data, currency: String) throws -> QuoteResult {
  guard let text = String(data: data, encoding: .utf8) else {
    throw MarketDataError.invalid("Die Fondsquelle liefert keine lesbare CSV-Datei.")
  }
  let date = DateFormatter()
  date.locale = Locale(identifier: "en_US_POSIX")
  date.calendar = Calendar(identifier: .gregorian)
  date.timeZone = TimeZone(secondsFromGMT: 0)
  date.dateFormat = "dd.MM.yyyy"
  date.isLenient = false
  var reading = false
  var prices: [String: Price] = [:]
  for raw in text.components(separatedBy: .newlines) {
    let line = raw.trimmingCharacters(in: .newlines)
    if reading {
      if line.trimmingCharacters(in: .whitespaces).isEmpty {
        reading = false
        continue
      }
      let fields = line.components(separatedBy: ",")
      guard fields.count >= 2, let day = date.date(from: fields[0]),
        date.string(from: day) == fields[0], let value = try floatingQuoteValue(fields[1])
      else {
        throw MarketDataError.invalid(
          "Eine Fonds-Kurszeile enthält kein gültiges Datum oder keinen gültigen Preis.")
      }
      let key = quoteDay(day.timeIntervalSince1970)
      prices[key] = Price(date: key, value: value)
    } else if line.hasPrefix("Currency") {
      let fields = line.split(whereSeparator: { $0.isWhitespace })
      guard fields.count >= 2, fields[1] == currency else {
        throw MarketDataError.invalid(
          "Die Währung der Fonds-Kursdatei stimmt nicht mit dem Wertpapier überein.")
      }
    } else if line.hasPrefix("NAV Date") {
      reading = true
    }
  }
  let ordered = prices.values.sorted { $0.date < $1.date }
  // CSQuoteFeed constructs LatestSecurityPrice directly, leaving all metadata at zero.
  let latest = ordered.last.map {
    LatestQuote(
      price: $0, details: .init(high: "0", low: "0", volume: "0"), source: "Credit Suisse NAV")
  }
  return QuoteResult(prices: ordered, source: "Credit Suisse NAV", latestQuote: latest)
}

func downloadCreditSuisseQuotes(for security: Security) async throws -> QuoteResult {
  guard let url = security.feedUrl, !url.isEmpty else {
    throw MarketDataError.invalid("Für den Fondsabruf fehlt die HTTPS-Adresse der NAV-Historie.")
  }
  let data: Data
  do {
    data = try await downloadPublicQuoteDocument(creditSuisseQuoteURL(url))
  } catch is CancellationError { throw CancellationError() } catch let failure as MarketDataError {
    throw failure
  } catch {
    if Task.isCancelled { throw CancellationError() }
    throw MarketDataError.invalid(
      "Die NAV-Kursquelle ist nicht erreichbar. Bitte die hinterlegte Fondsadresse prüfen.")
  }
  return try parseCreditSuisseQuotes(data, currency: security.currency)
}
