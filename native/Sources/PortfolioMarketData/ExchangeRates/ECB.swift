import Foundation
import PortfolioCore

#if canImport(FoundationXML)
  import FoundationXML
#endif

public enum MarketDataError: Error, LocalizedError {
  case invalid(String)
  case responseTooLarge
  public var errorDescription: String? {
    if case .invalid(let text) = self { return text }
    return "Die Antwort des Dienstes ist zu groß."
  }
}

private final class ECBParser: NSObject, XMLParserDelegate {
  var date: String?
  var rates: [ExchangeRate] = []
  let currencies: Set<String>?
  init(currencies: Set<String>?) { self.currencies = currencies }
  func parser(
    _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?, attributes: [String: String] = [:]
  ) {
    guard elementName == "Cube" else { return }
    if let day = attributes["time"] { date = day }
    if let currency = attributes["currency"], let rate = attributes["rate"], let date,
      currencies?.contains(currency) != false,
      let amount = Decimal(string: rate, locale: Locale(identifier: "en_US_POSIX")), amount > 0
    {
      rates.append(ExchangeRate(date: date, baseCurrency: "EUR", currency: currency, rate: rate))
    }
  }
}
public func parseECBRates(_ data: Data, currencies: Set<String>? = nil) throws -> [ExchangeRate] {
  guard data.count <= 64 * 1024 * 1024, let text = String(data: data, encoding: .utf8),
    !text.uppercased().contains("<!DOCTYPE"), !text.uppercased().contains("<!ENTITY")
  else { throw MarketDataError.invalid("Die Wechselkursdatei ist ungültig.") }
  let delegate = ECBParser(currencies: currencies)
  let parser = XMLParser(data: data)
  parser.shouldResolveExternalEntities = false
  parser.delegate = delegate
  guard parser.parse(), !delegate.rates.isEmpty else {
    throw MarketDataError.invalid("Keine gültigen EZB-Wechselkurse gefunden.")
  }
  return delegate.rates.sorted {
    $0.date == $1.date ? $0.currency < $1.currency : $0.date < $1.date
  }
}
public func downloadECBRates(currencies: Set<String>? = nil) async throws -> [ExchangeRate] {
  let url = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist.xml")!
  var request = URLRequest(url: url)
  request.timeoutInterval = 45
  let (data, response) = try await boundedResponse(
    for: request, session: .shared, limit: 64 * 1024 * 1024)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else {
    throw MarketDataError.invalid("Die EZB-Wechselkurse sind momentan nicht erreichbar.")
  }
  return try parseECBRates(data, currencies: currencies)
}
