import PortfolioCore

struct DashboardClientSeriesSelection {
  static let key = "CLIENT_DATA_SERIES"
  static let options = DashboardClientSeries.allCases.filter { $0 != .dailyReturn }
  static let defaults: [DashboardClientSeries] = [.totals, .investedCapital, .delta]

  let code: String?
  let chartSeries: [DashboardClientSeries]
  let isEditable: Bool

  init(_ code: String?) {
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

  var editorSeries: [DashboardClientSeries] { code == "" ? [] : chartSeries }

  static func set(_ series: DashboardClientSeries, enabled: Bool, in widget: inout DashboardWidget)
  {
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

  static func reset(in widget: inout DashboardWidget) {
    guard Self(widget.configuration[key]).isEditable else { return }
    widget.configuration.removeValue(forKey: key)
  }
}

extension DashboardClientSeries {
  var configurationName: String { rawValue.uppercased() }

  var selectionLabel: String {
    switch self {
    case .totals: "Gesamtvermögen"
    case .transfers: "Nettozuflüsse"
    case .accumulatedTransfers: "Kumulierte Nettozuflüsse"
    case .investedCapital: "Anfangswert + Nettozuflüsse"
    case .absoluteInvestedCapital: "Investiertes Kapital seit Beginn"
    case .delta: "Wertänderung nach Kapitalflüssen"
    case .allTimeDelta: "Wertänderung seit Beginn"
    case .dividends: "Dividenden"
    case .accumulatedDividends: "Kumulierte Dividenden"
    case .interest: "Nettozinsen"
    case .accumulatedInterest: "Kumulierte Nettozinsen"
    case .interestCharge: "Zinsbelastungen"
    case .accumulatedInterestCharge: "Kumulierte Zinsbelastungen"
    case .earnings: "Erträge"
    case .accumulatedEarnings: "Kumulierte Erträge"
    case .fees: "Gebühren"
    case .accumulatedFees: "Kumulierte Gebühren"
    case .taxes: "Steuern"
    case .accumulatedTaxes: "Kumulierte Steuern"
    case .dailyReturn: "Tagesrendite"
    }
  }
}
