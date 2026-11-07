import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private actor DividendFixtureTransport {
  var requests: [URLRequest] = []
  let reply: @Sendable (URLRequest) throws -> DividendTransportResponse
  init(_ reply: @escaping @Sendable (URLRequest) throws -> DividendTransportResponse) {
    self.reply = reply
  }
  func send(_ request: URLRequest) throws -> DividendTransportResponse {
    requests.append(request)
    return try reply(request)
  }
}

func runDividendProviderChecks() async throws -> Int {
  var count = 0
  func check(_ condition: Bool, _ message: String) throws {
    try require(condition, message)
    count += 1
  }
  let root = CheckPaths.repository
  let fixtures =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "dividends/dividend-provider-fixtures").file("metadata/dividend-provider-fixtures.json")))
    as! [String: Any]
  let oracle =
    try JSONSerialization.jsonObject(
      with: Data(
        contentsOf: ReferenceCase(id: "dividends/dividend-provider-fixtures").file("oracle/dividend-provider-fixtures"))) as! [String: Any]
  var specs = fixtures["cases"] as! [[String: Any]]
  var goldens = oracle["cases"] as! [[String: Any]]
  let environment = ProcessInfo.processInfo.environment
  guard
    (environment["PP_DIVIDEND_CASES_FILE"] == nil)
      == (environment["PP_DIVIDEND_ORACLE_FILE"] == nil)
  else {
    throw CheckFailure(
      description:
        "Öffentlicher Dividendenvergleich benötigt sowohl Eingaben als auch Originalreferenz.")
  }
  if let publicCases = environment["PP_DIVIDEND_CASES_FILE"],
    let publicOracle = environment["PP_DIVIDEND_ORACLE_FILE"]
  {
    let source =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: publicCases)))
      as! [String: Any]
    let expected =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: publicOracle)))
      as! [String: Any]
    specs += source["cases"] as! [[String: Any]]
    goldens += expected["cases"] as! [[String: Any]]
  }
  try check(
    Set(specs.map { $0["id"] as! String }) == Set(goldens.map { $0["id"] as! String })
      && Set(specs.map { $0["id"] as! String }).count == specs.count
      && Set(goldens.map { $0["id"] as! String }).count == goldens.count,
    "Every dividend provider fixture has an independent original result")
  for spec in specs {
    let golden = goldens.first { $0["id"] as! String == spec["id"] as! String }!
    let body = Data((spec["body"] as! String).utf8)
    if golden["error"] != nil {
      var rejected = false
      do { _ = try parseDivvyDiaryDividends(body) } catch { rejected = true }
      try check(rejected, "Malformed dividend fixture is rejected like original: \(spec["id"]!)")
    } else {
      let events = try parseDivvyDiaryDividends(body)
      let expected = golden["events"] as! [[String: Any]]
      try check(events.count == expected.count, "Original dividend event count: \(spec["id"]!)")
      for (event, row) in zip(events, expected) {
        let cents = NSDecimalNumber(decimal: Decimal(string: event.amount!)! * 100).stringValue
        try check(
          event.date == (row["date"] as? String ?? "")
            && event.paymentDate == row["paymentDate"] as? String
            && cents == row["amount"] as? String && event.currency == row["currency"] as? String
            && event.source == row["source"] as? String && event.type == row["type"] as? String,
          "Unchanged original dividend parser date, amount, currency and source: \(spec["id"]!)")
      }
    }
  }
  for body in [
    #"{"dividends":[{"exDate":"2025-02-29","payDate":null,"amount":1,"currency":"EUR"}]}"#,
    #"{"dividends":[{"exDate":true,"amount":1,"currency":"EUR"}]}"#,
    #"{"dividends":[{"amount":true,"currency":"EUR"}]}"#,
    #"{"dividends":[{"amount":"1","currency":"EUR"}]}"#,
    #"{"dividends":[{"amount":1e100,"currency":"EUR"}]}"#,
    #"{"dividends":[{"amount":1,"currency":"EUR"},{"amount":1,"currency":"secret-token"}]}"#,
  ] {
    var rejected = false
    do { _ = try parseDivvyDiaryDividends(Data(body.utf8)) } catch { rejected = true }
    try check(rejected, "Malformed dividend row rejects the complete update")
  }
  let body = Data((specs.first { $0["id"] as? String == "normal" }!["body"] as! String).utf8)
  let secret = "offline-dividend-secret"
  let cache = DividendResponseCache()
  let transport = DividendFixtureTransport { _ in
    DividendTransportResponse(data: body, statusCode: 200)
  }
  var security = Security(id: "dividend", name: "Fixture", currency: "EUR", isin: "US0378331005")
  let events = try await downloadDivvyDiaryDividends(
    for: security, apiKey: secret, transport: { try await transport.send($0) }, cache: cache)
  let cached = try await downloadDivvyDiaryDividends(
    for: security, apiKey: secret, transport: { try await transport.send($0) }, cache: cache)
  let requests = await transport.requests
  let request = requests[0]
  try check(
    requests.count == 1 && cached == events, "Complete successful dividend response is reused")
  try check(
    request.url?.absoluteString == "https://api.divvydiary.com/symbols/US0378331005"
      && request.value(forHTTPHeaderField: "X-API-Key") == secret && request.httpBody == nil
      && !(request.url?.absoluteString.contains(secret) ?? true),
    "Divvy request sends only ISIN plus header credential, no portfolio payload")
  _ = try await downloadDivvyDiaryDividends(
    for: security, apiKey: secret + "-rotated", transport: { try await transport.send($0) },
    cache: cache)
  security.isin = "US5949181045"
  _ = try await downloadDivvyDiaryDividends(
    for: security, apiKey: secret, transport: { try await transport.send($0) }, cache: cache)
  try check(
    await transport.requests.count == 3,
    "Credential and ISIN changes do not reuse other dividend responses")
  let forbidden = DividendFixtureTransport { _ in throw CheckFailure(description: "Unexpected HTTP")
  }
  var missing = security
  missing.isin = nil
  let none = try await downloadDivvyDiaryDividends(
    for: missing, apiKey: secret, transport: { try await forbidden.send($0) })
  try check(
    none.isEmpty && !canRequestDividendEvents(for: missing),
    "Missing ISIN is an explicit no-op without HTTP")
  for variant in 0..<4 {
    var invalid = security
    if variant == 1 { invalid.isin = "../private" }
    var rejected = false
    do {
      _ = try await downloadDivvyDiaryDividends(
        for: invalid,
        apiKey: variant == 0 ? nil : variant == 2 ? "bad\nheader" : variant == 3 ? "" : secret,
        transport: { try await forbidden.send($0) })
    } catch { rejected = true }
    let sent = await forbidden.requests
    try check(rejected && sent.isEmpty, "Invalid dividend configuration is rejected before HTTP")
  }
  for status in [401, 403, 429, 500] {
    var message = ""
    do {
      _ = try await downloadDivvyDiaryDividends(
        for: security, apiKey: secret,
        transport: { _ in DividendTransportResponse(data: Data(secret.utf8), statusCode: status) })
    } catch { message = error.localizedDescription }
    try check(
      !message.isEmpty && !message.contains(secret),
      "Dividend HTTP errors never expose body credentials")
  }
  var message = ""
  do {
    _ = try await downloadDivvyDiaryDividends(
      for: security, apiKey: secret, transport: { _ in throw NSError(domain: secret, code: -1) })
  } catch { message = error.localizedDescription }
  try check(!message.isEmpty && !message.contains(secret), "Dividend transport errors are redacted")
  let failures = DividendFixtureTransport { _ in
    DividendTransportResponse(data: Data("malformed".utf8), statusCode: 200)
  }
  let failedCache = DividendResponseCache()
  for _ in 0..<2 {
    do {
      _ = try await downloadDivvyDiaryDividends(
        for: security, apiKey: secret, transport: { try await failures.send($0) },
        cache: failedCache)
    } catch {}
  }
  try check(await failures.requests.count == 2, "Invalid dividend responses are never cached")
  let cancelledCache = DividendResponseCache()
  let cancelled = Task {
    do {
      _ = try await downloadDivvyDiaryDividends(
        for: security, apiKey: secret,
        transport: { _ in
          withUnsafeCurrentTask { $0?.cancel() }
          return DividendTransportResponse(data: body, statusCode: 200)
        }, cache: cancelledCache)
      return false
    } catch is CancellationError { return true } catch { return false }
  }
  try check(await cancelled.value, "Cancellation after HTTP prevents applying dividend response")
  let cancelledKey = DividendResponseCache.key(isin: security.isin!, credential: secret)
  try check(
    await cancelledCache.lookup(key: cancelledKey) == nil,
    "Cancelled dividend response is not cached")
  let emptyTransport = DividendFixtureTransport { _ in
    DividendTransportResponse(data: Data(#"{"dividends":[]}"#.utf8), statusCode: 200)
  }
  let emptyCache = DividendResponseCache()
  for _ in 0..<2 {
    _ = try await downloadDivvyDiaryDividends(
      for: security, apiKey: secret, transport: { try await emptyTransport.send($0) },
      cache: emptyCache)
  }
  try check(
    await emptyTransport.requests.count == 1,
    "Valid empty dividend response is cached but does not clear events")
  let time = Date(timeIntervalSince1970: 1_000)
  let bounded = DividendResponseCache(lifetime: 10, capacity: 2)
  await bounded.store(events, key: "a", now: time)
  await bounded.store(events, key: "b", now: time)
  _ = await bounded.lookup(key: "a", now: time)
  await bounded.store(events, key: "c", now: time)
  let a = await bounded.lookup(key: "a", now: time)
  let b = await bounded.lookup(key: "b", now: time)
  try check(a != nil && b == nil, "Dividend cache evicts least recently used response")
  try check(
    await bounded.lookup(key: "a", now: time.addingTimeInterval(10)) == nil,
    "Dividend cache expires at boundary")
  var snapshot = security
  snapshot.events = [events[0]]
  snapshot.events![0].sourcePath = "/security/events/dividendEvent"
  var current = snapshot
  current.events!.append(
    SecurityEvent(date: "2025-01-01", type: "NOTE", details: "Concurrent note"))
  current.latest = Price(date: "2025-01-01", value: "99")
  let merged = try mergeDownloadedDividendEvents(events, snapshot: snapshot, into: &current)
  try check(
    merged.changed && merged.added == 1 && merged.removed == 0
      && current.events![0].sourcePath == snapshot.events![0].sourcePath
      && current.events!.contains { $0.details == "Concurrent note" }
      && current.latest?.value == "99",
    "Dividend merge preserves concurrent notes, prices and retained XML source paths")
  for variant in 0..<3 {
    var changed = snapshot
    if variant == 0 { changed.isin = "US0378331005" }
    if variant == 1 { changed.id = "other" }
    if variant == 2 { changed.events![0].amount = "999" }
    let before = changed
    var rejected = false
    do { _ = try mergeDownloadedDividendEvents(events, snapshot: snapshot, into: &changed) } catch {
      rejected = true
    }
    try check(
      rejected && changed == before,
      "Changed source or dividend state rejects stale response atomically")
  }
  return count
}

struct DividendProviderCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.dividendprovider"
  static func run() async throws -> Int { try await runDividendProviderChecks() }
}
