import Foundation

public struct Price: Codable, Sendable, Equatable {
  public var date: String
  public var value: String
  public init(date: String, value: String) {
    self.date = date
    self.value = value
  }
}
public struct SecurityEvent: Codable, Sendable, Equatable {
  public var date: String
  public var type: String
  public var details: String?
  public var source: String?
  public var paymentDate: String?
  public var amount: String?
  public var currency: String?
  public var sourcePath: String?
  public init(
    date: String, type: String, details: String? = nil, source: String? = nil,
    paymentDate: String? = nil, amount: String? = nil, currency: String? = nil,
    sourcePath: String? = nil
  ) {
    self.date = date
    self.type = type
    self.details = details
    self.source = source
    self.paymentDate = paymentDate
    self.amount = amount
    self.currency = currency
    self.sourcePath = sourcePath
  }
}
public struct SecurityAttributeDefinition: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var kind: String
  public var target: String
  public var sourcePath: String?
  public init(id: String, name: String, kind: String, target: String, sourcePath: String? = nil) {
    self.id = id
    self.name = name
    self.kind = kind
    self.target = target
    self.sourcePath = sourcePath
  }
}
public struct SecurityAttributeValue: Codable, Sendable, Equatable {
  public var kind: String
  public var date: String?
  public var limit: String?
  public var relationalOperator: String?
  public var sourcePath: String?
  public init(
    kind: String, date: String? = nil, limit: String? = nil, relationalOperator: String? = nil,
    sourcePath: String? = nil
  ) {
    self.kind = kind
    self.date = date
    self.limit = limit
    self.relationalOperator = relationalOperator
    self.sourcePath = sourcePath
  }
}
/// Optional fields of PP's latest quote; nil field means PP NOT_AVAILABLE (-1).
public struct LatestQuoteDetails: Codable, Sendable, Equatable {
  public var high: String?
  public var low: String?
  public var volume: String?
  public init(high: String? = nil, low: String? = nil, volume: String? = nil) {
    self.high = high
    self.low = low
    self.volume = volume
  }
}
public struct Security: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var currency: String
  public var isin: String?
  public var wkn: String?
  public var ticker: String?
  public var calendar: String?
  public var feed: String?
  public var feedUrl: String?
  public var note: String?
  public var retired: Bool?
  public var latestFeed: String?
  public var latestFeedURL: String?
  public var feedProperties: [String: String]?
  public var prices: [Price]
  public var latest: Price?
  public var latestDetails: LatestQuoteDetails?
  public var events: [SecurityEvent]?
  public var attributes: [String: String]?
  public var typedAttributes: [String: SecurityAttributeValue]?
  public var sourcePath: String?

  /// Stored in PP's extensible feed properties so Cockpit can restore it from either file format.
  public var skipsQuoteUpdates: Bool {
    get { feedProperties?[Self.skipQuoteUpdatesKey] == "true" }
    set {
      guard newValue != skipsQuoteUpdates else { return }
      var properties = feedProperties ?? [:]
      properties[Self.skipQuoteUpdatesKey] = newValue ? "true" : nil
      feedProperties = properties.isEmpty ? nil : properties
    }
  }
  private static let skipQuoteUpdatesKey = "COCKPIT-SKIP-QUOTE-UPDATES"

  public init(
    id: String, name: String, currency: String, isin: String? = nil, wkn: String? = nil,
    ticker: String? = nil, calendar: String? = nil, feed: String? = nil, feedUrl: String? = nil,
    note: String? = nil, retired: Bool? = nil, latestFeed: String? = nil,
    latestFeedURL: String? = nil, feedProperties: [String: String]? = nil, prices: [Price] = [],
    latest: Price? = nil, events: [SecurityEvent]? = nil, attributes: [String: String]? = nil,
    sourcePath: String? = nil, typedAttributes: [String: SecurityAttributeValue]? = nil,
    latestDetails: LatestQuoteDetails? = nil
  ) {
    self.id = id
    self.name = name
    self.currency = currency
    self.isin = isin
    self.wkn = wkn
    self.ticker = ticker
    self.calendar = calendar
    self.feed = feed
    self.feedUrl = feedUrl
    self.note = note
    self.retired = retired
    self.latestFeed = latestFeed
    self.latestFeedURL = latestFeedURL
    self.feedProperties = feedProperties
    self.prices = prices
    self.latest = latest
    self.latestDetails = latestDetails
    self.events = events
    self.attributes = attributes
    self.typedAttributes = typedAttributes
    self.sourcePath = sourcePath
  }
}
public struct Account: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var currency: String
  public var note: String?
  public var retired: Bool?
  public var sourcePath: String?
  public init(
    id: String, name: String, currency: String, note: String? = nil, retired: Bool? = nil,
    sourcePath: String? = nil
  ) {
    self.id = id
    self.name = name
    self.currency = currency
    self.note = note
    self.retired = retired
    self.sourcePath = sourcePath
  }
}
public struct Portfolio: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var referenceAccountId: String?
  public var note: String?
  public var retired: Bool?
  public var sourcePath: String?
  public init(
    id: String, name: String, referenceAccountId: String? = nil, note: String? = nil,
    retired: Bool? = nil, sourcePath: String? = nil
  ) {
    self.id = id
    self.name = name
    self.referenceAccountId = referenceAccountId
    self.note = note
    self.retired = retired
    self.sourcePath = sourcePath
  }
}
public struct TransactionUnit: Codable, Sendable, Equatable {
  public var type: String
  public var amount: String
  public var currency: String
  public var forexAmount: String?
  public var forexCurrency: String?
  public var exchangeRate: String?
  public init(
    type: String, amount: String, currency: String, forexAmount: String? = nil,
    forexCurrency: String? = nil, exchangeRate: String? = nil
  ) {
    self.type = type
    self.amount = amount
    self.currency = currency
    self.forexAmount = forexAmount
    self.forexCurrency = forexCurrency
    self.exchangeRate = exchangeRate
  }
}
public struct Transaction: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var ownerType: String
  public var ownerId: String
  public var type: String
  public var date: String
  public var amount: String
  public var currency: String
  public var shares: String
  public var securityId: String?
  public var note: String?
  public var crossEntryId: String?
  public var units: [TransactionUnit]
  public var sourcePath: String?
  /// Original PP LocalDateTime; nil means no recorded ex-date.
  public var exDate: String?
  public init(
    id: String, ownerType: String, ownerId: String, type: String, date: String, amount: String,
    currency: String, shares: String, securityId: String? = nil, note: String? = nil,
    crossEntryId: String? = nil, units: [TransactionUnit] = [], sourcePath: String? = nil,
    exDate: String? = nil
  ) {
    self.id = id
    self.ownerType = ownerType
    self.ownerId = ownerId
    self.type = type
    self.date = date
    self.amount = amount
    self.currency = currency
    self.shares = shares
    self.securityId = securityId
    self.note = note
    self.crossEntryId = crossEntryId
    self.units = units
    self.sourcePath = sourcePath
    self.exDate = exDate
  }
}
public struct ClassificationAssignment: Codable, Sendable, Equatable {
  public var vehicleId: String
  public var weight: String
  public var rank: Int?
  public init(vehicleId: String, weight: String, rank: Int? = nil) {
    self.vehicleId = vehicleId
    self.weight = weight
    self.rank = rank
  }
}
public struct Classification: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var color: String?
  public var weight: String?
  public var children: [Classification]
  public var assignments: [ClassificationAssignment]
  public init(
    id: String, name: String, color: String? = nil, weight: String? = nil,
    children: [Classification] = [], assignments: [ClassificationAssignment] = []
  ) {
    self.id = id
    self.name = name
    self.color = color
    self.weight = weight
    self.children = children
    self.assignments = assignments
  }
}
public struct Taxonomy: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var root: Classification
  public init(id: String, name: String, root: Classification) {
    self.id = id
    self.name = name
    self.root = root
  }
}
public struct Watchlist: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var securityIds: [String]
  public init(id: String, name: String, securityIds: [String] = []) {
    self.id = id
    self.name = name
    self.securityIds = securityIds
  }
}
public struct InvestmentPlan: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var note: String?
  public var securityId: String?
  public var portfolioId: String?
  public var accountId: String?
  public var autoGenerate: Bool
  public var start: String
  public var interval: Int
  public var amount: String
  public var fees: String
  public var taxes: String
  public var type: String?
  public var transactionIds: [String]
  /// Nominal months of individually booked occurrences, keyed by the linked transaction ID.
  public var manuallyBookedMonths: [String: String]?
  public var sourcePath: String?
  public init(
    id: String, name: String, note: String? = nil, securityId: String? = nil,
    portfolioId: String? = nil, accountId: String? = nil, autoGenerate: Bool = false, start: String,
    interval: Int = 1, amount: String, fees: String = "0", taxes: String = "0", type: String? = nil,
    transactionIds: [String] = [], manuallyBookedMonths: [String: String]? = nil,
    sourcePath: String? = nil
  ) {
    self.id = id
    self.name = name
    self.note = note
    self.securityId = securityId
    self.portfolioId = portfolioId
    self.accountId = accountId
    self.autoGenerate = autoGenerate
    self.start = start
    self.interval = interval
    self.amount = amount
    self.fees = fees
    self.taxes = taxes
    self.type = type
    self.transactionIds = transactionIds
    self.manuallyBookedMonths = manuallyBookedMonths
    self.sourcePath = sourcePath
  }
}
public struct DashboardWidget: Codable, Sendable, Equatable {
  public var type: String
  public var label: String?
  public var configuration: [String: String]
  public var sourcePath: String?
  public init(
    type: String, label: String? = nil, configuration: [String: String] = [:],
    sourcePath: String? = nil
  ) {
    self.type = type
    self.label = label
    self.configuration = configuration
    self.sourcePath = sourcePath
  }
}
public struct DashboardColumn: Codable, Sendable, Equatable {
  public var weight: Int
  public var widgets: [DashboardWidget]
  public var sourcePath: String?
  public init(weight: Int = 1, widgets: [DashboardWidget] = [], sourcePath: String? = nil) {
    self.weight = weight
    self.widgets = widgets
    self.sourcePath = sourcePath
  }
}
public struct Dashboard: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var name: String
  public var configuration: [String: String]
  public var columns: [DashboardColumn]
  public var sourcePath: String?
  public init(
    id: String, name: String, configuration: [String: String] = [:],
    columns: [DashboardColumn] = [], sourcePath: String? = nil
  ) {
    self.id = id
    self.name = name
    self.configuration = configuration
    self.columns = columns
    self.sourcePath = sourcePath
  }
}
public struct ExchangeRate: Codable, Sendable, Equatable {
  public var date: String
  public var baseCurrency: String
  public var currency: String
  public var rate: String
  public init(date: String, baseCurrency: String, currency: String, rate: String) {
    self.date = date
    self.baseCurrency = baseCurrency
    self.currency = currency
    self.rate = rate
  }
}
public struct PortfolioDocument: Codable, Sendable, Equatable {
  public var version: Int
  public var baseCurrency: String
  public var securities: [Security]
  public var accounts: [Account]
  public var portfolios: [Portfolio]
  public var transactions: [Transaction]
  public var taxonomies: [Taxonomy]
  public var watchlists: [Watchlist]
  public var plans: [InvestmentPlan]
  public var dashboards: [Dashboard]
  public var rawXml: String?
  public var warnings: [String]
  public var exchangeRates: [ExchangeRate]?
  public var properties: [String: String]?
  public var securityAttributeDefinitions: [SecurityAttributeDefinition]?
  public var portfolioGroups: [PortfolioGroup]?
  public var portfolioGroupsMetadataVersion: Int?
  public var transactionMetadataVersion: Int?
  public var chartProfiles: [ChartProfile]?
  public var chartProfilesMetadataVersion: Int?
  public var realEstate: [RealEstateProperty]?
  public init(
    version: Int = 70, baseCurrency: String = "EUR", securities: [Security] = [],
    accounts: [Account] = [], portfolios: [Portfolio] = [], transactions: [Transaction] = [],
    taxonomies: [Taxonomy] = [], watchlists: [Watchlist] = [], plans: [InvestmentPlan] = [],
    dashboards: [Dashboard] = [], rawXml: String? = nil, warnings: [String] = [],
    exchangeRates: [ExchangeRate]? = nil, properties: [String: String]? = nil,
    securityAttributeDefinitions: [SecurityAttributeDefinition]? = nil,
    portfolioGroups: [PortfolioGroup]? = nil, portfolioGroupsMetadataVersion: Int? = nil,
    transactionMetadataVersion: Int? = nil, chartProfiles: [ChartProfile]? = nil,
    chartProfilesMetadataVersion: Int? = nil,
    realEstate: [RealEstateProperty]? = nil
  ) {
    self.version = version
    self.baseCurrency = baseCurrency
    self.securities = securities
    self.accounts = accounts
    self.portfolios = portfolios
    self.transactions = transactions
    self.taxonomies = taxonomies
    self.watchlists = watchlists
    self.plans = plans
    self.dashboards = dashboards
    self.rawXml = rawXml
    self.warnings = warnings
    self.exchangeRates = exchangeRates
    self.properties = properties
    self.securityAttributeDefinitions = securityAttributeDefinitions
    self.portfolioGroups = portfolioGroups
    self.portfolioGroupsMetadataVersion = portfolioGroupsMetadataVersion
    self.transactionMetadataVersion = transactionMetadataVersion
    self.chartProfiles = chartProfiles
    self.chartProfilesMetadataVersion = chartProfilesMetadataVersion
    self.realEstate = realEstate
  }
}
public struct Holding: Codable, Sendable, Equatable {
  public var securityId: String
  public var name: String
  public var currency: String
  public var shares: String
  public var price: String?
  public var value: String?
  public var costBasis: String?
  public var gain: String?
  public var gainPercent: Double?
  public var portfolioId: String?
  public var warnings: [String]
  /// Historical purchase basis in the overview's report currency.
  public var costBasisInReportCurrency: String? = nil
}
public struct AccountBalance: Codable, Sendable, Equatable {
  public var accountId: String
  public var name: String
  public var currency: String
  public var balance: String
}
public struct TimelinePoint: Codable, Sendable, Equatable {
  public var date: String
  public var value: Double
  public var invested: Double
  public var returnPercent: Double?
  public var absoluteInvested: Double? = nil
  public var inbound: Double? = nil
  public var outbound: Double? = nil
  public var earningsGross: Double? = nil
  public var earningsNet: Double? = nil
  public var dividendsGross: Double? = nil
  public var dividendsNet: Double? = nil
  public var interestGross: Double? = nil
  public var interestNet: Double? = nil
  public var interestCreditsGross: Double? = nil
  public var interestCreditsNet: Double? = nil
  public var interestCharges: Double? = nil
  public var fees: Double? = nil
  public var taxes: Double? = nil
  public var buys: Double? = nil
  public var sells: Double? = nil
}
public struct Overview: Codable, Sendable, Equatable {
  public var date: String
  public var baseCurrency: String
  public var totalValue: String?
  public var securitiesValue: String?
  public var cashValue: String?
  public var invested: String?
  public var earnings: String?
  public var gain: String?
  public var gainPercent: Double?
  public var irr: Double?
  public var twr: Double?
  public var holdings: [Holding]
  public var balances: [AccountBalance]
  public var timeline: [TimelinePoint]
  public var warnings: [String]
}
public struct OverviewOptions: Sendable, Equatable {
  public var date: String
  public var from: String?
  public var portfolioId: String?
  public var accountId: String?
  public var currency: String?
  public var costMethod: String
  public var includeReferenceAccount: Bool
  public init(
    date: String, from: String? = nil, portfolioId: String? = nil, accountId: String? = nil,
    currency: String? = nil, costMethod: String = "fifo", includeReferenceAccount: Bool = true
  ) {
    self.date = date
    self.from = from
    self.portfolioId = portfolioId
    self.accountId = accountId
    self.currency = currency
    self.costMethod = costMethod
    self.includeReferenceAccount = includeReferenceAccount
  }
}
