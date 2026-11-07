import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

func runProviderSeparationChecks() throws -> Int {
  struct Row: Decodable {
    var date: String
    var value: String
  }
  struct Golden: Decodable { var quotes: [Row] }
  let original = try JSONDecoder().decode(
    Golden.self,
    from: Data(
      contentsOf: ReferenceCase(id: "fx/eurostat-float-boundaries").file("oracle/eurostat-float-boundaries")))
  let eurostat = try parseEurostatQuotes(
    Data(contentsOf: ReferenceCase(id: "fx/eurostat-float-boundaries").file("metadata/eurostat-float-boundaries.json")))
  let expected = original.quotes.map {
    Price(
      date: $0.date,
      value: NSDecimalNumber(decimal: Decimal(string: $0.value)! / 100_000_000).stringValue)
  }
  try require(
    eurostat.prices == expected && eurostat.prices.first?.value == "0.00000001",
    "PP Eurostat double rounding matches independent boundary golden")
  let alpha = try parseAlphaVantageQuotes(
    Data("timestamp,open,high,low,close,volume\n2025-01-02,1,1,1,1e3,10\n".utf8))
  let eod = try parseEODQuotes(Data("[{\"date\":\"2025-01-02\",\"close\":\"1e3\"}]".utf8))
  let twelve = try parseTwelveDataQuotes(
    Data("{\"values\":[{\"datetime\":\"2025-01-02\",\"close\":\"1e3\"}]}".utf8))
  let binance = try parseBinanceQuotes(
    Data("[[1735776000000,\"1\",\"1\",\"1\",\"1e3\",\"10\"]]".utf8))
  let mfapi = try parseMFAPIQuotes(
    Data("{\"data\":[{\"date\":\"02-01-2025\",\"nav\":\"1e3\"}]}".utf8))
  try require(
    [alpha, eod, twelve, binance, mfapi].allSatisfy { $0.prices.first?.value == "1000" },
    "provider-specific existing numeric string behavior remains isolated from generic PP parser")
  let generic = try parseJSONQuotes(
    Data("[{\"date\":\"2025-01-02\",\"close\":\"1e3\"}]".utf8),
    properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
  try require(
    generic.prices.first?.value == "1" && !generic.warnings.isEmpty,
    "generic JSON retains PP prefix parsing and warning")
  var rejected = false
  do {
    _ = try parseJSONQuotes(
      Data("[{\"date\":253402300800000,\"close\":1}]".utf8),
      properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
  } catch { rejected = true }
  try require(rejected, "year 10000 is not admitted into generic quote history")
  let lastYear = try parseJSONQuotes(
    Data("[{\"date\":253402214400000,\"close\":1}]".utf8),
    properties: ["GENERIC-JSON-DATE": "$[*].date", "GENERIC-JSON-CLOSE": "$[*].close"])
  try require(
    lastYear.prices.first?.date == "9999-12-31", "last supported calendar year remains available")
  let stringFixture = try Data(
    contentsOf: ReferenceCase(id: "fx/eurostat-string-boundaries").file("metadata/eurostat-string-boundaries.json"))
  let stringOriginal = try JSONDecoder().decode(
    Golden.self,
    from: Data(
      contentsOf: ReferenceCase(id: "fx/eurostat-string-boundaries").file("oracle/eurostat-string-boundaries")))
  let stringExpected = stringOriginal.quotes.map {
    Price(
      date: $0.date,
      value: NSDecimalNumber(decimal: Decimal(string: $0.value)! / 100_000_000).stringValue)
  }
  let stringResult = try parseEurostatQuotes(stringFixture)
  try require(
    stringResult.prices == stringExpected && stringResult.prices.last?.value == "0.00000001",
    "PP Eurostat decimal-string and double rounding golden")
  let invalidString = String(data: stringFixture, encoding: .utf8)!.replacingOccurrences(
    of: "99.75", with: "99.75EUR")
  var suffixRejected = false
  do { _ = try parseEurostatQuotes(Data(invalidString.utf8)) } catch { suffixRejected = true }
  try require(suffixRejected, "Eurostat string suffix is rejected")
  return 7
}

struct ProviderSeparationCheckSuite: CheckSuite {
  static let module: CheckModule = .market
  static let name = "market.providerseparation"
  static func run() async throws -> Int { try runProviderSeparationChecks() }
}
