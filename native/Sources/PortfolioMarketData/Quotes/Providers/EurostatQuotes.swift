import Foundation
import PortfolioCore

public let eurostatHICPIdentity = "prc_hicp_minr@I25/TOTAL"

/// Eurostat JSON-stat carries positions separately from values, including holes.
public func parseEurostatQuotes(_ data: Data) throws -> QuoteResult {
  guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let values = root["value"] as? [String: Any],
    let dimensions = root["dimension"] as? [String: Any],
    let time = dimensions["time"] as? [String: Any],
    let category = time["category"] as? [String: Any],
    let indices = category["index"] as? [String: Any], !indices.isEmpty
  else {
    throw MarketDataError.invalid("Eurostat liefert keine vollständige HICP-Indexreihe.")
  }
  for (dimension, expected) in [("unit", "I25"), ("coicop18", "TOTAL")] {
    guard let item = dimensions[dimension] as? [String: Any],
      let category = item["category"] as? [String: Any],
      let codes = category["index"] as? [String: Any], codes.count == 1, codes[expected] != nil
    else {
      throw MarketDataError.invalid(
        "Die Eurostat-Indexbasis entspricht nicht dem erwarteten Gesamtindex 2025 = 100.")
    }
  }
  if let names = root["id"] as? [String], let sizes = root["size"] as? [Int] {
    guard names.count == sizes.count, zip(names, sizes).allSatisfy({ $0.0 == "time" || $0.1 == 1 })
    else {
      throw MarketDataError.invalid("Es wird genau eine Eurostat-Region pro Wertpapier benötigt.")
    }
  }
  var records: [[String: Any]] = []
  var positions: Set<Int> = []
  for (month, position) in indices {
    guard month.range(of: "^[0-9]{4}-(0[1-9]|1[0-2])$", options: .regularExpression) != nil,
      let year = Int(month.prefix(4)), (1...9999).contains(year),
      let number = position as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
      number.doubleValue == Double(number.intValue), number.intValue >= 0,
      positions.insert(number.intValue).inserted
    else {
      throw MarketDataError.invalid("Eurostat liefert eine ungültige Monatszuordnung.")
    }
    if let value = values[String(number.intValue)] {
      records.append(["date": month + "-01", "value": value])
    }
  }
  guard positions == Set(0..<indices.count),
    values.keys.allSatisfy({ Int($0).map(positions.contains) == true })
  else {
    throw MarketDataError.invalid("Eurostat-Datums- und Zahlenreihen passen nicht zusammen.")
  }
  var prices: [Price] = []
  for record in records {
    try Task.checkCancellation()
    let text: String?
    if let number = record["value"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
      text = number.stringValue
    } else if let string = record["value"] as? String,
      string.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil
    {
      text = string
    } else {
      text = nil
    }
    guard let date = record["date"] as? String, let text,
      let value = try floatingQuoteValue(text),
      let decimal = Decimal(string: value), decimal > 0
    else {
      throw MarketDataError.invalid(
        "Eurostat enthält ungültige Indexwerte. Die bisherige Historie bleibt erhalten.")
    }
    prices.append(Price(date: date, value: value))
  }
  guard !prices.isEmpty else { throw MarketDataError.invalid("Eurostat liefert keine Indexwerte.") }
  var result = QuoteResult(
    prices: prices.sorted { $0.date < $1.date }, source: "Eurostat HICP · 2025 = 100")
  result.historicalDataIdentity = eurostatHICPIdentity
  return result
}

public func downloadEurostatQuotes(for security: Security) async throws -> QuoteResult {
  guard let region = security.ticker?.uppercased(),
    region.range(of: "^[A-Z0-9_]{2,12}$", options: .regularExpression) != nil
  else {
    throw MarketDataError.invalid(
      "Bitte den Eurostat-Regionscode hinterlegen, zum Beispiel DE oder EA.")
  }
  var components = URLComponents(
    string: "https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/prc_hicp_minr")!
  components.queryItems = [
    .init(name: "format", value: "JSON"), .init(name: "coicop18", value: "TOTAL"),
    .init(name: "geo", value: region), .init(name: "unit", value: "I25"),
    .init(name: "lang", value: "EN"),
  ]
  var request = URLRequest(url: components.url!)
  request.timeoutInterval = 50
  let session = URLSession(
    configuration: .ephemeral, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 20 * 1024 * 1024)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else {
    throw MarketDataError.invalid("Die Eurostat-Indexreihe ist momentan nicht verfügbar.")
  }
  return try parseEurostatQuotes(data)
}
