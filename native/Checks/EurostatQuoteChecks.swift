import Foundation
import PortfolioCore
import PortfolioMarketData

func runEurostatQuoteChecks() throws -> Int {
  let json =
    #"{"id":["unit","coicop18","geo","time"],"size":[1,1,1,3],"dimension":{"unit":{"category":{"index":{"I25":0}}},"coicop18":{"category":{"index":{"TOTAL":0}}},"time":{"category":{"index":{"2025-03":2,"2025-01":0,"2025-02":1}}}},"value":{"0":99.75,"2":100.25}}"#
  let result = try parseEurostatQuotes(Data(json.utf8))
  try require(
    result.prices == [
      .init(date: "2025-01-01", value: "99.75"), .init(date: "2025-03-01", value: "100.25"),
    ],
    "Eurostat ordnet sparse Zahlenwerte anhand ihrer Monatsindizes zu")
  var rejected = false
  do {
    _ = try parseEurostatQuotes(Data(json.replacingOccurrences(of: "I25", with: "I15").utf8))
  } catch { rejected = true }
  try require(rejected, "Alte Eurostat-Indexbasis wird nicht als Basis2025 eingetragen")
  let old = Security(
    id: "index", name: "Inflation", currency: "EUR", ticker: "DE", feed: "EUROSTATHICP",
    prices: [.init(date: "1990-01-01", value: "170")])
  var updated = old
  try mergeDownloadedQuotes(result, snapshot: old, into: &updated)
  try require(
    updated.prices == result.prices
      && updated.feedProperties?["HISTORICAL-DATA-IDENTITY"] == eurostatHICPIdentity,
    "Neue Eurostat-Indexbasis ersetzt die alte Reihe vollständig wie PP und speichert ihre Identität"
  )
  var edited = old
  edited.prices.append(.init(date: "1991-01-01", value: "180"))
  let preserved = edited
  rejected = false
  do { try mergeDownloadedQuotes(result, snapshot: old, into: &edited) } catch { rejected = true }
  try require(
    rejected && edited == preserved,
    "Ein Indexbasiswechsel überschreibt keine gleichzeitige manuelle Kursänderung")
  let snapshot = updated
  let sameBasis = QuoteResult(
    prices: [.init(date: "2025-04-01", value: "100.4")], source: "Eurostat",
    historicalDataIdentity: eurostatHICPIdentity)
  try mergeDownloadedQuotes(sameBasis, snapshot: snapshot, into: &updated)
  try require(
    updated.prices.count == 3 && updated.prices.first == snapshot.prices.first,
    "Bei gleicher Indexbasis werden neue Kurse ergänzt und ältere Kurse erhalten")
  var count = 5
  if let jsonPath = ProcessInfo.processInfo.environment["PP_EUROSTAT_JSON"],
    let oraclePath = ProcessInfo.processInfo.environment["PP_EUROSTAT_ORACLE"]
  {
    let actual = try parseEurostatQuotes(Data(contentsOf: URL(fileURLWithPath: jsonPath)))
    let original =
      try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: oraclePath)))
      as! [String: Any]
    let expected = (original["quotes"] as! [[String: String]]).map {
      Price(
        date: $0["date"]!,
        value: NSDecimalNumber(decimal: Decimal(string: $0["value"]!)! / 100_000_000).stringValue)
    }.sorted { $0.date < $1.date }
    try require(
      actual.prices == expected,
      "Sämtliche öffentlichen Eurostat-Monatskurse stimmen mit Original überein")
    print("Eurostat-Originalvergleich: \(expected.count) Monatskurse identisch.")
    count += 1
  }
  return count
}
