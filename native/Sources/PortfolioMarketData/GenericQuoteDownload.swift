// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

public enum GenericQuoteFormat: Sendable {
  case html, json
  var source: String { self == .html ? "HTML-Kurstabelle" : "JSON-Kursquelle" }
}

/// Test transports return an already received body. The caller still validates
/// every expanded URL, body size and cancellation before interpreting any data.
public typealias GenericQuoteTransport = @Sendable (URL) async throws -> Data

public struct GenericQuoteDownloadOptions: Sendable {
  public var maxRequests: Int
  public var maxScannedDays: Int
  public var maxBytes: Int
  public var maxPrices: Int
  public var preview: Bool
  public init(
    maxRequests: Int = 100, maxScannedDays: Int = 36_600,
    maxBytes: Int = 100 * 1024 * 1024, maxPrices: Int = 200_000, preview: Bool = false
  ) {
    self.maxRequests = maxRequests
    self.maxScannedDays = maxScannedDays
    self.maxBytes = maxBytes
    self.maxPrices = maxPrices
    self.preview = preview
  }
}

/// Matches PP's first-price-per-day aggregation and consecutive empty-page rule.
/// Limits and failed pages are visible; this function never mutates a portfolio.
public func downloadGenericQuotes(
  for security: Security, format: GenericQuoteFormat, now: Date = Date(),
  options: GenericQuoteDownloadOptions = .init(), transport: GenericQuoteTransport? = nil
) async throws -> QuoteResult {
  try Task.checkCancellation()
  guard let template = security.feedUrl, !template.isEmpty else {
    throw MarketDataError.invalid("Die Kursquelle benötigt eine HTTPS-Adresse.")
  }
  guard (1...1000).contains(options.maxRequests), (1...200_000).contains(options.maxScannedDays),
    (1...100 * 1024 * 1024).contains(options.maxBytes), (1...200_000).contains(options.maxPrices)
  else { throw MarketDataError.invalid("Die Grenzen für den Kursabruf sind ungültig.") }
  let properties = security.feedProperties ?? [:]
  if format == .json {
    guard properties["GENERIC-JSON-DATE"]?.isEmpty == false,
      properties["GENERIC-JSON-CLOSE"]?.isEmpty == false
    else {
      throw MarketDataError.invalid(
        "Die JSON-Kursquelle benötigt einen Datums- und Schlusskurspfad.")
    }
  }
  let plan = try VariableQuoteURLPlan(
    template: template, security: security,
    today: quoteDay(now.timeIntervalSince1970, timeZone: .current),
    maxRequests: options.maxRequests, maxScannedDays: options.maxScannedDays)
  var iterator = plan.makeIterator()
  var prices: [String: Price] = [:]
  var latest: LatestQuote?
  var warnings: [String] = []
  var failures = 0
  var bytes = 0
  var requests = 0
  var stoppedByResponse = false
  while let expanded = try iterator.next() {
    try Task.checkCancellation()
    // Policy failures reject the complete update; they are not missing pages.
    let url = try validatedPublicQuoteURL(expanded)
    requests += 1
    let page: QuoteResult?
    do {
      let body: Data
      if let transport {
        body = try await transport(url)
      } else {
        body = try await downloadPublicQuoteDocument(expanded)
      }
      try Task.checkCancellation()
      guard body.count <= 20 * 1024 * 1024, body.count <= options.maxBytes - bytes else {
        throw MarketDataError.responseTooLarge
      }
      bytes += body.count
      switch format {
      case .html:
        page = try parseHTMLQuotes(
          body,
          dateColumn: properties["DATE_COLUMN"].flatMap(Int.init),
          priceColumn: properties["PRICE_COLUMN"].flatMap(Int.init),
          dateFormat: properties["DATE_FORMAT"], now: now)
      case .json:
        page = try parseJSONQuotes(body, properties: properties, now: now, allowEmpty: true)
      }
    } catch is CancellationError { throw CancellationError() } catch MarketDataError
      .responseTooLarge
    { throw MarketDataError.responseTooLarge } catch {
      try Task.checkCancellation()
      if (error as? URLError)?.code == .cancelled { throw CancellationError() }
      // Neither a server body nor the configured URL (which can contain secrets)
      // belongs in a surfaced transport/parser error.
      warnings.append("Kursseite \(requests) konnte nicht abgerufen oder ausgewertet werden.")
      page = nil
    }
    let before = prices.count
    if let page {
      for warning in page.warnings { warnings.append("Kursseite \(requests): " + warning) }
      for (index, price) in page.prices.enumerated() where prices[price.date] == nil {
        if index % 1024 == 0 { try Task.checkCancellation() }
        guard prices.count < options.maxPrices else { throw MarketDataError.responseTooLarge }
        prices[price.date] = price
        if page.latestQuote?.price.date == price.date,
          latest == nil || price.date > latest!.price.date
        {
          latest = page.latestQuote
        }
      }
    }
    if prices.count > before { failures = 0 } else { failures += 1 }
    if failures > plan.maxFailedAttempts || (options.preview && prices.count >= 100) {
      stoppedByResponse = true
      break
    }
  }
  try Task.checkCancellation()
  if !stoppedByResponse {
    switch iterator.exhaustionReason {
    case .requestLimit:
      warnings.append(
        "Die Grenze von \(options.maxRequests) Kursseiten wurde erreicht; die Historie kann unvollständig sein."
      )
    case .scanLimit:
      warnings.append(
        "Die begrenzte Datumssuche wurde beendet; die Historie kann unvollständig sein.")
    default: break
    }
  }
  guard !prices.isEmpty || warnings.isEmpty else {
    throw MarketDataError.invalid(
      "Es konnten keine gültigen Kurse übernommen werden. " + warnings.joined(separator: " "))
  }
  let ordered = prices.values.sorted { $0.date < $1.date }
  if let last = ordered.last, latest?.price != last {
    latest = LatestQuote(price: last, source: format.source)
  }
  return QuoteResult(
    prices: ordered, warnings: warnings, source: format.source, latestQuote: latest)
}

/// Keep original partial-success behavior while retaining visible fetch warnings.
public func downloadGenericLatestQuote(
  for security: Security, format: GenericQuoteFormat, now: Date = Date(),
  options: GenericQuoteDownloadOptions = .init(), transport: GenericQuoteTransport? = nil
) async throws -> LatestQuote? {
  let result = try await downloadGenericQuotes(
    for: security, format: format, now: now,
    options: options, transport: transport)
  var latest = result.latestQuote
  latest?.warnings = result.warnings
  return latest
}
