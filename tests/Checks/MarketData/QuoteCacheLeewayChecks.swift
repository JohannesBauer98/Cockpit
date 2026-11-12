import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private actor LeewayFixtureTransport {
  var requests: [URLRequest] = []
  let reply: @Sendable (URLRequest, Int) throws -> LeewayTransportResponse
  init(_ reply: @escaping @Sendable (URLRequest, Int) throws -> LeewayTransportResponse) {
    self.reply = reply
  }
  func send(_ request: URLRequest) throws -> LeewayTransportResponse {
    requests.append(request)
    return try reply(request, requests.count)
  }
}

func runQuoteCacheLeewayChecks() async throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixture =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: ReferenceCase(id: "market/leeway-quote-fixtures").file("metadata/leeway-quote-fixtures.json")))
    as! [String: Any]
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/leeway-quote-fixtures").file("oracle/leeway-quote-fixtures")))
    as! [String: Any]
  for (spec, expected) in zip(
    fixture["cases"] as! [[String: Any]], oracle["cases"] as! [[String: Any]])
  {
    let body = Data((spec["body"] as! String).utf8)
    let goldens = expected["quotes"] as! [[String: String]]
    let result = try parseLeewayQuotes(body)
    try check(
      result.prices.count == goldens.count,
      "Leeway original null/zero/negative and unknown-symbol filtering")
    if let rows = try JSONSerialization.jsonObject(with: body) as? [[String: Any]] {
      for golden in goldens {
        let row = rows.first { $0["date"] as? String == golden["date"] }!
        let latest = try parseLeewayQuotes(JSONSerialization.data(withJSONObject: [row]))
          .latestQuote!
        func scaled(_ value: String?) -> String {
          value.map { NSDecimalNumber(decimal: Decimal(string: $0)! * 100_000_000).stringValue }
            ?? "-1"
        }
        try check(
          latest.price.date == golden["date"] && scaled(latest.price.value) == golden["value"]
            && scaled(latest.details.high) == golden["high"]
            && scaled(latest.details.low) == golden["low"]
            && (latest.details.volume ?? "-1") == golden["volume"],
          "Original Leeway double rounding, OHLC, missing fields and long volume")
      }
    }
  }
  for json in [
    #"[{"date":"2025-02-31","close":1}]"#, #"[{"date":"2025-01-02","close":"1"}]"#,
    #"[{"date":"2025-01-02","close":true}]"#, #"[{"date":"2025-01-02","close":1,"volume":"1"}]"#,
    #"[{"date":"2025-01-02","close":1e30}]"#, #"{"error":"secret"}"#,
  ] {
    var rejected = false
    do { _ = try parseLeewayQuotes(Data(json.utf8)) } catch { rejected = true }
    try check(rejected, "Malformed Leeway values cannot enter persisted quotes")
  }
  let date = Date(timeIntervalSince1970: 1_700_000_000)
  let cache = QuoteResponseCache(lifetime: 10, capacity: 2)
  let result = QuoteResult(prices: [Price(date: "2025-01-02", value: "5")], source: "Fixture")
  await cache.store(result, key: "a", from: "2025-01-01", now: date)
  let covered = await cache.lookup(key: "a", from: "2025-01-02", now: date)
  try check(covered?.prices == result.prices, "Wider response covers a later latest-quote request")
  try check(
    await cache.lookup(key: "a", from: "2024-12-31", now: date) == nil,
    "Earlier history requires another download")
  await cache.store(result, key: "b", from: "2025-01-01", now: date)
  _ = await cache.lookup(key: "a", from: "2025-01-01", now: date)
  await cache.store(result, key: "c", from: "2025-01-01", now: date)
  let a = await cache.lookup(key: "a", from: "2025-01-01", now: date)
  let b = await cache.lookup(key: "b", from: "2025-01-01", now: date)
  try check(a != nil && b == nil, "Bounded response cache evicts the least recently used entry")
  try check(
    await cache.lookup(key: "a", from: "2025-01-01", now: date.addingTimeInterval(10)) == nil,
    "Responses expire at the TTL boundary")
  await cache.store(
    QuoteResult(prices: [], source: "empty"), key: "empty", from: "2025-01-01", now: date)
  try check(
    await cache.lookup(key: "empty", from: "2025-01-01", now: date) == nil,
    "Empty response cannot mask a later available quote")
  let security = Security(
    id: "leeway", name: "Fixture", currency: "EUR", ticker: " sap.xetra ", feed: "LEEWAY")
  let secret = "offline-fixture-secret"
  let key = QuoteResponseCache.key(for: security, credential: secret)
  var changed = security
  changed.currency = "USD"
  try check(
    key.count == 64 && !key.contains(secret)
      && key != QuoteResponseCache.key(for: security, credential: "other")
      && key != QuoteResponseCache.key(for: changed, credential: secret),
    "Cache digest separates credentials and currency")
  changed = security
  changed.feedProperties = ["asset": "other"]
  try check(
    key != QuoteResponseCache.key(for: changed, credential: secret),
    "Provider properties invalidate cached response")
  let transport = LeewayFixtureTransport { _, _ in
    LeewayTransportResponse(data: Data(#"[{"date":"2025-01-02","close":5}]"#.utf8), statusCode: 200)
  }
  let shared = QuoteResponseCache()
  let first = try await downloadLeewayQuotes(
    for: security, from: "2025-01-01", apiKey: secret, transport: { try await transport.send($0) },
    cache: shared)
  let second = try await downloadLeewayQuotes(
    for: security, from: "2025-01-02", apiKey: secret, transport: { try await transport.send($0) },
    cache: shared)
  try check(
    await transport.requests.count == 1 && first.prices == second.prices,
    "Leeway history and latest reuse a complete response")
  let request = await transport.requests[0]
  let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
  try check(
    components.scheme == "https" && components.host == "api.leeway.tech"
      && components.path == "/api/v1/public/historicalquotes/SAP.XETRA"
      && components.queryItems?.first(where: { $0.name == "from" })?.value == "2025-01-01"
      && components.queryItems?.first(where: { $0.name == "apitoken" })?.value == secret,
    "Leeway fixed HTTPS host and original request contract")
  _ = try await downloadLeewayQuotes(
    for: security, from: "2024-01-01", apiKey: secret, transport: { try await transport.send($0) },
    cache: shared)
  _ = try await downloadLeewayQuotes(
    for: security, from: "2025-01-01", apiKey: "new-key",
    transport: { try await transport.send($0) }, cache: shared)
  try check(
    await transport.requests.count == 3,
    "Leeway earlier date and changed credential each fetch separately")
  for status in [401, 403, 429, 500] {
    var message = ""
    do {
      _ = try await downloadLeewayQuotes(
        for: security, from: "2025-01-01", apiKey: secret,
        transport: { _ in LeewayTransportResponse(data: Data(secret.utf8), statusCode: status) })
    } catch { message = error.localizedDescription }
    try check(
      !message.isEmpty && !message.contains(secret), "Leeway HTTP errors hide body and API token")
  }
  var message = ""
  do {
    _ = try await downloadLeewayQuotes(
      for: security, from: "2025-01-01", apiKey: secret,
      transport: { request in throw NSError(domain: request.url!.absoluteString, code: -1) })
  } catch { message = error.localizedDescription }
  try check(
    !message.isEmpty && !message.contains(secret),
    "Leeway transport errors hide credential-bearing URL")
  for variant in 0..<3 {
    var changed = security
    if variant == 1 { changed.ticker = "../secret" }
    let forbidden = LeewayFixtureTransport { _, _ in
      throw CheckFailure(description: "Unexpected HTTP")
    }
    var rejected = false
    do {
      _ = try await downloadLeewayQuotes(
        for: changed, from: variant == 2 ? "2025-02-31" : "2025-01-01",
        apiKey: variant == 0 ? nil : secret, transport: { try await forbidden.send($0) })
    } catch { rejected = true }
    try check(
      await forbidden.requests.isEmpty && rejected,
      "Leeway validates key, ticker and date before request")
  }
  return count
}

struct QuoteCacheLeewayCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.quotecacheleeway"
  static func run() async throws -> Int { try await runQuoteCacheLeewayChecks() }
}
