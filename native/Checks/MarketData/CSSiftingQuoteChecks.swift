import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private actor SiftingFixtureTransport {
  var requests: [URLRequest] = []
  let reply: @Sendable (URLRequest, Int) throws -> SiftingTransportResponse
  init(_ reply: @escaping @Sendable (URLRequest, Int) throws -> SiftingTransportResponse) {
    self.reply = reply
  }
  func send(_ request: URLRequest) throws -> SiftingTransportResponse {
    requests.append(request)
    return try reply(request, requests.count)
  }
}

func runCSSiftingQuoteChecks() async throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixture =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/cs-sifting-quote-fixtures").file("metadata/cs-sifting-quote-fixtures.json")))
    as! [String: Any]
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/cs-sifting-quote-fixtures").file("oracle/cs-sifting-quote-fixtures"))) as! [String: Any]
  for (spec, expected) in zip(
    fixture["cases"] as! [[String: Any]], oracle["cases"] as! [[String: Any]])
  {
    let body = spec["body"] as! String
    let provider = spec["provider"] as! String
    let goldens = expected["quotes"] as! [[String: String]]
    if provider == "CREDITSUISSE_HTML_TABLE" {
      for (line, golden) in zip(
        body.components(separatedBy: .newlines).filter { !$0.isEmpty }, goldens)
      {
        let latest = try parseCreditSuisseQuotes(
          Data(("Currency CHF\nNAV Date,NAV\n" + line).utf8), currency: "CHF"
        ).latestQuote!
        let scaled = NSDecimalNumber(decimal: Decimal(string: latest.price.value)! * 100_000_000)
          .stringValue
        try check(
          latest.price.date == golden["date"] && scaled == golden["value"]
            && latest.details == .init(high: "0", low: "0", volume: "0"),
          "Original CS CSV double-rounding and zero metadata")
      }
    } else {
      let rows =
        (try JSONSerialization.jsonObject(with: Data(body.utf8)) as! [String: Any])["data"]
        as! [[String: Any]]
      for golden in goldens {
        let row = rows.first { row in
          guard let timestamp = row["t"] as? NSNumber else { return false }
          let f = DateFormatter()
          f.timeZone = TimeZone(secondsFromGMT: 0)
          f.dateFormat = "yyyy-MM-dd"
          return f.string(from: Date(timeIntervalSince1970: timestamp.doubleValue / 1000))
            == golden["date"]
        }!
        let latest = try parseSiftingQuotes(JSONSerialization.data(withJSONObject: ["data": [row]]))
          .result.latestQuote!
        func scaled(_ value: String?) -> String {
          value.map { NSDecimalNumber(decimal: Decimal(string: $0)! * 100_000_000).stringValue }
            ?? "-1"
        }
        try check(
          latest.price.date == golden["date"] && scaled(latest.price.value) == golden["value"]
            && scaled(latest.details.high) == golden["high"]
            && scaled(latest.details.low) == golden["low"]
            && (latest.details.volume ?? "-1") == golden["volume"],
          "Original Sifting UTC/OHLC/null/string-double volume")
      }
      let page = try parseSiftingQuotes(Data(body.utf8))
      try check(
        page.result.prices.count == goldens.count && page.rowCount == rows.count
          && page.lastDate == "2026-09-16",
        "Sifting pagination includes bars without positive close")
    }
  }
  let legacy = try creditSuisseQuoteURL(
    "https://amfunds.credit-suisse.com/ch/de/institutional/fund/detail/CH0012797765")
  try check(
    legacy
      == "https://am.credit-suisse.com/content/dam/fund-related-documents/nav-history/NAVHistory_CH0012797765.csv",
    "CS legacy ISIN URL rewritten to source-defined NAV path")
  let current = "https://example.org/fund.csv"
  try check(try creditSuisseQuoteURL(current) == current, "Current NAV URL unchanged")
  for data in [
    "Currency EUR\nNAV Date,NAV\n02.01.2025,5", "Currency CHF\nNAV Date,NAV\n31.02.2025,5",
    "Currency CHF\nNAV Date,NAV\n02.01.2025,NaN",
  ] {
    var rejected = false
    do { _ = try parseCreditSuisseQuotes(Data(data.utf8), currency: "CHF") } catch {
      rejected = true
    }
    try check(rejected, "CS invalid currency/date/value rejects entire response")
  }
  try check(
    try parseCreditSuisseQuotes(Data("Currency CHF\n02.01.2025,5".utf8), currency: "CHF").prices
      .isEmpty, "CS data requires NAV section header")
  try check(
    try parseSiftingQuotes(Data(#"{"data":[]}"#.utf8)).result.prices.isEmpty,
    "Empty Sifting response remains empty")
  for json in [
    #"{"error":"denied"}"#, #"{"data":[{"t":1e100,"c":1}]}"#,
    #"{"data":[{"t":1735776000000,"c":"bad"}]}"#, #"{"data":[{"t":1735776000000,"c":1,"v":true}]}"#,
  ] {
    var rejected = false
    do { _ = try parseSiftingQuotes(Data(json.utf8)) } catch { rejected = true }
    try check(rejected, "Sifting invalid shape/timestamp/number rejects result")
  }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  let local = DateFormatter()
  local.locale = Locale(identifier: "en_US_POSIX")
  local.dateFormat = "yyyy-MM-dd"
  let today = format.date(from: local.string(from: Date()))!
  let end = format.string(from: today)
  let start = format.string(from: today.addingTimeInterval(-905 * 86400))
  let security = Security(
    id: "sifting", name: "Fixture", currency: "USD", ticker: " btcusd ", feed: "SIFTING",
    feedProperties: ["SIFTINGASSETCLASS": "crypto"])
  let secret = "offline-fixture-secret"
  let recorder = SiftingFixtureTransport { request, _ in
    let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
    let end = query.first { $0.name == "end" }!.value!
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    let timestamp = Int64(formatter.date(from: end)!.timeIntervalSince1970 * 1000)
    return SiftingTransportResponse(
      data: try JSONSerialization.data(withJSONObject: ["data": [["t": timestamp, "c": 5]]]),
      statusCode: 200)
  }
  let result = try await downloadSiftingQuotes(
    for: security, from: start, apiKey: secret, transport: { try await recorder.send($0) },
    cache: QuoteResponseCache(lifetime: 0))
  let requests = await recorder.requests
  try check(
    requests.count == 2 && result.prices.count == 2 && result.prices.last?.date == end,
    "Sifting merges bounded windows through current day")
  try check(
    requests.allSatisfy {
      $0.url?.host == "api.sifting.io" && $0.url?.path == "/v1/hist/crypto/BTCUSD/bars"
        && $0.value(forHTTPHeaderField: "X-API-Key") == secret
        && $0.value(forHTTPHeaderField: "Accept-Encoding") == "gzip"
        && !$0.url!.absoluteString.contains(secret)
    }, "Sifting key stays in header and symbol/asset class use fixed host")
  let queries = requests.map {
    Dictionary(
      uniqueKeysWithValues: URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)!.queryItems!
        .map { ($0.name, $0.value!) })
  }
  try check(
    queries[0]["start"] == start
      && queries[0]["end"] == format.string(from: today.addingTimeInterval(-5 * 86400))
      && queries[1]["start"] == format.string(from: today.addingTimeInterval(-4 * 86400))
      && queries.allSatisfy { $0["limit"] == "1000" && $0["interval"] == "1d" },
    "Sifting 900-day inclusive windows neither overlap nor skip days")
  let rejected = SiftingFixtureTransport { _, _ in
    SiftingTransportResponse(
      data: Data(#"{"error":"offline-fixture-secret"}"#.utf8), statusCode: 429)
  }
  var message = ""
  do {
    _ = try await downloadSiftingQuotes(
      for: security, from: end, apiKey: secret, transport: { try await rejected.send($0) })
  } catch { message = error.localizedDescription }
  let rejectedCount = await rejected.requests.count
  try check(
    !message.isEmpty && !message.contains(secret) && rejectedCount == 1,
    "Rate limit is not retried and response body cannot leak key")
  let retry = SiftingFixtureTransport { _, index in
    SiftingTransportResponse(data: Data(#"{"data":[]}"#.utf8), statusCode: index == 1 ? 503 : 200)
  }
  _ = try await downloadSiftingQuotes(
    for: security, from: end, apiKey: secret, transport: { try await retry.send($0) })
  try check(await retry.requests.count == 2, "Transient Sifting failure retries once")
  let lateFailure = SiftingFixtureTransport { _, index in
    SiftingTransportResponse(data: Data(#"{"data":[]}"#.utf8), statusCode: index == 1 ? 200 : 403)
  }
  message = ""
  do {
    _ = try await downloadSiftingQuotes(
      for: security, from: start, apiKey: secret, transport: { try await lateFailure.send($0) })
  } catch { message = error.localizedDescription }
  let failureCount = await lateFailure.requests.count
  try check(
    !message.isEmpty && failureCount == 2,
    "Later denied window prevents partial history success")
  for variant in 0..<2 {
    var invalid = security
    if variant == 1 { invalid.feedProperties = ["SIFTINGASSETCLASS": "unknown"] }
    let forbidden = SiftingFixtureTransport { _, _ in
      throw CheckFailure(description: "Unexpected transport")
    }
    var failed = false
    do {
      _ = try await downloadSiftingQuotes(
        for: invalid, from: end, apiKey: variant == 0 ? nil : secret,
        transport: { try await forbidden.send($0) })
    } catch { failed = true }
    try check(
      await forbidden.requests.isEmpty && failed,
      "Sifting missing key/unknown asset class is rejected before HTTP")
  }
  let stuck = SiftingFixtureTransport { _, _ in
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(secondsFromGMT: 0)
    let t = Int64(f.date(from: end)!.timeIntervalSince1970 * 1000)
    return SiftingTransportResponse(
      data: try JSONSerialization.data(withJSONObject: [
        "data": Array(repeating: ["t": t], count: 1000)
      ]), statusCode: 200)
  }
  message = ""
  do {
    _ = try await downloadSiftingQuotes(
      for: security, from: end, apiKey: secret, transport: { try await stuck.send($0) })
  } catch { message = error.localizedDescription }
  let stuckCount = await stuck.requests.count
  try check(
    !message.isEmpty && stuckCount == 1,
    "Full page without date progress cannot loop or silently truncate")
  let cache = QuoteResponseCache()
  let cachedHistory = try await downloadSiftingQuotes(
    for: security, from: start, apiKey: secret, transport: { try await recorder.send($0) },
    cache: cache)
  let before = await recorder.requests.count
  let cachedLatest = try await downloadSiftingQuotes(
    for: security, from: end, apiKey: secret, transport: { try await recorder.send($0) },
    cache: cache)
  try check(
    await recorder.requests.count == before && cachedHistory.prices == cachedLatest.prices,
    "Sifting latest reuses complete historical response without another quota charge")
  let failedCache = QuoteResponseCache()
  do {
    _ = try await downloadSiftingQuotes(
      for: security, from: start, apiKey: secret,
      transport: { _ in SiftingTransportResponse(data: Data(#"{"data":[]}"#.utf8), statusCode: 403)
      }, cache: failedCache)
  } catch {}
  try check(
    await failedCache.lookup(
      key: QuoteResponseCache.key(for: security, credential: secret), from: start) == nil,
    "Sifting failed response never enters cache")
  return count
}

struct CSSiftingQuoteCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.cssiftingquote"
  static func run() async throws -> Int { try await runCSSiftingQuoteChecks() }
}
