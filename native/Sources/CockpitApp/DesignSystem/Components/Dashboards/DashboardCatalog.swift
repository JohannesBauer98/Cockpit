import AppContracts
import AppInterface
import Foundation
import PortfolioCore

/// Identifiers are serialized by Portfolio Performance and must keep their original spelling.
package enum DashboardWidgetKind: String, CaseIterable, Identifiable, Sendable {
  case heading = "HEADING"
  case description = "DESCRIPTION"
  case totalSum = "TOTAL_SUM"
  case ttwr = "TTWROR"
  case ttwrAnnualized = "TTWROR_ANNUALIZED"
  case irr = "IRR"
  case absoluteChange = "ABSOLUTE_CHANGE"
  case delta = "DELTA"
  case absoluteDelta = "ABSOLUTE_DELTA"
  case savings = "SAVINGS"
  case monthlyTransfers = "MONTHLY_PN_TRANSFERS"
  case investedCapital = "INVESTED_CAPITAL"
  case fire = "FIRE"
  case absoluteInvestedCapital = "ABSOLUTE_INVESTED_CAPITAL"
  case ratio = "RATIO"
  case maxDrawdown = "MAXDRAWDOWN"
  case currentDrawdown = "CURRENT_DRAWDOWN"
  case drawdownDuration = "MAXDRAWDOWNDURATION"
  case drawdownChart = "DRAWDOWN_CHART"
  case volatility = "VOLATILITY"
  case annualVolatility = "ANNUALIZED_VOLATILITY"
  case sharpe = "SHARPE_RATIO"
  case semiVolatility = "SEMIVOLATILITY"
  case calculation = "CALCULATION"
  case topContributors = "PERFORMANCE_TOP_CONTRIBUTORS"
  case topContributorsReturn = "PERFORMANCE_TOP_CONTRIBUTORS_RETURN"
  case returnChart = "CHART"
  case assetChart = "ASSET_CHART"
  case holdingsChart = "HOLDINGS_CHART"
  case clientSeriesChart = "CLIENT_DATA_SERIES_CHART"
  case taxonomyChart = "TAXONOMY_CHART"
  case monthlyReturnHeatmap = "HEATMAP"
  case yearlyReturnHeatmap = "HEATMAP_YEARLY"
  case earnings = "EARNINGS"
  case earningsHeatmap = "HEATMAP_EARNINGS"
  case dividendEvents = "DIVIDEND_EVENT_LIST"
  case yearlyEarnings = "EARNINGS_PER_YEAR_CHART"
  case quarterlyEarnings = "EARNINGS_PER_QUARTER_CHART"
  case monthlyEarnings = "EARNINGS_PER_MONTH_CHART"
  case earningsByTaxonomy = "EARNINGS_BY_TAXONOMY"
  case tradeStatistics = "TRADES_BASIC_STATISTICS"
  case tradeProfitLoss = "TRADES_PROFIT_LOSS"
  case tradeHoldingPeriod = "TRADES_AVERAGE_HOLDING_PERIOD"
  case tradeTurnover = "TRADES_TURNOVER_RATIO"
  case investmentsHeatmap = "HEATMAP_INVESTMENTS"
  case taxesHeatmap = "HEATMAP_TAXES"
  case feesHeatmap = "HEATMAP_FEES"
  case taxRate = "PORTFOLIO_TAX_RATE"
  case feeRate = "PORTFOLIO_FEE_RATE"
  case currentDate = "CURRENT_DATE"
  case collapsibleSection = "COLLAPSIBLE_SECTION"
  case exchangeRate = "EXCHANGE_RATE"
  case activityChart = "ACTIVITY_CHART"
  case limitExceeded = "LIMIT_EXCEEDED"
  case followUp = "FOLLOW_UP"
  case eventList = "EVENT_LIST"
  case latestPrice = "LATEST_SECURITY_PRICE"
  case distanceFromHigh = "DISTANCE_TO_ATH"
  case website = "WEBSITE"
  case targetChart = "REBALANCING_TARGET_CHART"
  case rebalancingChart = "REBALANCING_CHART"
  case spacer = "VERTICAL_SPACEER"
  case allTimeHigh = "ALL_TIME_HIGH"

  package var id: Self { self }

  package var label: String {
    switch self {
    case .heading: L10n.text("Heading")
    case .description: L10n.text("Description")
    case .totalSum: L10n.text("Total Assets")
    case .ttwr: L10n.text("Time-Weighted Rate of Return")
    case .ttwrAnnualized: L10n.text("Time-Weighted Rate of Return (Annualised)")
    case .irr: L10n.text("Internal Rate of Return")
    case .absoluteChange: L10n.text("Absolute Change in Value")
    case .delta: L10n.text("Change in Value after Cash Flows")
    case .absoluteDelta: L10n.text("Change in Value since Inception")
    case .savings: L10n.text("Net Deposits")
    case .monthlyTransfers: L10n.text("Monthly Net Deposits")
    case .investedCapital: L10n.text("Invested Capital")
    case .fire: L10n.text("Financial Independence")
    case .absoluteInvestedCapital: L10n.text("Invested Capital since Inception")
    case .ratio: L10n.text("Ratio")
    case .maxDrawdown: L10n.text("Maximum Drawdown")
    case .currentDrawdown: L10n.text("Current Drawdown")
    case .drawdownDuration: L10n.text("Longest Drawdown")
    case .drawdownChart: L10n.text("Drawdown Chart")
    case .volatility: L10n.text("Volatility")
    case .annualVolatility: L10n.text("Volatility (Annualised)")
    case .sharpe: "Sharpe Ratio"
    case .semiVolatility: L10n.text("Downside Deviation")
    case .calculation: L10n.text("Performance Contributions")
    case .topContributors: L10n.text("Top Value Contributors")
    case .topContributorsReturn: L10n.text("Top Return Contributors")
    case .returnChart: L10n.text("Return over Time")
    case .assetChart: L10n.text("Portfolio Value Over Time")
    case .holdingsChart: L10n.text("Asset Allocation")
    case .clientSeriesChart: L10n.text("Derived Asset Data Series")
    case .taxonomyChart: L10n.text("Classification Chart")
    case .monthlyReturnHeatmap: L10n.text("Monthly Returns")
    case .yearlyReturnHeatmap: L10n.text("Annual Returns")
    case .earnings: L10n.text("Income Transactions")
    case .earningsHeatmap: L10n.text("Income by Month")
    case .dividendEvents: L10n.text("Dividend Events")
    case .yearlyEarnings: L10n.text("Income by Year")
    case .quarterlyEarnings: L10n.text("Income by Quarter")
    case .monthlyEarnings: L10n.text("Monthly Income")
    case .earningsByTaxonomy: L10n.text("Income by Classification")
    case .tradeStatistics: L10n.text("Trading Statistics")
    case .tradeProfitLoss: L10n.text("Trading Profit and Loss")
    case .tradeHoldingPeriod: L10n.text("Average Holding Period")
    case .tradeTurnover: L10n.text("Turnover Ratio")
    case .investmentsHeatmap: L10n.text("Purchases and sales")
    case .taxesHeatmap: L10n.text("Taxes by Month")
    case .feesHeatmap: L10n.text("Fees by Month")
    case .taxRate: L10n.text("Tax Rate")
    case .feeRate: L10n.text("Fee Rate")
    case .currentDate: L10n.text("Current Date")
    case .collapsibleSection: L10n.text("Collapsible Section")
    case .exchangeRate: L10n.text("Exchange rate")
    case .activityChart: L10n.text("Trading Activity")
    case .limitExceeded: L10n.text("Quote Limit Reached")
    case .followUp: L10n.text("Reminder")
    case .eventList: L10n.text("Security Events")
    case .latestPrice: L10n.text("Latest Quote", key: "dashboard.latestQuote")
    case .distanceFromHigh: L10n.text("Distance from Highest Quote")
    case .website: L10n.text("Website")
    case .targetChart: L10n.text("Target Allocation")
    case .rebalancingChart: L10n.text("Actual and Target Allocation")
    case .spacer: L10n.text("Vertical Spacer")
    case .allTimeHigh: L10n.text("All-Time High")
    }
  }

  package var needsPeriod: Bool {
    switch self {
    case .heading, .description, .currentDate, .collapsibleSection, .spacer, .latestPrice, .website,
      .fire, .holdingsChart, .limitExceeded, .followUp, .dividendEvents:
      false
    default:
      true
    }
  }

  package var acceptsTaxonomy: Bool {
    [.targetChart, .rebalancingChart, .taxonomyChart, .earningsByTaxonomy].contains(self)
  }

  package var usesEarnings: Bool {
    [
      .earningsHeatmap, .monthlyEarnings, .quarterlyEarnings, .yearlyEarnings, .earnings,
      .earningsByTaxonomy,
    ].contains(
      self)
  }
  package var isEarningsChart: Bool {
    [.monthlyEarnings, .quarterlyEarnings, .yearlyEarnings].contains(self)
  }
  package var needsCompleteMonths: Bool {
    [.monthlyTransfers, .earningsHeatmap, .taxesHeatmap, .feesHeatmap]
      .contains(self)
  }

  package var requiresSecurity: Bool { self == .latestPrice || self == .distanceFromHigh }
  package var isTradeWidget: Bool {
    self == .tradeStatistics || self == .tradeProfitLoss || self == .tradeHoldingPeriod
  }

  package func unsupportedKeys(_ configuration: [String: String]) -> [String] {
    var keys: Set<String> = [
      "REPORTING_PERIOD", "HEIGHT", "SHOW_Y_AXIS", "COLLAPSED", "FLAG_COLORED_VALUE",
    ]
    if self == .returnChart || self == .assetChart { keys.insert("CONFIG_UUID") }
    if self == .returnChart { keys.insert("AGGREGATION") }
    if acceptsTaxonomy { keys.insert("TAXONOMY") }
    if ![.heading, .description, .spacer, .currentDate, .collapsibleSection].contains(self) {
      keys.insert("DATA_SERIES")
    }
    if self == .tradeProfitLoss || self == .calculation || self == .taxRate || self == .feeRate {
      keys.insert("COST_METHOD")
    }
    if self == .ratio { keys.insert("SECONDARY_DATA_SERIES") }
    if self == .yearlyReturnHeatmap { keys.formUnion(["LAYOUT", "COLOR_SCHEMA"]) }
    if self == .monthlyReturnHeatmap {
      keys.formUnion(["LAYOUT", "COLOR_SCHEMA", "SECONDARY_DATA_SERIES", "CALCULATION_METHOD"])
    }
    if self == .exchangeRate { keys.insert("EXCHANGE_RATE_SERIES") }
    if self == .website { keys.insert("URL") }
    if self == .fire { keys.formUnion(["FIRE_NUMBER", "FIRE_MONTHLY_SAVINGS", "FIRE_RETURNS"]) }
    if self == .topContributorsReturn { keys.insert("COUNT") }
    if self == .topContributors { keys.formUnion(["COUNT", "LAYOUT"]) }
    if self == .dividendEvents {
      keys.formUnion(["DATE_TYPE_FILTER", "SECURITY_FILTER", "START_YEAR"])
    }
    if self == .investmentsHeatmap { keys.formUnion(["EARNING_TYPE", "NET_GROSS", "LAYOUT"]) }
    if usesEarnings
      || [
        .tradeStatistics, .tradeProfitLoss, .tradeHoldingPeriod, .activityChart, .holdingsChart,
        .dividendEvents, .monthlyTransfers, .investmentsHeatmap, .taxesHeatmap, .feesHeatmap,
      ].contains(self)
    {
      keys.insert("CLIENT_FILTER")
    }
    if self == .clientSeriesChart { keys.insert("CLIENT_DATA_SERIES") }
    if self == .earnings { keys.insert("LAYOUT") }
    if usesEarnings { keys.formUnion(["EARNING_TYPE", "NET_GROSS"]) }
    if isEarningsChart { keys.insert("START_YEAR") }
    if self == .activityChart { keys.formUnion(["AGGREGATION", "TRANSACTION_FILTER"]) }
    if self == .eventList { keys.formUnion(["EVENT_TYPE", "SORT_DIRECTION"]) }
    if self == .limitExceeded || self == .followUp { keys.insert("ATTRIBUTE_UUID") }
    if self == .followUp { keys.insert("SORT_DIRECTION") }
    if self == .tradeHoldingPeriod { keys.insert("METRIC") }
    return configuration.keys.filter { !keys.contains($0) }.sorted()
  }
}

package enum DashboardDataSeriesKind: String, CaseIterable, Sendable {
  case client = "Client-"
  case clientPretax = "Client-PreTax-"
  case security = "Security"
  case securityBenchmark = "[b]Security"
  case account = "Account"
  case accountPretax = "Account-PreTax"
  case portfolio = "Portfolio"
  case derived = "Derived-"
  case portfolioPretax = "Portfolio-PreTax"
  case portfolioWithAccount = "[+]Portfolio"
  case portfolioWithAccountPretax = "[+]Portfolio-PreTax"
  case classification = "Classification"
  case clientFilter = "ClientFilter"
  case clientFilterPretax = "ClientFilter-PreTax"

  package static let prefixes = allCases.sorted { $0.rawValue.count > $1.rawValue.count }

  package static func parse(_ id: String) -> (kind: Self, value: String)? {
    guard let kind = prefixes.first(where: { id.hasPrefix($0.rawValue) }) else { return nil }
    let value = String(id.dropFirst(kind.rawValue.count))
    return value.isEmpty ? nil : (kind, value)
  }
}

package enum DashboardClientSeries: String, CaseIterable, Sendable {
  case totals
  case transfers = "transferals"
  case accumulatedTransfers = "transferals_accumulated"
  case investedCapital = "invested_capital"
  case absoluteInvestedCapital = "absolute_invested_capital"
  case delta = "absolute_delta"
  case allTimeDelta = "absolute_delta_all_records"
  case dividends
  case accumulatedDividends = "dividends_accumulated"
  case interest
  case accumulatedInterest = "interest_accumulated"
  case interestCharge = "interest_charge"
  case accumulatedInterestCharge = "interest_charge_accumulated"
  case earnings
  case accumulatedEarnings = "earnings_accumulated"
  case fees
  case accumulatedFees = "fees_accumulated"
  case taxes
  case accumulatedTaxes = "taxes_accumulated"
  case dailyReturn = "delta_percentage"
}

package struct DashboardInterval: Hashable, Sendable {
  package let start: String
  package let end: String

  package func completeMonths() -> Self? {
    let calendar = WorkbenchFormat.calendar
    guard let first = WorkbenchFormat.day(start), let last = WorkbenchFormat.day(end),
      let firstMonth = calendar.dateInterval(of: .month, for: first),
      let lastMonth = calendar.dateInterval(of: .month, for: last),
      let firstMonthEnd = calendar.date(byAdding: .day, value: -1, to: firstMonth.end),
      let lastMonthEnd = calendar.date(byAdding: .day, value: -1, to: lastMonth.end),
      let previous = calendar.date(byAdding: .day, value: -1, to: firstMonth.start)
    else { return nil }
    return Self(
      start: WorkbenchFormat.iso(first == firstMonthEnd ? first : previous),
      end: WorkbenchFormat.iso(lastMonthEnd))
  }

  package static func parse(_ code: String, relativeTo date: Date) -> DashboardInterval? {
    guard let prefix = code.first else { return nil }
    let payload = String(code.dropFirst())
    var calendar = WorkbenchFormat.calendar
    calendar.firstWeekday = 2
    let day = calendar.startOfDay(for: date)
    func add(_ unit: Calendar.Component, _ amount: Int, to date: Date) -> Date? {
      calendar.date(byAdding: unit, value: amount, to: date)
    }
    func interval(_ start: Date?, _ end: Date?) -> Self? {
      guard let start, let end, start <= end else { return nil }
      return Self(start: WorkbenchFormat.iso(start), end: WorkbenchFormat.iso(end))
    }
    func dated(_ raw: String) -> Date? {
      guard raw.count == 10, let value = WorkbenchFormat.day(raw), WorkbenchFormat.iso(value) == raw
      else { return nil }
      return value
    }
    func week(_ offset: Int) -> Self? {
      guard let day = add(.weekOfYear, offset, to: day),
        let monday = calendar.dateInterval(of: .weekOfYear, for: day)?.start,
        let start = add(.day, -1, to: monday)
      else { return nil }
      return interval(start, add(.day, 7, to: start))
    }
    func completeMonths(first: Date?, count: Int) -> Self? {
      guard let first, let next = add(.month, count, to: first) else { return nil }
      return interval(add(.day, -1, to: first), add(.day, -1, to: next))
    }
    let month = calendar.dateInterval(of: .month, for: day)?.start
    let year = calendar.dateInterval(of: .year, for: day)?.start
    let quarter = month.flatMap {
      add(.month, -((calendar.component(.month, from: $0) - 1) % 3), to: $0)
    }

    switch (prefix, payload.isEmpty) {
    case ("L", false):
      let parts = payload.split(separator: "Y").compactMap { Int($0) }
      guard parts.count == 2, (0...100).contains(parts[0]), (0...99).contains(parts[1]),
        let yearStart = add(.year, -parts[0], to: day)
      else { return nil }
      return interval(add(.month, -parts[1], to: yearStart), day)
    case ("D", false):
      guard let count = Int(payload), (0...36_600).contains(count) else { return nil }
      return interval(add(.day, -count, to: day), day)
    case ("T", false):
      guard let count = Int(payload), (0...25_000).contains(count) else { return nil }
      var cursor = day
      var remaining = count
      for _ in 0...36_600 {
        let holiday = (try? isMarketHoliday(WorkbenchFormat.iso(cursor))) ?? true
        if !holiday {
          if remaining == 0 { return interval(cursor, day) }
          remaining -= 1
        }
        guard let previous = add(.day, -1, to: cursor) else { return nil }
        cursor = previous
      }
      return nil
    case ("P", true): return interval(add(.day, -2, to: day), add(.day, -1, to: day))
    case ("E", true):
      guard var cursor = add(.day, -1, to: day) else { return nil }
      for _ in 0..<30 {
        if (try? isMarketHoliday(WorkbenchFormat.iso(cursor))) == false {
          return interval(add(.day, -1, to: cursor), cursor)
        }
        guard let previous = add(.day, -1, to: cursor) else { return nil }
        cursor = previous
      }
      return nil
    case ("A", true): return week(-1)
    case ("B", true):
      return completeMonths(first: month.flatMap { add(.month, -1, to: $0) }, count: 1)
    case ("C", true):
      return completeMonths(first: quarter.flatMap { add(.month, -3, to: $0) }, count: 3)
    case ("Z", true):
      return completeMonths(first: year.flatMap { add(.year, -1, to: $0) }, count: 12)
    case ("W", true): return week(0)
    case ("M", true): return interval(month.flatMap { add(.day, -1, to: $0) }, day)
    case ("Q", true): return completeMonths(first: quarter, count: 3)
    case ("X", true): return interval(year.flatMap { add(.day, -1, to: $0) }, day)
    case ("S", false): return dated(payload).flatMap { interval($0, max($0, day)) }
    case ("F", false):
      let parts = payload.split(separator: "_").map(String.init)
      guard parts.count == 2 else { return nil }
      return interval(dated(parts[0]), dated(parts[1]))
    case ("Y", false):
      guard let year = Int(payload), (1900...2200).contains(year) else { return nil }
      return completeMonths(
        first: calendar.date(from: DateComponents(year: year, month: 1, day: 1)), count: 12)
    case ("G", true): return interval(add(.year, -100, to: day), add(.day, -1, to: day))
    case ("H", true): return interval(add(.day, -1, to: day), add(.year, 100, to: day))
    default:
      guard code.hasSuffix("Y"), let years = Int(code.dropLast()), (0...100).contains(years) else {
        return nil
      }
      return interval(add(.year, -years, to: day), day)
    }
  }

  package init(start: String, end: String) {
    self.start = start
    self.end = end
  }
}
