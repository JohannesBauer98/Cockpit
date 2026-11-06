import Foundation
import PortfolioCore

#if canImport(FoundationXML)
  import FoundationXML
#endif

public struct ECBQuoteSeries: Identifiable, Sendable {
  public let id: String
  public let title: String
}

public let ecbQuoteSeries: [ECBQuoteSeries] = [
  .init(id: "ECB,EST,1.0/B.EU000A2QQF08.CI", title: "€STR – kumulierter Index"),
  .init(id: "€STR/EONIA", title: "€STR / EONIA – kombinierter Index"),
  .init(id: "ECB,EON,1.0/D.EONIA_TO.RATE", title: "EONIA – Zinsindex"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.RT.MM.EURIBOR1MD_.HSTA", title: "EURIBOR 1 Monat"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.RT.MM.EURIBOR3MD_.HSTA", title: "EURIBOR 3 Monate"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.RT.MM.EURIBOR6MD_.HSTA", title: "EURIBOR 6 Monate"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.RT.MM.EURIBOR1YD_.HSTA", title: "EURIBOR 1 Jahr"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.4F.BB.U2_2Y.YLD", title: "Euroraum Staatsanleihen 2 Jahre"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.4F.BB.U2_3Y.YLD", title: "Euroraum Staatsanleihen 3 Jahre"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.4F.BB.U2_5Y.YLD", title: "Euroraum Staatsanleihen 5 Jahre"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.4F.BB.U2_7Y.YLD", title: "Euroraum Staatsanleihen 7 Jahre"),
  .init(id: "ECB,FM,1.0/M.U2.EUR.4F.BB.U2_10Y.YLD", title: "Euroraum Staatsanleihen 10 Jahre"),
  .init(id: "ECB,FM,1.0/M.JP.JPY.4F.BB.JP10YT_RR.YLDA", title: "Japan Staatsanleihen 10 Jahre"),
  .init(id: "ECB,FM,1.0/M.US.USD.4F.BB.US10YT_RR.YLDA", title: "USA Staatsanleihen 10 Jahre"),
  .init(id: "ECB,FM,1.0/M.DK.DKK.DS.MM.CIBOR3M.ASKA", title: "Dänemark Interbank 3 Monate"),
  .init(id: "ECB,FM,1.0/M.SE.SEK.DS.MM.SIBOR3M.ASKA", title: "Schweden Interbank 3 Monate"),
]

private final class ECBSDMXParser: NSObject, XMLParserDelegate {
  var keys: [String: String] = [:]
  var rows: [(String, String)] = []
  var keyCount = 0
  var inKey = false
  var inObservation = false
  var dates: [String] = []
  var values: [String] = []
  var malformed = false
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes: [String: String] = [:]
  ) {
    switch name {
    case "SeriesKey":
      keyCount += 1
      inKey = true
    case "Value" where inKey:
      if let key = attributes["id"], let value = attributes["value"] {
        if keys[key] != nil { malformed = true }
        keys[key] = value
      }
    case "Obs":
      if inObservation { malformed = true }
      inObservation = true
      dates = []
      values = []
    case "ObsDimension" where inObservation:
      dates.append(attributes["value"] ?? "")
    case "ObsValue" where inObservation:
      values.append(attributes["value"] ?? "")
    default: break
    }
  }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if name == "SeriesKey" { inKey = false }
    if name == "Obs" {
      if dates.count == 1 && values.count == 1 {
        rows.append((dates[0], values[0]))
      } else {
        malformed = true
      }
      inObservation = false
    }
  }
}

private func ecbMaturity(_ provider: String?) throws -> InterestRateMaturity {
  guard let provider else { return .overnight }
  switch provider {
  case "EURIBOR1MD_": return .oneMonth
  case "EURIBOR2MD_": return .twoMonths
  case "EURIBOR3MD_", "JPY3MFSR_", "USD3MFSR_", "CIBOR3M", "SIBOR3M": return .threeMonths
  case "EURIBOR6MD_": return .sixMonths
  case "EURIBOR1YD_": return .oneYear
  case "U2_2Y": return .twoYears
  case "U2_3Y": return .threeYears
  case "U2_5Y": return .fiveYears
  case "U2_7Y": return .sevenYears
  case "U2_10Y", "JP10YT_RR", "US10YT_RR": return .tenYears
  default:
    throw MarketDataError.invalid("Die Zinslaufzeit dieser EZB-Reihe wird nicht unterstützt.")
  }
}

private struct ParsedECBSeries {
  var points: [InterestRatePoint]
  var provider: String?
  var eonia: Bool
  var frequency: String?
  var latest: Date
}

private func extractECBDataPortal(_ data: Data) throws -> ParsedECBSeries {
  guard data.count <= 64 * 1024 * 1024, let xml = String(data: data, encoding: .utf8),
    !xml.uppercased().contains("<!DOCTYPE"), !xml.uppercased().contains("<!ENTITY")
  else {
    throw MarketDataError.invalid("Die EZB-SDMX-Datei ist ungültig.")
  }
  let delegate = ECBSDMXParser()
  let parser = XMLParser(data: data)
  parser.shouldProcessNamespaces = true
  parser.shouldResolveExternalEntities = false
  parser.delegate = delegate
  guard parser.parse(), delegate.keyCount == 1, !delegate.malformed, !delegate.rows.isEmpty else {
    throw MarketDataError.invalid("Es wird genau eine vollständige EZB-SDMX-Datenreihe benötigt.")
  }
  let provider = delegate.keys["PROVIDER_FM_ID"]
  let eonia = delegate.keys["EONIA_ITEM"] != nil
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  format.isLenient = false
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  var points: [InterestRatePoint] = []
  var latest = Date.distantPast
  for (rawDate, rawValue) in delegate.rows {
    let dateText = rawDate.count == 7 ? rawDate + "-01" : rawDate
    guard var date = format.date(from: dateText), format.string(from: date) == dateText else {
      throw MarketDataError.invalid("Eine EZB-Beobachtung enthält ein ungültiges Datum.")
    }
    // PP interprets each FM monthly average as the next month's first day.
    if provider != nil { date = calendar.date(byAdding: .month, value: 1, to: date)! }
    latest = max(latest, date)
    if rawValue == "NaN" { continue }
    guard
      rawValue.range(of: "^[+-]?[0-9]+(\\.[0-9]+)?([eE][+-]?[0-9]+)?$", options: .regularExpression)
        != nil,
      let value = Decimal(string: rawValue, locale: Locale(identifier: "en_US_POSIX")), !value.isNaN
    else {
      throw MarketDataError.invalid("Eine EZB-Beobachtung enthält keinen gültigen Zahlenwert.")
    }
    points.append(
      .init(date: format.string(from: date), rate: NSDecimalNumber(decimal: value).stringValue))
  }
  guard !points.isEmpty else {
    throw MarketDataError.invalid("Die EZB-Reihe enthält keine Zahlenwerte.")
  }
  return ParsedECBSeries(
    points: points, provider: provider, eonia: eonia,
    frequency: delegate.keys["FREQ"], latest: latest)
}

public func parseECBDataPortalQuotes(_ data: Data) throws -> QuoteResult {
  let series = try extractECBDataPortal(data)
  var points = series.points
  if series.eonia {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = calendar.timeZone
    format.dateFormat = "yyyy-MM-dd"
    var next = calendar.date(byAdding: .day, value: 1, to: series.latest)!
    while try isMarketHoliday(format.string(from: next), calendar: "TARGET2") {
      next = calendar.date(byAdding: .day, value: 1, to: next)!
    }
    points.append(.init(date: format.string(from: next), rate: "0"))
  }
  let prices: [Price]
  if series.provider != nil || series.eonia {
    let interval: InterestRateInterval
    switch series.frequency {
    case "B", "D": interval = .daily
    case "M": interval = .monthly
    default:
      throw MarketDataError.invalid("Die Frequenz dieser EZB-Zinsreihe wird nicht unterstützt.")
    }
    prices = try convertInterestRatesToPrices(
      points, interval: interval, maturity: ecbMaturity(series.provider))
  } else {
    prices = points.map {
      var value = Decimal(string: $0.rate)!
      var rounded = Decimal()
      NSDecimalRound(&rounded, &value, 8, .plain)
      return Price(date: $0.date, value: NSDecimalNumber(decimal: rounded).stringValue)
    }
  }
  return QuoteResult(prices: prices.sorted { $0.date < $1.date }, source: "EZB Data Portal")
}

public func downloadECBDataPortalQuotes(for security: Security) async throws -> QuoteResult {
  if security.ticker == "€STR/EONIA" {
    async let estr = downloadECBSeriesXML("ECB,EST,1.0/B.EU000A2QQF08.CI")
    async let eonia = downloadECBSeriesXML("ECB,EON,1.0/D.EONIA_TO.RATE")
    return try parseCombinedECBQuotes(estr: await estr, eonia: await eonia)
  }
  guard let series = security.ticker,
    series.range(of: "^[A-Za-z0-9,._/-]+$", options: .regularExpression) != nil,
    !series.contains(".."), series.contains("/")
  else {
    throw MarketDataError.invalid(
      "Bitte eine einzelne EZB-Datenreihenkennung hinterlegen."
    )
  }
  return try parseECBDataPortalQuotes(await downloadECBSeriesXML(series))
}

public func parseCombinedECBQuotes(estr: Data, eonia: Data) throws -> QuoteResult {
  let current = try parseECBDataPortalQuotes(estr)
  let previous = try extractECBDataPortal(eonia)
  guard previous.eonia else {
    throw MarketDataError.invalid("Die Vorlaufreihe enthält keine EONIA-Zinsen.")
  }
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.timeZone = TimeZone(secondsFromGMT: 0)
  format.dateFormat = "yyyy-MM-dd"
  let historic = try convertEONIAToEstrPrehistory(
    previous.points,
    lastObservationDate: format.string(from: previous.latest))
  return QuoteResult(
    prices: (historic + current.prices).sorted { $0.date < $1.date }, source: "EZB €STR / EONIA")
}

private func downloadECBSeriesXML(_ series: String) async throws -> Data {
  var url = URLComponents(string: "https://data-api.ecb.europa.eu")!
  url.path = "/service/data/" + series
  var request = URLRequest(url: url.url!)
  request.setValue("application/vnd.sdmx.genericdata+xml;version=2.1", forHTTPHeaderField: "Accept")
  request.timeoutInterval = 50
  let session = URLSession(
    configuration: .ephemeral, delegate: APIQuoteRedirectGuard(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  let (data, response) = try await boundedResponse(
    for: request, session: session, limit: 64 * 1024 * 1024)
  guard (response as? HTTPURLResponse)?.statusCode == 200 else {
    throw MarketDataError.invalid("Die EZB-Datenreihe ist momentan nicht verfügbar.")
  }
  return data
}
