import Foundation

public struct MarketDataFreshness: Sendable, Equatable {
  public struct Item: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable { case current, outdated, missing, unknownCalendar }
    public let id: String
    public let name: String
    public let date: String?
    public let expectedDate: String?
    public let state: State
  }

  public let valuationDate: String
  public let quotes: [Item]
  public let exchangeRates: [Item]
  public var isCurrent: Bool { (quotes + exchangeRates).allSatisfy { $0.state == .current } }
  public var isRequired: Bool { !quotes.isEmpty || !exchangeRates.isEmpty }
}

/// Freshness of inputs used by this valuation, independent of network activity.
/// Today's session is still in progress: require the last completed trading day.
/// Historical valuations require their own trading day, including market holidays.
public func calculateMarketDataFreshness(
  _ document: PortfolioDocument, overview: Overview, today: String
) throws -> MarketDataFreshness {
  let date = overview.date
  guard validDay(date), validDay(today) else {
    throw PortfolioCalculationError.invalidDate(validDay(date) ? today : date)
  }
  let yesterday = dayString(utcCalendar().date(byAdding: .day, value: -1, to: parseDay(today)!)!)
  let through = date > today ? date : min(date, yesterday)
  func expected(_ calendar: String) -> String? {
    var day = through
    for _ in 0..<370 {
      guard let holiday = try? isMarketHoliday(day, calendar: calendar) else { return nil }
      if !holiday { return day }
      day = dayString(utcCalendar().date(byAdding: .day, value: -1, to: parseDay(day)!)!)
    }
    return nil
  }
  func item(_ id: String, _ name: String, _ saved: String?, _ required: String?)
    -> MarketDataFreshness.Item
  {
    let state: MarketDataFreshness.Item.State
    if required == nil { state = .unknownCalendar }
    else if saved == nil || !validDay(saved!) || saved! > date || saved! > today { state = .missing }
    else { state = saved! >= required! ? .current : .outdated }
    return .init(id: id, name: name, date: saved, expectedDate: required, state: state)
  }
  let held = Set(overview.holdings.map(\.securityId))
  let securities = document.securities.filter { held.contains($0.id) }
  let quotes = try securities.filter { !$0.skipsQuoteUpdates }.map { security in
    let price = quote(security, date)
    let saved = try price.flatMap { try decimal($0.value) > 0 && validDay($0.date) ? $0.date : nil }
    let calendar = security.calendar.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
    return item(security.id, security.name, saved, expected(calendar))
  }
  let rates = try RateBook(document.exchangeRates ?? [])
  var currencies = Set(securities.map(\.currency))
  for balance in overview.balances where try decimal(balance.balance) != 0 {
    currencies.insert(balance.currency)
  }
  currencies.remove(overview.baseCurrency)
  let fx = currencies.sorted().map { currency in
    item(currency, currency + "/" + overview.baseCurrency,
      rates.rateDate(currency, overview.baseCurrency, date), expected("TARGET2"))
  }
  return MarketDataFreshness(valuationDate: date, quotes: quotes, exchangeRates: fx)
}
