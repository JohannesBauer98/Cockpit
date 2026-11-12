import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}
let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
  fail(
    "Usage: PortfolioCLI import <XML> <SQLite> [ECB-XML] | export <SQLite> <XML> | inspect <XML> | quotes <FEED> <SYMBOL> <CURRENCY> [START] | search <PROVIDER> <QUERY> [--demo]"
  )
}
do {
  switch command {
  case "import":
    guard arguments.count >= 3 else { fail("Import requires a source XML file and a destination SQLite database.") }
    let store = try PortfolioStore(url: URL(fileURLWithPath: arguments[2]))
    let old = try store.read()
    guard old.accounts.isEmpty && old.transactions.isEmpty && old.securities.isEmpty else {
      fail(
        "The destination database already contains data. Use the app to import with undo support."
      )
    }
    var document = try parsePortfolioXML(String(contentsOfFile: arguments[1], encoding: .utf8))
    if arguments.count >= 4 {
      let currencies = Set(
        document.accounts.map(\.currency) + document.securities.map(\.currency) + [
          document.baseCurrency
        ])
      document.exchangeRates = try parseECBRates(
        Data(contentsOf: URL(fileURLWithPath: arguments[3])), currencies: currencies)
    }
    try LedgerCommands.validate(document)
    try store.save(
      document, name: URL(fileURLWithPath: arguments[1]).deletingPathExtension().lastPathComponent,
      description: "Initial import", recordHistory: false)
    print(
      "Imported: \(document.securities.count) securities, \(document.accounts.count) accounts, \(document.transactions.count) transactions."
    )
  case "export":
    guard arguments.count == 3 else { fail("Export requires a source SQLite database and a destination XML file.") }
    let source = try PortfolioStore.readBackup(URL(fileURLWithPath: arguments[1]))
    try exportPortfolioXML(source.document).write(
      to: URL(fileURLWithPath: arguments[2]), atomically: true, encoding: .utf8)
    print("Exported PP XML.")
  case "inspect":
    guard arguments.count == 2 else { fail("Inspect requires a source XML file.") }
    let document = try parsePortfolioXML(String(contentsOfFile: arguments[1], encoding: .utf8))
    try LedgerCommands.validate(document)
    print(
      "XML \(document.version): \(document.securities.count) securities, \(document.accounts.count) accounts, \(document.portfolios.count) portfolios, \(document.transactions.count) transactions."
    )
  case "search":
    guard arguments.count == 3 || (arguments.count == 4 && arguments[3] == "--demo") else {
      fail(
        "Search requires a provider and a query. Use --demo for Twelve Data’s public demo."
      )
    }
    guard !arguments.contains("--demo") || arguments[1] == "TWELVEDATA" else {
      fail("Public demo search is available for Twelve Data.")
    }
    let response = try await searchSecuritiesResponse(
      query: arguments[2], provider: arguments[1],
      apiKey: arguments.contains("--demo") ? "demo" : nil)
    let matches = response.results
    print("\(arguments[1]): \(matches.count) search results.")
    for warning in response.warnings { print("Warning: \(warning)") }
    if response.moreResultsAvailable { print("More results are available. Refine the query.") }
    for match in matches.prefix(5) {
      print("\(match.symbol) · \(match.currency ?? "Unknown currency") · \(match.provider)")
    }
  case "quotes", "latest":
    guard arguments.count >= 4 else {
      fail("A quote request requires a provider, ticker and currency.")
    }
    let security = Security(
      id: "public-feed-check", name: arguments[2], currency: arguments[3],
      isin: arguments[1] == "AMFIINDIA" ? arguments[2] : nil, ticker: arguments[2],
      feed: arguments[1],
      feedUrl: arguments[1] == "CREDITSUISSE_HTML_TABLE" ? arguments[2] : nil,
      feedProperties: arguments[1] == "MFAPI" ? ["SCHEMECODE": arguments[2]] : nil)
    if command == "latest" {
      if let latest = try await downloadLatestQuote(
        for: security,
        apiKey: arguments.contains("--demo") ? "demo" : nil)
      {
        print(
          "\(latest.source): \(latest.price.date), \(latest.price.value) \(security.currency); high \(latest.details.high ?? "–"), low \(latest.details.low ?? "–"), volume \(latest.details.volume ?? "–")."
        )
        for warning in latest.warnings { print(warning) }
      } else {
        print("The provider returned no separate latest quote.")
      }
      break
    }
    let result = try await downloadQuotes(
      for: security, from: arguments.count >= 5 ? arguments[4] : "2026-01-01",
      apiKey: arguments.contains("--demo") ? "demo" : nil)
    print(
      "\(result.source): \(result.prices.count) quotes, \(result.prices.first?.date ?? "–") to \(result.prices.last?.date ?? "–")."
    )
    for warning in result.warnings { print(warning) }
  default: fail("Unknown command: \(command)")
  }
} catch { fail(error.localizedDescription) }
