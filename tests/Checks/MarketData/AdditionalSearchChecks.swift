import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private actor SearchFixtureTransport {
  var requests: [URLRequest] = []
  let reply: @Sendable (URLRequest) throws -> SearchTransportResponse
  init(_ reply: @escaping @Sendable (URLRequest) throws -> SearchTransportResponse) {
    self.reply = reply
  }
  func send(_ request: URLRequest) throws -> SearchTransportResponse {
    requests.append(request)
    return try reply(request)
  }
}

func runAdditionalSearchChecks() async throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixtures =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/additional-search-fixtures").file("metadata/additional-search-fixtures.json")))
    as! [String: Any]
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/additional-search-fixtures").file("oracle/additional-search-fixtures"))) as! [String: Any]
  var specs = fixtures["cases"] as! [[String: Any]]
  var goldens = oracle["cases"] as! [[String: Any]]
  let environment = ProcessInfo.processInfo.environment
  guard
    (environment["PP_SEARCH_CASES_FILE"] == nil) == (environment["PP_SEARCH_ORACLE_FILE"] == nil)
  else {
    throw CheckFailure(
      description: "Öffentlicher Suchvergleich benötigt Eingaben und Originalreferenz gemeinsam.")
  }
  if let casesFile = environment["PP_SEARCH_CASES_FILE"],
    let oracleFile = environment["PP_SEARCH_ORACLE_FILE"]
  {
    let cases =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: casesFile)))
      as! [String: Any]
    let expected =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: oracleFile)))
      as! [String: Any]
    specs += cases["cases"] as! [[String: Any]]
    goldens += expected["cases"] as! [[String: Any]]
  }
  try check(
    specs.count == goldens.count && Set(specs.map { $0["id"] as! String }).count == specs.count,
    "Every additional search fixture has an independent original case")
  for spec in specs {
    let expected = goldens.first { $0["id"] as! String == spec["id"] as! String }!
    let provider = spec["provider"] as! String
    let results = try parseAdditionalSecuritySearch(
      Data((spec["body"] as! String).utf8), provider: provider, query: spec["query"] as! String)
    let rows = expected["results"] as! [[String: Any]]
    try check(results.count == rows.count, "Original search result count: \(spec["id"]!)")
    for (result, row) in zip(results, rows) {
      let created = row["createdSecurity"] as! [String: Any]
      let unknownCurrency = ["COINGECKO", "FINNHUB-CANDLE"].contains(provider)
      let expectedName =
        row["name"] as? String
        ?? (provider == "COINGECKO" ? row["exchange"] as! String : row["symbol"] as! String)
      let expectedProperties = created["feedProperties"] as! [String: String]
      try check(
        result.provider == (created["feed"] as? String ?? "MANUAL")
          && result.symbol == row["symbol"] as? String && result.name == expectedName
          && result.currency == (unknownCurrency ? nil : created["currency"] as? String)
          && result.isin == row["isin"] as? String && result.wkn == row["wkn"] as? String
          && result.exchange == row["exchange"] as? String
          && result.securityType == row["securityType"] as? String
          && (result.feedProperties ?? [:]) == expectedProperties
          && result.latestFeed == created["latestFeed"] as? String,
        "Original search metadata and created quote-feed configuration: \(spec["id"]!)")
      if let latest = created["latest"] as? [String: String] {
        let value = result.latest.flatMap { Decimal(string: $0.value) }.map {
          NSDecimalNumber(decimal: $0 * 100_000_000).stringValue
        }
        try check(
          value == latest["value"] && result.latest?.date == latest["date"]
            && result.latestDetails?.high == nil && result.latestDetails?.low == nil
            && result.latestDetails?.volume == latest["volume"],
          "Original EOD initial quote uses truncated eight-place value and volume")
      } else {
        try check(
          result.latest == nil && result.latestDetails == nil,
          "Search without valid initial price does not fabricate one")
      }
    }
  }
  for row in oracle["isinValidation"] as! [[String: Any]] {
    try check(
      isValidSearchISIN(row["isin"] as? String ?? "") == row["valid"] as! Bool,
      "Original ISIN checksum and institutional prefix exemption")
  }
  let sameSymbol = try parseAdditionalSecuritySearch(
    Data(
      #"[{"id":"coin-a","symbol":"same","name":"Same"},{"id":"coin-b","symbol":"same","name":"Same"}]"#
        .utf8), provider: "COINGECKO", query: "coin")
  try check(
    sameSymbol.count == 2 && Set(sameSymbol.map(\.id)).count == 2,
    "Distinct CoinGecko IDs survive identical ticker selection")
  for (provider, body) in [
    ("DIVVYDIARY", #"{"name":"Missing symbol"}"#),
    ("TWELVEDATA", #"{"status":"error","message":"secret"}"#),
    ("FINNHUB-CANDLE", #"{"error":"secret"}"#), ("LEEWAY", #"{"error":"secret"}"#),
    ("COINGECKO", #"{"error":"secret"}"#),
  ] {
    var rejected = false
    do {
      _ = try parseAdditionalSecuritySearch(Data(body.utf8), provider: provider, query: "sample")
    } catch { rejected = true }
    try check(rejected, "Rejected provider responses do not become selectable pseudo-securities")
  }
  let providers = [
    "TWELVEDATA", "FINNHUB-CANDLE", "EODHISTORICALDATA", "LEEWAY", "DIVVYDIARY", "COINGECKO",
  ]
  let bodies = Dictionary(
    uniqueKeysWithValues: providers.map { provider in
      (
        provider,
        Data((specs.first { $0["provider"] as! String == provider }!["body"] as! String).utf8)
      )
    })
  let hosts = [
    "TWELVEDATA": "api.twelvedata.com", "FINNHUB-CANDLE": "api.finnhub.io",
    "EODHISTORICALDATA": "eodhd.com", "LEEWAY": "api.leeway.tech",
    "DIVVYDIARY": "api.divvydiary.com", "COINGECKO": "api.coingecko.com",
  ]
  let secret = "offline-search-secret"
  for provider in providers {
    let data = bodies[provider]!
    let fixture = SearchFixtureTransport { _ in SearchTransportResponse(data: data, statusCode: 200)
    }
    let query =
      ["LEEWAY", "DIVVYDIARY"].contains(provider) ? "DE0007164600" : "Apple / Class B & ETF"
    _ = try await searchAdditionalSecurities(
      query: query, provider: provider, apiKey: secret, transport: { try await fixture.send($0) })
    let requests = await fixture.requests
    let request = requests[0]
    let url = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
    let params = Dictionary(
      uniqueKeysWithValues: (url.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    try check(
      requests.count == 1 && url.scheme == "https" && url.host == hosts[provider]
        && request.httpBody == nil && request.httpMethod == "GET",
      "Fixed-host read-only search request: \(provider)")
    switch provider {
    case "TWELVEDATA":
      try check(
        url.path == "/symbol_search" && params["symbol"] == query && params["apikey"] == secret,
        "Twelve symbol and credential parameters")
    case "FINNHUB-CANDLE":
      try check(
        url.path == "/api/v1/search" && params["q"] == query
          && request.value(forHTTPHeaderField: "X-Finnhub-Token") == secret
          && !url.string!.contains(secret), "Finnhub credential stays in header")
    case "EODHISTORICALDATA":
      try check(
        url.percentEncodedPath.contains("%2F") && url.percentEncodedPath.contains("%20")
          && params["api_token"] == secret, "EOD query remains one encoded path segment")
    case "LEEWAY":
      try check(
        url.path == "/api/v1/public/general/isin/DE0007164600" && params["apitoken"] == secret,
        "Leeway sends validated ISIN")
    case "DIVVYDIARY":
      try check(
        url.path == "/symbols/DE0007164600"
          && request.value(forHTTPHeaderField: "X-API-Key") == secret && url.queryItems == nil,
        "Divvy ISIN lookup has no quote-feed assertion")
    case "COINGECKO":
      try check(
        url.path == "/api/v3/coins/list"
          && request.value(forHTTPHeaderField: "x-cg-demo-api-key") == secret
          && url.queryItems == nil,
        "Coin list keeps search text local and uses optional demo header")
    default: break
    }
    for status in [401, 429] {
      var message = ""
      do {
        _ = try await searchAdditionalSecurities(
          query: query, provider: provider, apiKey: secret,
          transport: { _ in SearchTransportResponse(data: Data(secret.utf8), statusCode: status) })
      } catch { message = error.localizedDescription }
      try check(
        !message.isEmpty && !message.contains(secret),
        "Search HTTP errors never expose credentials: \(provider)")
    }
  }
  let forbidden = SearchFixtureTransport { _ in
    throw CheckFailure(description: "Unexpected request")
  }
  for provider in providers where provider != "COINGECKO" {
    var rejected = false
    do {
      _ = try await searchAdditionalSecurities(
        query: "DE0007164600", provider: provider, apiKey: nil,
        transport: { try await forbidden.send($0) })
    } catch { rejected = true }
    try check(rejected, "Missing required search credentials fail before HTTP")
  }
  for (provider, query, key) in [
    ("LEEWAY", "DE0007164601", secret), ("DIVVYDIARY", "../private", secret),
    ("FINNHUB-CANDLE", "line\nbreak", secret), ("TWELVEDATA", "sample", "bad\nheader"),
    ("UNKNOWN", "sample", secret),
  ] {
    var rejected = false
    do {
      _ = try await searchAdditionalSecurities(
        query: query, provider: provider, apiKey: key, transport: { try await forbidden.send($0) })
    } catch { rejected = true }
    try check(rejected, "Invalid search configuration rejected before HTTP")
  }
  try check(await forbidden.requests.isEmpty, "No invalid configuration reached network")
  let coinBody = bodies["COINGECKO"]!
  let coinTransport = SearchFixtureTransport { _ in
    SearchTransportResponse(data: coinBody, statusCode: 200)
  }
  let cache = SecuritySearchCache()
  let lower = try await searchAdditionalSecurities(
    query: "bit", provider: "COINGECKO", apiKey: nil,
    transport: { try await coinTransport.send($0) }, cache: cache)
  let upper = try await searchAdditionalSecurities(
    query: "BIT", provider: "COINGECKO", apiKey: nil,
    transport: { try await coinTransport.send($0) }, cache: cache)
  let coinRequests = await coinTransport.requests
  try check(
    coinRequests.count == 1 && lower.count == 3 && upper.isEmpty
      && coinRequests[0].value(forHTTPHeaderField: "x-cg-demo-api-key") == nil,
    "Coin catalog is cached across queries; original case-sensitive filtering stays local")
  _ = try await searchAdditionalSecurities(
    query: "bit", provider: "COINGECKO", apiKey: secret,
    transport: { try await coinTransport.send($0) }, cache: cache)
  try check(
    await coinTransport.requests.count == 2,
    "Different CoinGecko credential does not reuse previous catalog")
  let empty = SearchFixtureTransport { _ in
    SearchTransportResponse(data: Data("[]".utf8), statusCode: 200)
  }
  let emptyCache = SecuritySearchCache()
  for _ in 0..<2 {
    _ = try await searchAdditionalSecurities(
      query: "bitcoin", provider: "COINGECKO", apiKey: nil, transport: { try await empty.send($0) },
      cache: emptyCache)
  }
  try check(await empty.requests.count == 2, "Empty coin catalog is retried")
  let invalid = SearchFixtureTransport { _ in
    SearchTransportResponse(data: Data("{invalid".utf8), statusCode: 200)
  }
  let badCache = SecuritySearchCache()
  for _ in 0..<2 {
    do {
      _ = try await searchAdditionalSecurities(
        query: "SAP", provider: "TWELVEDATA", apiKey: secret,
        transport: { try await invalid.send($0) }, cache: badCache)
    } catch {}
  }
  try check(await invalid.requests.count == 2, "Invalid search responses are never cached")
  var message = ""
  do {
    _ = try await searchAdditionalSecurities(
      query: "SAP", provider: "TWELVEDATA", apiKey: secret,
      transport: { request in throw NSError(domain: request.url!.absoluteString, code: -1) })
  } catch { message = error.localizedDescription }
  try check(
    !message.isEmpty && !message.contains(secret),
    "Credential-bearing transport URLs never reach UI errors")
  let time = Date(timeIntervalSince1970: 1000)
  let bounded = SecuritySearchCache(lifetime: 10, capacity: 2)
  await bounded.store(coinBody, key: "a", now: time)
  await bounded.store(coinBody, key: "b", now: time)
  _ = await bounded.lookup(key: "a", now: time)
  await bounded.store(coinBody, key: "c", now: time)
  let a = await bounded.lookup(key: "a", now: time)
  let b = await bounded.lookup(key: "b", now: time)
  try check(a != nil && b == nil, "Search cache capacity evicts least recently used response")
  try check(
    await bounded.lookup(key: "a", now: time.addingTimeInterval(10)) == nil,
    "Search cache expires at its time boundary")
  let cancelledCache = SecuritySearchCache()
  let cancelled = Task {
    do {
      _ = try await searchAdditionalSecurities(
        query: "bit", provider: "COINGECKO", apiKey: nil,
        transport: { _ in
          withUnsafeCurrentTask { $0?.cancel() }
          return SearchTransportResponse(data: coinBody, statusCode: 200)
        }, cache: cancelledCache)
      return false
    } catch is CancellationError { return true } catch { return false }
  }
  try check(await cancelled.value, "Cancelled search response is not returned")
  try check(
    await cancelledCache.lookup(
      key: SecuritySearchCache.key(provider: "COINGECKO", query: "bit", credential: nil)) == nil,
    "Cancelled search response is not cached")
  return count
}

struct AdditionalSearchCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.additionalsearch"
  static func run() async throws -> Int { try await runAdditionalSearchChecks() }
}
