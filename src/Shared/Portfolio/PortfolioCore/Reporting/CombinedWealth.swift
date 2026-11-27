import Foundation

public struct CombinedWealth: Sendable {
  public let securities: Decimal?
  public let cash: Decimal?
  public let estate: RealEstateSummary
  public let propertiesHeld: Int
  public let propertiesPlanned: Int

  public var financialAssets: Decimal? { Self.sum(securities, cash) }
  public var grossAssets: Decimal? { Self.sum(financialAssets, estate.value) }
  public var outstandingDebt: Decimal? { Self.sum(estate.debt, estate.constructionDebt) }
  public var propertyContribution: Decimal? {
    Self.sum(estate.equity, estate.constructionDebt.map { -$0 })
  }
  public var netWorth: Decimal? { Self.sum(financialAssets, propertyContribution) }

  public init(overview: Overview, document: PortfolioDocument) {
    self.init(overview: overview, document: document, fx: try? PortfolioFX(document))
  }

  init(overview: Overview, document: PortfolioDocument, fx: PortfolioFX?) {
    let day = overview.date
    securities = overview.securitiesValue.flatMap { try? decimal($0) }
    cash = overview.cashValue.flatMap { try? decimal($0) }
    estate = RealEstateSummary(document: document, at: day, from: String(day.prefix(7)) + "-01", fx: fx)
    let properties = document.realEstate ?? []
    propertiesHeld = properties.filter { $0.belongsToHoldings(at: day) }.count
    propertiesPlanned = properties.filter { $0.status == .planning }.count
  }

  public struct Point: Sendable, Equatable {
    public let day: String
    public let financialAssets: Decimal?
    public let propertyEquity: Decimal?
    package let constructionDebtOnRecordedDate: Decimal?

    public var netWorth: Decimal? { CombinedWealth.sum(financialAssets, propertyEquity) }
  }

  public static func history(overview: Overview, document: PortfolioDocument, from: String?) throws -> [Point] {
    try history(overview: overview, document: document, from: from, fx: try? PortfolioFX(document))
  }

  static func history(overview: Overview, document: PortfolioDocument, from: String?, fx: PortfolioFX?) throws -> [Point] {
    let end = overview.date
    let current = overview.totalValue.flatMap { try? decimal($0) }
    var amounts = Dictionary(overview.timeline.filter { $0.date < end }.map { point in
      (point.date, point.value.isFinite ? (try? decimal(String(point.value))) : nil)
    }, uniquingKeysWith: { _, last in last })
    amounts[end] = .some(current)

    let properties = document.realEstate ?? []
    let entries = properties.flatMap(\.entries)
    let constructionDebtDates = Set(properties.flatMap { property in
      property.entries.filter { entry in
        !entry.planned && (entry.kind == .balance || entry.kind.isDebtMovement)
          && property.isBeforeHandover(at: entry.day)
      }.map(\.day)
    })
    let estateEvents: Set<RealEstateKind> = [.acquisition, .sale, .valuation, .balance, .draw, .payment, .payoff]
    let firstFinancialBooking = document.transactions.map { localDay($0.date) }.min()
    let statusDates = properties.flatMap { [$0.archivedOn, $0.handoverDay].compactMap { $0 } }.filter { $0 <= end }
    let dates = Set(amounts.keys).union(statusDates).union(from.map { [$0] } ?? []).union(entries.lazy.filter { entry in
      !entry.planned && estateEvents.contains(entry.kind) && entry.day < end && (from.map { $0 <= entry.day } ?? true)
    }.map(\.day))
    var result: [Point] = []
    var precedingConstructionDebt: Decimal?
    for day in dates.sorted() where from.map({ $0 <= day }) ?? true {
      try Task.checkCancellation()
      let estate = RealEstateSummary(document: document, at: day, from: nil, fx: fx)
      let amount: Decimal?
      if let quoted = amounts[day] { amount = quoted }
      else if firstFinancialBooking == nil || firstFinancialBooking.map({ day < $0 }) == true { amount = 0 }
      else { amount = nil }
      let recordsConstructionDebt = constructionDebtDates.contains(day)
        && estate.constructionDebt != precedingConstructionDebt
        && (precedingConstructionDebt != nil || (estate.constructionDebt ?? 0) > 0)
      result.append(Point(day: day, financialAssets: amount,
        propertyEquity: Self.sum(estate.equity, estate.constructionDebt.map { -$0 }),
        constructionDebtOnRecordedDate: recordsConstructionDebt ? estate.constructionDebt : nil))
      precedingConstructionDebt = estate.constructionDebt
    }
    return result
  }

  public struct Gap: Identifiable, Sendable, Equatable {
    public enum Kind: String, Sendable { case quote, exchangeRate, appraisal, balance, unavailable }
    public enum Target: Sendable, Equatable {
      case security(String), account(String), property(UUID, loan: Bool), portfolio
    }
    public let kind: Kind
    public let target: Target
    public let name: String
    public let day: String
    public let currencyPair: String?
    public var id: String { "\(day)-\(kind.rawValue)-\(target)-\(name)" }
  }

  public static func gaps(overview: Overview, document: PortfolioDocument) -> [Gap] {
    gaps(overview: overview, document: document, fx: try? PortfolioFX(document))
  }

  static func gaps(overview: Overview, document: PortfolioDocument, fx: PortfolioFX?) -> [Gap] {
    let day = overview.date
    let target = overview.baseCurrency
    func missingRate(_ code: String) -> Bool {
      code != target && (try? fx?.rate(from: code, to: target, date: day)) == nil
    }
    func pair(_ code: String) -> String { "\(code)/\(target)" }
    var gaps: [Gap] = []
    if overview.securitiesValue == nil {
      let portfolios = Dictionary(document.portfolios.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
      for holding in overview.holdings {
        let name = holding.portfolioId.flatMap { portfolios[$0] }.map { "\($0) · \(holding.name)" } ?? holding.name
        if holding.price == nil {
          gaps.append(.init(kind: .quote, target: .security(holding.securityId), name: name, day: day, currencyPair: nil))
        } else if missingRate(holding.currency) {
          gaps.append(.init(kind: .exchangeRate, target: .security(holding.securityId), name: name,
            day: day, currencyPair: pair(holding.currency)))
        }
      }
    }
    if overview.cashValue == nil {
      for account in overview.balances where (try? decimal(account.balance)) != 0 && missingRate(account.currency) {
        gaps.append(.init(kind: .exchangeRate, target: .account(account.accountId), name: account.name,
          day: day, currencyPair: pair(account.currency)))
      }
    }
    if overview.totalValue == nil && gaps.isEmpty {
      gaps.append(.init(kind: .unavailable, target: .portfolio, name: "", day: day, currencyPair: nil))
    }
    for property in document.realEstate ?? [] where property.belongsToHoldings(at: day) {
      let value = property.value(at: day)
      let debt = property.debt(at: day, in: document)
      if value == nil {
        gaps.append(.init(kind: .appraisal, target: .property(property.id, loan: false), name: property.name,
          day: day, currencyPair: nil))
      }
      if debt == nil {
        gaps.append(.init(kind: .balance, target: .property(property.id, loan: true), name: property.name,
          day: day, currencyPair: nil))
      }
      if (value.map { $0 != 0 } == true || debt.map { $0 != 0 } == true) && missingRate(property.currency) {
        gaps.append(.init(kind: .exchangeRate, target: .property(property.id, loan: false), name: property.name,
          day: day, currencyPair: pair(property.currency)))
      }
    }
    for property in document.realEstate ?? [] where property.isBeforeHandover(at: day) {
      let debt = property.constructionLoanDebt(at: day, in: document)
      if debt == nil {
        gaps.append(.init(kind: .balance, target: .property(property.id, loan: true), name: property.name,
          day: day, currencyPair: nil))
      } else if debt != 0 && missingRate(property.currency) {
        gaps.append(.init(kind: .exchangeRate, target: .property(property.id, loan: true), name: property.name,
          day: day, currencyPair: pair(property.currency)))
      }
    }
    var seen: Set<String> = []
    return gaps.filter { seen.insert($0.id).inserted }
  }

  private static func sum(_ first: Decimal?, _ second: Decimal?) -> Decimal? {
    first.flatMap { a in second.map { a + $0 } }
  }
}

/// A valuation and its FX index, shared by the independently loaded sections of the combined overview.
package struct CombinedWealthReport: Sendable {
  package struct History: Sendable {
    package let points: [CombinedWealth.Point]
    package let gaps: [CombinedWealth.Gap]
  }

  package let wealth: CombinedWealth
  package let gaps: [CombinedWealth.Gap]
  private let document: PortfolioDocument
  private let overview: Overview
  private let rates: RateBook

  package init(document: PortfolioDocument, day: String) throws {
    self.document = document
    rates = try RateBook(document.exchangeRates ?? [])
    try Task.checkCancellation()
    overview = try calculateOverviewSnapshot(document, options: OverviewOptions(date: day, from: day), rates: rates)
    let fx = PortfolioFX(book: rates)
    wealth = CombinedWealth(overview: overview, document: document, fx: fx)
    gaps = CombinedWealth.gaps(overview: overview, document: document, fx: fx)
  }

  package func history(from: String?) throws -> History {
    let day = overview.date
    var report = overview
    let options = OverviewOptions(date: day, from: from)
    report.timeline = try calculatePerformance(document, options: options, rates: rates).timeline
    let fx = PortfolioFX(book: rates)
    let points = try CombinedWealth.history(overview: report, document: document, from: from, fx: fx)
    let missing = points.last { $0.day < day && $0.netWorth == nil }
    let historicalGaps: [CombinedWealth.Gap]
    if let missing {
      try Task.checkCancellation()
      let options = OverviewOptions(date: missing.day, from: missing.day)
      let historical = try? calculateOverviewSnapshot(document, options: options, rates: rates)
      historicalGaps = historical.map { CombinedWealth.gaps(overview: $0, document: document, fx: fx) } ?? []
    } else {
      historicalGaps = []
    }
    return History(points: points, gaps: historicalGaps)
  }

  package func classification(_ id: String) throws -> TaxonomyAllocation {
    guard let taxonomy = document.taxonomies.first(where: { $0.id == id }) else {
      throw PortfolioCalculationError.unsupported("Taxonomie nicht gefunden.")
    }
    let options = OverviewOptions(date: overview.date, from: overview.date)
    return try calculateTaxonomyAllocation(document, taxonomy: taxonomy, options: options, overview: overview, rates: rates)
  }
}
