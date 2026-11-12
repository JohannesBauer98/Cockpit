import AppContracts
import Foundation

package enum DashboardLibraryCategory: CaseIterable {
  case all, charts, metrics, other

  package var title: String {
    switch self {
    case .all: L10n.text("All")
    case .charts: L10n.text("Charts")
    case .metrics: L10n.text("Metrics")
    case .other: L10n.text("Other")
    }
  }

  package var symbol: String {
    switch self {
    case .all: "rectangle.3.group"
    case .charts: "chart.xyaxis.line"
    case .metrics: "number"
    case .other: "list.bullet"
    }
  }

  package static func category(for kind: DashboardWidgetKind) -> Self {
    switch kind {
    case .drawdownChart, .returnChart, .assetChart, .holdingsChart, .clientSeriesChart,
      .taxonomyChart, .monthlyReturnHeatmap, .yearlyReturnHeatmap, .earningsHeatmap,
      .yearlyEarnings, .quarterlyEarnings, .monthlyEarnings, .earningsByTaxonomy,
      .investmentsHeatmap, .taxesHeatmap, .feesHeatmap, .activityChart, .targetChart,
      .rebalancingChart:
      .charts
    case .totalSum, .ttwr, .ttwrAnnualized, .irr, .absoluteChange, .delta, .absoluteDelta,
      .savings, .investedCapital, .fire, .absoluteInvestedCapital, .ratio, .maxDrawdown,
      .currentDrawdown, .drawdownDuration, .volatility, .annualVolatility, .sharpe,
      .semiVolatility, .tradeHoldingPeriod, .tradeTurnover, .taxRate, .feeRate,
      .exchangeRate, .latestPrice, .distanceFromHigh, .allTimeHigh:
      .metrics
    case .heading, .description, .monthlyTransfers, .calculation, .topContributors,
      .topContributorsReturn, .earnings, .dividendEvents, .tradeStatistics, .tradeProfitLoss,
      .currentDate, .collapsibleSection, .limitExceeded, .followUp, .eventList, .website, .spacer:
      .other
    }
  }

  package static func widgets(matching query: String, category selected: Self)
    -> [DashboardWidgetKind]
  {
    let featured: [DashboardWidgetKind] = [.assetChart, .holdingsChart, .returnChart, .maxDrawdown]
    let rest = DashboardWidgetKind.allCases.filter { !featured.contains($0) }.sorted {
      $0.label.localizedStandardCompare($1.label) == .orderedAscending
    }
    let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return (featured + rest).filter { kind in
      (selected == .all || selected == category(for: kind))
        && (search.isEmpty || kind.label.localizedStandardContains(search)
          || kind.rawValue.localizedStandardContains(search))
    }
  }
}
