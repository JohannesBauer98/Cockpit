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
    case .totals: L10n.text("Gesamtvermögen")
    case .transfers: L10n.text("Nettozuflüsse")
    case .accumulatedTransfers: L10n.text("Kumulierte Nettozuflüsse")
    case .investedCapital: L10n.text("Anfangswert + Nettozuflüsse")
    case .absoluteInvestedCapital: L10n.text("Investiertes Kapital seit Beginn")
    case .delta: L10n.text("Wertänderung nach Kapitalflüssen")
    case .allTimeDelta: L10n.text("Wertänderung seit Beginn")
    case .dividends: L10n.text("Dividenden")
    case .accumulatedDividends: L10n.text("Kumulierte Dividenden")
    case .interest: L10n.text("Nettozinsen")
    case .accumulatedInterest: L10n.text("Kumulierte Nettozinsen")
    case .interestCharge: L10n.text("Zinsbelastungen")
    case .accumulatedInterestCharge: L10n.text("Kumulierte Zinsbelastungen")
    case .earnings: L10n.text("Erträge")
    case .accumulatedEarnings: L10n.text("Kumulierte Erträge")
    case .fees: L10n.text("Gebühren")
    case .accumulatedFees: L10n.text("Kumulierte Gebühren")
    case .taxes: L10n.text("Steuern")
    case .accumulatedTaxes: L10n.text("Kumulierte Steuern")
    case .dailyReturn: L10n.text("Tagesrendite")
    }
  }
}
