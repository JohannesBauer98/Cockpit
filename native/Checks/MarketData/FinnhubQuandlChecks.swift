import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private actor DatasetFixtureTransport {
  var requests: [URLRequest] = []
  let reply: @Sendable (URLRequest) throws -> DatasetQuoteResponse
  init(_ reply: @escaping @Sendable (URLRequest) throws -> DatasetQuoteResponse) {
    self.reply = reply
  }
  func send(_ request: URLRequest) throws -> DatasetQuoteResponse {
    requests.append(request)
    return try reply(request)
  }
}

func runFinnhubQuandlChecks() async throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixtures =
    try JSONSerialization.jsonObject(
      with: Data(contentsOf: ReferenceCase(id: "market/finnhub-quandl-fixtures").file("metadata/finnhub-quandl-fixtures.json")))
    as! [String: Any]
  let original =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "market/finnhub-quandl-fixtures").file("oracle/finnhub-quandl-fixtures"))
    ) as! [String: Any]
  let specs = fixtures["cases"] as! [[String: Any]]
  for (spec, expected) in zip(specs, original["cases"] as! [[String: Any]]) {
    let body = Data((spec["body"] as! String).utf8)
    let finnhub = spec["provider"] as! String == "FINNHUB-CANDLE"
    let latestMode = spec["mode"] as! String == "latest"
    let goldens = expected["quotes"] as! [[String: String]]
    var parsed = try JSONSerialization.jsonObject(with: body) as! [String: Any]
    let result: QuoteResult
    if finnhub && latestMode {
      let quote = try parseFinnhubLatestQuote(body)
      result = QuoteResult(
        prices: quote.map { [$0.price] } ?? [], source: "Finnhub", latestQuote: quote)
    } else if finnhub {
      result = try parseFinnhubQuotes(body)
    } else {
      result = try parseQuandlQuotes(body, closeColumn: spec["closeColumn"] as? String)
    }
    try check(
      result.prices.count == goldens.count,
      "Original Finnhub/Quandl response filtering and column mapping: \(spec["id"]!)")
    for golden in goldens {
      let native: LatestQuote
      if finnhub && latestMode {
        native = result.latestQuote!
      } else if finnhub {
        let times = parsed["t"] as! [NSNumber]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let index = times.firstIndex {
          formatter.string(from: Date(timeIntervalSince1970: $0.doubleValue)) == golden["date"]
        }!
        for field in ["t", "c", "h", "l"] { parsed[field] = [(parsed[field] as! [Any])[index]] }
        native = try parseFinnhubQuotes(JSONSerialization.data(withJSONObject: parsed)).latestQuote!
        parsed = try JSONSerialization.jsonObject(with: body) as! [String: Any]
      } else {
        var dataset = parsed["dataset_data"] as! [String: Any]
        let rows = dataset["data"] as! [[Any]]
        dataset["data"] = [rows.first { $0[0] as? String == golden["date"] }!]
        native = try parseQuandlQuotes(
          JSONSerialization.data(withJSONObject: ["dataset_data": dataset]),
          closeColumn: spec["closeColumn"] as? String
        ).latestQuote!
      }
      func scaled(_ value: String?) -> String {
        value.map { NSDecimalNumber(decimal: Decimal(string: $0)! * 100_000_000).stringValue }
          ?? "-1"
      }
      try check(
        native.price.date == golden["date"] && scaled(native.price.value) == golden["value"]
          && scaled(native.details.high) == golden["high"]
          && scaled(native.details.low) == golden["low"]
          && (native.details.volume ?? "-1") == golden["volume"],
        "Unchanged original provider OHLC/date/volume: \(spec["id"]!)")
    }
  }
  for json in [
    #"{"s":"ok","t":[1735776000],"c":[],"h":[1],"l":[1]}"#,
    #"{"s":"ok","t":[1735776000.5],"c":[1],"h":[1],"l":[1]}"#,
    #"{"s":"ok","t":[true],"c":[1],"h":[1],"l":[1]}"#,
    #"{"s":"ok","t":[1735776000],"c":["1"],"h":[1],"l":[1]}"#, #"{"s":"denied","error":"secret"}"#,
  ] {
    var rejected = false
    do { _ = try parseFinnhubQuotes(Data(json.utf8)) } catch { rejected = true }
    try check(rejected, "Finnhub malformed/time/aligned-array failure rejects complete update")
  }
  for json in [
    #"{"dataset_data":{"column_names":["Date"],"data":[]}}"#,
    #"{"dataset_data":{"column_names":["Date","Close"],"data":[["2025-02-31",1]]}}"#,
    #"{"dataset_data":{"column_names":["Date","Close","High"],"data":[["2025-01-02",1]]}}"#,
    #"{"dataset_data":{"column_names":["Date","Close"],"data":[["2025-01-02",1],["2025-01-03","bad"]]}}"#,
  ] {
    var rejected = false
    do { _ = try parseQuandlQuotes(Data(json.utf8)) } catch { rejected = true }
    try check(rejected, "Quandl missing columns and malformed later rows reject complete update")
  }
  let firstHistory = specs.first { $0["id"] as? String == "finnhub-historical" }!["body"] as! String
  let firstLatest = specs.first { $0["id"] as? String == "finnhub-latest" }!["body"] as! String
  let nav = specs.first { $0["id"] as? String == "quandl-nav-latest" }!["body"] as! String
  let transport = DatasetFixtureTransport { request in
    let body =
      request.url!.host == "data.nasdaq.com"
      ? nav : request.url!.path == "/api/v1/quote" ? firstLatest : firstHistory
    return DatasetQuoteResponse(data: Data(body.utf8), statusCode: 200)
  }
  let secret = "offline-fixture-token"
  var security = Security(
    id: "dataset", name: "Fixture", currency: "USD", ticker: "AAPL", feed: "FINNHUB-CANDLE")
  let history = try await downloadDatasetQuotes(
    for: security, from: "2025-01-01", apiKey: secret, transport: { try await transport.send($0) })
  let latest = try await downloadDatasetLatestQuote(
    for: security, apiKey: secret, transport: { try await transport.send($0) })
  try check(
    history.prices.count == 2 && latest?.price.date == "2025-01-02"
      && latest?.details.volume == nil, "Finnhub uses separate history and latest endpoints")
  _ = try await downloadDatasetQuotes(
    for: security, from: nil, apiKey: secret, transport: { try await transport.send($0) })
  security.feed = "QUANDL-DATASETS"
  security.ticker = nil
  security.feedProperties = ["QUANDLCODE": "FIXTURE/TEST"]
  _ = try await downloadDatasetQuotes(
    for: security, from: nil, apiKey: secret, transport: { try await transport.send($0) })
  _ = try await downloadDatasetQuotes(
    for: security, from: "2025-01-01", apiKey: secret, transport: { try await transport.send($0) })
  _ = try await downloadDatasetLatestQuote(
    for: security, apiKey: secret, transport: { try await transport.send($0) })
  let requests = await transport.requests
  let urls = requests.map { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)! }
  func query(_ index: Int) -> [String: String] {
    Dictionary(uniqueKeysWithValues: urls[index].queryItems!.map { ($0.name, $0.value!) })
  }
  try check(
    urls[0].host == "api.finnhub.io" && urls[0].path == "/api/v1/stock/candle"
      && query(0)["from"] == "1735689600" && query(0)["resolution"] == "D"
      && query(0)["token"] == secret,
    "Finnhub uses official current HTTPS host and UTC daily boundary")
  try check(
    urls[1].path == "/api/v1/quote" && query(1)["from"] == nil && query(1)["symbol"] == "AAPL",
    "Latest Finnhub request does not reuse daily candle query")
  let defaultStart = Int64(query(2)["from"]!)!
  try check(
    defaultStart % 86400 == 0
      && Int64(Date().timeIntervalSince1970) - defaultStart > 9 * 365 * 86400,
    "Initial Finnhub history starts ten calendar years ago at UTC midnight")
  try check(
    urls[3].host == "data.nasdaq.com" && urls[3].path == "/api/v3/datasets/FIXTURE/TEST/data.json"
      && query(3)["start_date"] == nil && query(3)["api_key"] == secret
      && query(4)["start_date"] == "2025-01-01" && query(5)["limit"] == "1",
    "Quandl full initial dataset, incremental history and latest request contracts")
  for provider in ["FINNHUB-CANDLE", "QUANDL-DATASETS"] {
    security.feed = provider
    security.ticker = "AAPL"
    for status in [403, 429] {
      var message = ""
      do {
        _ = try await downloadDatasetQuotes(
          for: security, from: "2025-01-01", apiKey: secret,
          transport: { _ in DatasetQuoteResponse(data: Data(secret.utf8), statusCode: status) })
      } catch { message = error.localizedDescription }
      try check(
        !message.isEmpty && !message.contains(secret),
        "Premium/rate-limit response does not expose provider token")
    }
  }
  for variant in 0..<4 {
    var bad = security
    bad.feed = variant == 1 ? "FINNHUB-CANDLE" : "QUANDL-DATASETS"
    if variant == 1 { bad.ticker = "../invalid" }
    if variant == 2 { bad.feedProperties = ["QUANDLCODE": "../private/path"] }
    let forbidden = DatasetFixtureTransport { _ in
      throw CheckFailure(description: "Unexpected network request")
    }
    var rejected = false
    do {
      _ = try await downloadDatasetQuotes(
        for: bad, from: variant == 3 ? "2025-02-31" : nil, apiKey: variant == 0 ? nil : secret,
        transport: { try await forbidden.send($0) })
    } catch { rejected = true }
    try check(
      await forbidden.requests.isEmpty && rejected,
      "Invalid provider configuration is rejected before HTTP")
  }
  var message = ""
  do {
    _ = try await downloadDatasetQuotes(
      for: security, from: nil, apiKey: secret,
      transport: { request in throw NSError(domain: request.url!.absoluteString, code: -1) })
  } catch { message = error.localizedDescription }
  try check(
    !message.isEmpty && !message.contains(secret),
    "Transport failure cannot expose a credential-bearing URL")
  let retired = Security(
    id: "retired", name: "Old source", currency: "EUR", feed: "PORTFOLIO-REPORT",
    prices: [Price(date: "2025-01-02", value: "4")])
  for latest in [false, true] {
    var message = ""
    do {
      if latest {
        _ = try await downloadLatestQuote(for: retired)
      } else {
        _ = try await downloadQuotes(for: retired)
      }
    } catch { message = error.localizedDescription }
    try check(
      message.contains("20.11.2025") && message.contains("andere Kursquelle"),
      "Retired original provider is identified before ticker/key/network work")
  }
  return count
}

struct FinnhubQuandlCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.finnhubquandl"
  static func run() async throws -> Int { try await runFinnhubQuandlChecks() }
}
