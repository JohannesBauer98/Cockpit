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
    "Aufruf: PortfolioCLI import <XML> <SQLite> [EZB-XML] | export <SQLite> <XML> | inspect <XML> | quotes <FEED> <SYMBOL> <WÄHRUNG> [BEGINN] | search <ANBIETER> <SUCHTEXT> [--demo]"
  )
}
do {
  switch command {
  case "import":
    guard arguments.count >= 3 else { fail("Import benötigt XML-Quelldatei und SQLite-Ziel.") }
    let store = try PortfolioStore(url: URL(fileURLWithPath: arguments[2]))
    let old = try store.read()
    guard old.accounts.isEmpty && old.transactions.isEmpty && old.securities.isEmpty else {
      fail(
        "Die Zieldatenbank enthält bereits Daten. Import bitte über die App mit Rückgängig-Funktion ausführen."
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
      description: "Erstimport", recordHistory: false)
    print(
      "Importiert: \(document.securities.count) Wertpapiere, \(document.accounts.count) Konten, \(document.transactions.count) Buchungen."
    )
  case "export":
    guard arguments.count == 3 else { fail("Export benötigt SQLite-Quelldatei und XML-Ziel.") }
    let source = try PortfolioStore.readBackup(URL(fileURLWithPath: arguments[1]))
    try exportPortfolioXML(source.document).write(
      to: URL(fileURLWithPath: arguments[2]), atomically: true, encoding: .utf8)
    print("PP-XML exportiert.")
  case "inspect":
    guard arguments.count == 2 else { fail("Inspektion benötigt eine XML-Quelldatei.") }
    let document = try parsePortfolioXML(String(contentsOfFile: arguments[1], encoding: .utf8))
    try LedgerCommands.validate(document)
    print(
      "XML \(document.version): \(document.securities.count) Wertpapiere, \(document.accounts.count) Konten, \(document.portfolios.count) Depots, \(document.transactions.count) Buchungen."
    )
  case "search":
    guard arguments.count == 3 || (arguments.count == 4 && arguments[3] == "--demo") else {
      fail(
        "Suche benötigt Anbieter und Suchtext; optional --demo für den öffentlichen Twelve-Data-Demo-Zugang."
      )
    }
    guard !arguments.contains("--demo") || arguments[1] == "TWELVEDATA" else {
      fail("Der dokumentierte öffentliche Such-Demo-Zugang gilt nur für Twelve Data.")
    }
    let response = try await searchSecuritiesResponse(
      query: arguments[2], provider: arguments[1],
      apiKey: arguments.contains("--demo") ? "demo" : nil)
    let matches = response.results
    print("\(arguments[1]): \(matches.count) Suchtreffer.")
    for warning in response.warnings { print("Hinweis: \(warning)") }
    if response.moreResultsAvailable { print("Weitere Treffer verfügbar; Suchbegriff verfeinern.") }
    for match in matches.prefix(5) {
      print("\(match.symbol) · \(match.currency ?? "Währung offen") · \(match.provider)")
    }
  case "quotes", "latest":
    guard arguments.count >= 4 else {
      fail("Kursabfrage benötigt Kursanbieter, Ticker und Währung.")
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
          "\(latest.source): \(latest.price.date), \(latest.price.value) \(security.currency); Tageshoch \(latest.details.high ?? "–"), Tagestief \(latest.details.low ?? "–"), Volumen \(latest.details.volume ?? "–")."
        )
        for warning in latest.warnings { print(warning) }
      } else {
        print("Kein separater aktueller Kurs verfügbar.")
      }
      break
    }
    let result = try await downloadQuotes(
      for: security, from: arguments.count >= 5 ? arguments[4] : "2026-01-01",
      apiKey: arguments.contains("--demo") ? "demo" : nil)
    print(
      "\(result.source): \(result.prices.count) Kurse, \(result.prices.first?.date ?? "–") bis \(result.prices.last?.date ?? "–")."
    )
    for warning in result.warnings { print(warning) }
  default: fail("Unbekannter Befehl: \(command)")
  }
} catch { fail(error.localizedDescription) }
