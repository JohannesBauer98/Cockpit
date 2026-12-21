import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private struct GenericDownloadCases: Decodable {
  struct Case: Decodable {
    var id: String
    var format: String
    var template: String
    var history: [String]?
    var properties: [String: String]
    var pages: [String: String?]
    var preview: Bool?
  }
  var oracleDate: String
  var cases: [Case]
}
private struct GenericDownloadGoldens: Decodable {
  struct Quote: Decodable {
    var date: String
    var value: String
    var high: String
    var low: String
    var volume: String
  }
  struct Case: Decodable {
    var id: String
    var requests: [String]
    var quotes: [Quote]
    var errors: [String]
  }
  var cases: [Case]
}
private actor GenericDownloadFixture {
  let pages: [String: String?]
  var requests: [String] = []
  init(_ pages: [String: String?]) { self.pages = pages }
  func fetch(_ url: URL) throws -> Data {
    requests.append(url.absoluteString)
    guard let entry = pages[url.absoluteString], let body = entry else {
      throw NSError(
        domain: "Fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "SECRET query value"])
    }
    return Data(body.utf8)
  }
}

func runGenericQuoteDownloadChecks() async throws -> Int {
  let root = CheckPaths.repository
  let fixture = try JSONDecoder().decode(
    GenericDownloadCases.self,
    from: Data(contentsOf: ReferenceCase(id: "market/generic-download-fixtures").file("metadata/generic-download-fixtures.json")))
  let golden = try JSONDecoder().decode(
    GenericDownloadGoldens.self,
    from: Data(
      contentsOf: ReferenceCase(id: "market/generic-download-fixtures").file("oracle/generic-download-fixtures"))
  )
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.calendar = Calendar(identifier: .gregorian)
  formatter.timeZone = .current
  formatter.dateFormat = "yyyy-MM-dd HH:mm"
  let now = formatter.date(from: fixture.oracleDate + " 12:00")!
  var count = 0
  func check(_ value: Bool, _ message: String) throws {
    try require(value, message)
    count += 1
  }
  func quote(_ raw: String) -> String? {
    raw == "-1" ? nil : NSDecimalNumber(decimal: Decimal(string: raw)! / 100_000_000).stringValue
  }
  for item in fixture.cases {
    let original = golden.cases.first { $0.id == item.id }!
    let network = GenericDownloadFixture(item.pages)
    let security = Security(
      id: "s", name: "Fixture", currency: "EUR", isin: "DE0000000001", ticker: "TEST",
      feedUrl: item.template, feedProperties: item.properties,
      prices: (item.history ?? []).map { Price(date: $0, value: "1") })
    let transport: GenericQuoteTransport = { try await network.fetch($0) }
    if original.quotes.isEmpty && !original.errors.isEmpty {
      var rejected = false
      do {
        _ = try await downloadGenericQuotes(
          for: security, format: item.format == "html" ? .html : .json,
          now: now, transport: transport)
      } catch { rejected = true }
      try check(rejected, "No-data provider failure rejects update: \(item.id)")
    } else {
      let result = try await downloadGenericQuotes(
        for: security, format: item.format == "html" ? .html : .json,
        now: now, options: .init(preview: item.preview ?? false), transport: transport)
      let ordered = original.quotes.sorted { $0.date < $1.date }
      try check(
        result.prices == ordered.map { Price(date: $0.date, value: quote($0.value)!) },
        "Original complete provider loop preserves first price on duplicate dates: \(item.id)")
      if let last = ordered.last {
        try check(
          result.latestQuote?.price == result.prices.last
            && result.latestQuote?.details.high == quote(last.high)
            && result.latestQuote?.details.low == quote(last.low)
            && result.latestQuote?.details.volume == (last.volume == "-1" ? nil : last.volume),
          "Latest metadata follows first original quote, not later duplicate page: \(item.id)")
      }
      try check(
        result.warnings.isEmpty == original.errors.isEmpty
          && !result.warnings.joined().contains("SECRET"),
        "Original page failures visible without URL/body disclosure: \(item.id)")
    }
    try check(
      await network.requests == original.requests,
      "Original request order, empty-page termination and reset: \(item.id)")
  }
  let props = ["GENERIC-JSON-DATE": "$[*][0]", "GENERIC-JSON-CLOSE": "$[*][1]"]
  let pages: [String: String?] = [
    "https://example.org/1": "[[\"2025-01-01\",10]]",
    "https://example.org/2": "[[\"2025-01-02\",20]]",
    "https://example.org/3": "[[\"2025-01-03\",30]]",
  ]
  var security = Security(
    id: "s", name: "Bounds", currency: "EUR", feedUrl: "https://example.org/{PAGE}",
    feedProperties: props)
  let limited = GenericDownloadFixture(pages)
  let partial = try await downloadGenericQuotes(
    for: security, format: .json, now: now,
    options: .init(maxRequests: 2), transport: { try await limited.fetch($0) })
  let limitedRequests = await limited.requests
  try check(
    partial.prices.count == 2 && partial.warnings.contains { $0.contains("2 Kursseiten") }
      && limitedRequests.count == 2, "Request cap returns explicit incomplete-history warning")
  let latestNetwork = GenericDownloadFixture(pages)
  let partialLatest = try await downloadGenericLatestQuote(
    for: security, format: .json, now: now,
    options: .init(maxRequests: 2), transport: { try await latestNetwork.fetch($0) })
  try check(
    partialLatest?.price == partial.prices.last && partialLatest?.warnings == partial.warnings,
    "Latest API carries partial-history warning to the application instead of silently discarding it"
  )
  var rejected = false
  for options in [GenericQuoteDownloadOptions(maxBytes: 10), .init(maxPrices: 1)] {
    rejected = false
    do {
      let network = GenericDownloadFixture(pages)
      _ = try await downloadGenericQuotes(
        for: security, format: .json, now: now,
        options: options, transport: { try await network.fetch($0) })
    } catch MarketDataError.responseTooLarge { rejected = true }
    try check(rejected, "Cumulative response/price cap rejects whole update")
  }
  let cancellationSecurity = security
  let cancelled = Task {
    try await downloadGenericQuotes(
      for: cancellationSecurity, format: .json, now: now,
      transport: { _ in
        withUnsafeCurrentTask { $0?.cancel() }
        return Data("[[\"2025-01-01\",10]]".utf8)
      })
  }
  rejected = false
  do { _ = try await cancelled.value } catch is CancellationError { rejected = true }
  try check(rejected, "Cancellation after response returns no partial prices")
  let blockedAddresses = [
    "0.0.0.0", "10.0.0.1", "100.64.0.1", "127.0.0.1", "169.254.1.1",
    "172.16.0.1", "192.168.0.1", "198.18.0.1", "224.0.0.1", "240.0.0.1",
    "::", "::1", "::ffff:127.0.0.1", "::ffff:192.168.0.1", "64:ff9b::a00:1",
    "2001:db8::1", "2002:0a00:1::", "3fff::1", "fc00::1", "fe80::1", "ff02::1",
  ]
  try check(
    blockedAddresses.allSatisfy { !publicQuoteAddressIsAllowed($0) },
    "Loopback, private, link-local, carrier-grade, mapped, multicast and reserved addresses are denied")
  let publicAddresses = ["1.1.1.1", "8.8.8.8", "2606:4700:4700::1111"]
  try check(
    publicAddresses.allSatisfy(publicQuoteAddressIsAllowed)
      && publicQuoteResolvedAddressesAreAllowed(publicAddresses),
    "Ordinary public IPv4 and IPv6 destinations remain eligible for generic quote retrieval")
  try check(
    !publicQuoteResolvedAddressesAreAllowed(["1.1.1.1", "10.0.0.1"]),
    "A hostname with any non-public DNS result is rejected instead of selecting its public answer")
  for template in [
    "https://{PAGE}.local/quotes", "https://[::ffff:127.0.0.1]/{PAGE}",
    "https://[fc00::1]/{PAGE}", "http://example.org/{PAGE}",
    "https://user:secret@example.org/{PAGE}",
  ] {
    security.feedUrl = template
    let network = GenericDownloadFixture(pages)
    rejected = false
    do {
      _ = try await downloadGenericQuotes(
        for: security, format: .json, now: now,
        transport: { try await network.fetch($0) })
    } catch { rejected = true }
    let attempted = await network.requests
    try check(
      rejected && attempted.isEmpty, "Expanded URL policy precedes every injected transport")
  }
  security.feedUrl = "https://example.org/{DATE:yyyy}"
  let scan = GenericDownloadFixture(["https://example.org/2026": "[[\"2025-01-01\",10]]"])
  let scanned = try await downloadGenericQuotes(
    for: security, format: .json, now: now,
    options: .init(maxScannedDays: 2), transport: { try await scan.fetch($0) })
  try check(
    scanned.prices.count == 1 && scanned.warnings.contains { $0.contains("Datumssuche") },
    "Date scan exhaustion is visible separately from complete history")
  return count
}

struct GenericQuoteDownloadCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.genericquotedownload"
  static func run() async throws -> Int { try await runGenericQuoteDownloadChecks() }
}
