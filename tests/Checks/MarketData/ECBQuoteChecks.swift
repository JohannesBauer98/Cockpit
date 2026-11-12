import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioMarketData

private struct ECBQuoteOracle: Decodable {
  struct Row: Decodable {
    var date: String
    var value: String
  }
  var quotes: [Row]
  var errors: [String]
}
private struct ECBQuoteCase: Decodable {
  var xml: String
  var oracle: String
}

func runECBQuoteChecks() throws -> Int {
  func compare(_ xml: String, _ oracle: String) throws -> Int {
    let result = try parseECBDataPortalQuotes(Data(contentsOf: ReferenceCase.resolve(xml)))
    let expected = try JSONDecoder().decode(
      ECBQuoteOracle.self,
      from: Data(contentsOf: ReferenceCase.resolve(oracle)))
    guard expected.errors.isEmpty else {
      throw CheckFailure(description: "ECB-Original enthält Fehler")
    }
    let prices = expected.quotes.map { row in
      Price(
        date: row.date,
        value: NSDecimalNumber(decimal: Decimal(string: row.value)! / 100_000_000).stringValue)
    }.sorted { $0.date < $1.date }
    try require(
      result.prices == prices,
      "EZB-SDMX-Datum und achtstelliger Kurs stimmen mit Original überein: \(xml)")
    return prices.count
  }
  for name in ["index", "overnight", "monthly"] {
    _ = try compare("reference/ecb-sdmx-\(name).xml", "reference/ecb-sdmx-\(name).pp-0.90.0.json")
  }
  var rejected = false
  do { _ = try parseECBDataPortalQuotes(Data("<!DOCTYPE Data><Data/>".utf8)) } catch {
    rejected = true
  }
  try require(rejected, "EZB-SDMX-DTD wird vor XML-Verarbeitung abgewiesen")
  let index = try String(contentsOf: ReferenceCase(id: "fx/ecb-sdmx-index").file("input/ecb-sdmx-index"), encoding: .utf8)
  rejected = false
  do {
    _ = try parseECBDataPortalQuotes(
      Data(index.replacingOccurrences(of: "</Data>", with: "<generic:SeriesKey/></Data>").utf8))
  } catch { rejected = true }
  try require(
    rejected, "Mehrere EZB-Reihen werden nicht versehentlich zu einem Wertpapier vermischt")
  var count = 5
  if let path = ProcessInfo.processInfo.environment["PP_ECB_QUOTE_CASES"] {
    let cases = try JSONDecoder().decode(
      [ECBQuoteCase].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    var prices = 0
    for entry in cases { prices += try compare(entry.xml, entry.oracle) }
    print("EZB-Originalvergleich: \(cases.count) öffentliche Reihen, \(prices) Kurse identisch.")
    count += cases.count
  }
  let env = ProcessInfo.processInfo.environment
  if let estr = env["PP_ECB_COMBINED_ESTR"], let eonia = env["PP_ECB_COMBINED_EONIA"],
    let oracle = env["PP_ECB_COMBINED_ORACLE"]
  {
    let actual = try parseCombinedECBQuotes(
      estr: Data(contentsOf: URL(fileURLWithPath: estr)),
      eonia: Data(contentsOf: URL(fileURLWithPath: eonia)))
    let expected = try JSONDecoder().decode(
      ECBQuoteOracle.self, from: Data(contentsOf: ReferenceCase.resolve(oracle)))
    let prices = expected.quotes.map {
      Price(date: $0.date,
        value: NSDecimalNumber(decimal: Decimal(string: $0.value)! / 100_000_000).stringValue)
    }.sorted { $0.date < $1.date }
    try require(expected.errors.isEmpty && actual.prices == prices,
      "Kombinierte EONIA-/€STR-Reihe stimmt für sämtliche Originalantworten mit PP überein")
    print("Kombinierter EZB-Originalvergleich: \(prices.count) Kurse identisch.")
    count += 1
  }
  return count
}
