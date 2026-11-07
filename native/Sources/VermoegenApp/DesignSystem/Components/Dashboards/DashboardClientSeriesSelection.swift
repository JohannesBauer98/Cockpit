import AppContracts
import AppInterface
import PortfolioCore

package struct DashboardClientSeriesSelection {
  package static let key = "CLIENT_DATA_SERIES"
  package static let options = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }
  package static let defaults: [DashboardClientSeries] = [.totals, .investedCapital, .delta]

  package let code: String?
  package let chartSeries: [DashboardClientSeries]
  package let isEditable: Bool

  package init(_ code: String?) {
    self.code = code
    guard let code, !code.isEmpty else {
      chartSeries = Self.defaults
      isEditable = true
      return
    }

    // EnumBasedConfig uses Java String.split, stops at the first unknown token,
    // and keeps the options already added to its EnumSet.
    var tokens = code.split(separator: ",", omittingEmptySubsequences: false)
    while tokens.last?.isEmpty == true { tokens.removeLast() }
    var recognized: Set<DashboardClientSeries> = []
    var allRecognized = true
    for token in tokens {
      guard let option = Self.options.first(where: { $0.configurationName == token }) else {
        allRecognized = false
        break
      }
      recognized.insert(option)
    }
    chartSeries = recognized.isEmpty ? Self.defaults : Self.options.filter(recognized.contains)
    isEditable = allRecognized && !tokens.isEmpty
  }

  package var editorSeries: [DashboardClientSeries] { code == "" ? [] : chartSeries }

  package static func set(
    _ series: DashboardClientSeries, enabled: Bool, in widget: inout DashboardWidget
  ) {
    let selection = Self(widget.configuration[key])
    guard selection.isEditable, options.contains(series) else { return }
    var selected = Set(selection.editorSeries)
    if enabled {
      guard selected.insert(series).inserted else { return }
    } else {
      guard selected.remove(series) != nil else { return }
    }
    widget.configuration[key] = options.filter(selected.contains)
      .map(\.configurationName).joined(separator: ",")
  }

  package static func reset(in widget: inout DashboardWidget) {
    guard Self(widget.configuration[key]).isEditable else { return }
    widget.configuration.removeValue(forKey: key)
  }
}

extension DashboardClientSeries {
  package var configurationName: String { rawValue.uppercased() }

  package var selectionLabel: String {
    switch self {
    case .totals: L10n.text("Total Assets")
    case .transfers: L10n.text("Net Inflows")
    case .accumulatedTransfers: L10n.text("Cumulative Net Inflows")
    case .investedCapital: L10n.text("Starting Value + Net Inflows")
    case .absoluteInvestedCapital: L10n.text("Invested Capital since Inception")
    case .delta: L10n.text("Change in Value after Cash Flows")
    case .allTimeDelta: L10n.text("Change in Value since Inception")
    case .dividends: L10n.text("Dividends")
    case .accumulatedDividends: L10n.text("Cumulative Dividends")
    case .interest: L10n.text("Net Interest")
    case .accumulatedInterest: L10n.text("Cumulative Net Interest")
    case .interestCharge: L10n.text("Interest Charges")
    case .accumulatedInterestCharge: L10n.text("Cumulative Interest Charges")
    case .earnings: L10n.text("Income")
    case .accumulatedEarnings: L10n.text("Cumulative Income")
    case .fees: L10n.text("Fees")
    case .accumulatedFees: L10n.text("Cumulative Fees")
    case .taxes: L10n.text("Taxes")
    case .accumulatedTaxes: L10n.text("Cumulative Taxes")
    case .dailyReturn: L10n.text("Daily Return")
    }
  }
}
