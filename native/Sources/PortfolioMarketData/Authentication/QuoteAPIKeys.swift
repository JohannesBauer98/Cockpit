import Foundation

public enum QuoteAPIProvider: String, CaseIterable, Identifiable, Sendable {
  case alphaVantage = "ALPHAVANTAGE"
  case eodHistoricalData = "EODHISTORICALDATA"
  case twelveData = "TWELVEDATA"
  case coinGecko = "COINGECKO"
  case sifting = "SIFTING"
  case leeway = "LEEWAY"
  case finnhub = "FINNHUB-CANDLE"
  case quandl = "QUANDL-DATASETS"
  case divvyDiary = "DIVVYDIARY"
  public var id: String { rawValue }
  public var title: String {
    switch self {
    case .alphaVantage: "Alpha Vantage"
    case .eodHistoricalData: "EOD Historical Data"
    case .twelveData: "Twelve Data"
    case .coinGecko: "CoinGecko Demo API"
    case .sifting: "Sifting"
    case .leeway: "Leeway"
    case .finnhub: "Finnhub"
    case .quandl: "Nasdaq Data Link (Quandl)"
    case .divvyDiary: "DivvyDiary"
    }
  }
}

@MainActor public enum QuoteAPIKeyStore {
  private static func item(_ provider: QuoteAPIProvider) -> KeychainSecret {
    KeychainSecret(service: "de.johannes.vermoegen.quote-api", account: provider.rawValue)
  }
  public static func contains(_ provider: QuoteAPIProvider) -> Bool { item(provider).contains() }
  public static func read(_ provider: QuoteAPIProvider) throws -> String? {
    try item(provider).read()
  }
  public static func save(_ key: String, for provider: QuoteAPIProvider) throws {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      try item(provider).delete()
      return
    }
    guard trimmed.count <= 4096,
      trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
    else {
      throw MarketDataError.invalid("Der API-Schlüssel enthält ungültige Zeichen.")
    }
    try item(provider).write(trimmed)
  }
}
