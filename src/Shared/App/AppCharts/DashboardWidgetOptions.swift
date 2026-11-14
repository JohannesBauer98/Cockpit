import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

package struct DashboardWidgetOptions: View {
  package let kind: DashboardWidgetKind
  @Binding package var widget: DashboardWidget
  package let document: PortfolioDocument
  private let usesInspectorMenus: Bool
  @Environment(\.assetVisibility) private var visibility

  package var body: some View {
    if selectsFilter {
      optionPicker(
        L10n.text("Account / Portfolio Filter"), key: "CLIENT_FILTER", options: portfolioFilters)
    } else if selectsSeries {
      optionPicker(L10n.text("Data Series"), key: "DATA_SERIES", options: seriesOptions)
    }
    if kind == .ratio {
      optionPicker(
        L10n.text("Comparison Data Series"), key: "SECONDARY_DATA_SERIES", options: seriesOptions)
    }
    if kind.usesEarnings {
      optionPicker(
        L10n.text("Income Type"), key: "EARNING_TYPE",
        options: [
          ("EARNINGS", L10n.text("Dividends and Interest")), ("DIVIDENDS", L10n.text("Dividends")),
          ("INTEREST", L10n.text("Interest")),
        ])
      grossNetPicker
    }
    if kind == .investmentsHeatmap {
      optionPicker(
        L10n.text("Transaction Selection"), key: "EARNING_TYPE",
        options: [
          ("INVESTMENTS_MINUS_REVENUE", L10n.text("Inflows Less Outflows")),
          ("INVESTMENTS", L10n.text("Buys and Inbound Deliveries Only")),
        ], defaultLabel: L10n.text("Inflows Less Outflows"))
      optionPicker(
        L10n.text("Calculation"), key: "NET_GROSS",
        options: [("NET", L10n.text("Net")), ("GROSS", L10n.text("Gross"))],
        defaultLabel: L10n.text("Net"))
      if settingValues(widget, "LAYOUT").isSubset(of: ["AVERAGE"]) {
        Toggle(
          L10n.text("Show Monthly Average per Year"),
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("AVERAGE") },
            set: { widget.configuration["LAYOUT"] = $0 ? "AVERAGE" : nil }
          ))
      } else {
        Text(L10n.text("The imported layout contains unknown options and is preserved."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if kind == .returnChart {
      optionPicker(
        L10n.text("Time Grouping"), key: "AGGREGATION",
        options: DashboardChartAggregation.allCases.map { ($0.rawValue, $0.label) },
        defaultLabel: L10n.text("Daily"))
    }
    if kind == .clientSeriesChart {
      clientSeriesOptions
    }
    if kind == .yearlyReturnHeatmap {
      DashboardYearlyHeatmapOptions(widget: $widget, document: document)
    }
    if kind == .monthlyReturnHeatmap {
      monthlyHeatmapOptions
    }
    if kind == .tradeHoldingPeriod {
      optionPicker(
        L10n.text("Time unit"), key: "METRIC",
        options: [("DAY", L10n.text("Days")), ("YEAR", L10n.text("Years"))])
    }
    if kind == .topContributors || kind == .topContributorsReturn {
      Stepper(
        L10n.text("Number of entries: %@", String(contributorCount)),
        value: Binding(
          get: { contributorCount },
          set: { widget.configuration["COUNT"] = String($0) }
        ), in: 1...10)
      if kind == .topContributors {
        Toggle(
          L10n.text("Security Quote Contributions Only"),
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") },
            set: { widget.configuration["LAYOUT"] = $0 ? "ONLY_SECURITIES" : nil }
          ))
        if !settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") {
          Text(L10n.text("The extended layout is not yet available."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    if kind == .activityChart {
      optionPicker(
        L10n.text("Grouping"), key: "AGGREGATION",
        options: [
          ("COUNT", L10n.text("Count by Month")), ("SUM", L10n.text("Amount by Month")),
          ("COUNT_BY_YEAR", L10n.text("Count by Year")),
          ("SUM_BY_YEAR", L10n.text("Amount by Year")),
        ])
      optionPicker(
        L10n.text("Transactions"), key: "TRANSACTION_FILTER",
        options: [
          ("ALL_TRANSACTIONS", L10n.text("All Security Transactions")),
          ("BUYS_ONLY", L10n.text("Buys Only")),
          ("SELLS_ONLY", L10n.text("Sells Only")),
          ("ALL_INBOUND", L10n.text("Buys and Inbound Deliveries")),
          ("ALL_OUTBOUND", L10n.text("Sells and Outbound Deliveries")),
        ])
    }
    if kind == .dividendEvents {
      optionPicker(
        L10n.text("Security Selection"), key: "SECURITY_FILTER",
        options: [
          ("ALL", L10n.text("All")),
          ("ACTIVE", L10n.text("Active", key: "assetVisibility.activeItems")),
          ("OWNED", L10n.text("Held")),
        ])
      optionPicker(
        L10n.text("Date Type"), key: "DATE_TYPE_FILTER",
        options: [
          ("ALL_DATES", L10n.text("Ex-dates and Payment Dates")),
          ("EX_DIVIDEND_DATE", L10n.text("Ex-dates")),
          ("PAYMENT_DATE", L10n.text("Payment Dates")),
        ])
      optionPicker(
        L10n.text("Dates From"), key: "START_YEAR",
        options: [
          ("TODAY", L10n.text("Today")), ("ONE_WEEK_AGO", L10n.text("One Week Ago")),
          ("ONE_MONTH_AGO", L10n.text("One Month Ago")),
          ("THREE_MONTHS_AGO", L10n.text("Three Months Ago")),
        ])
    }
    if [.calculation, .taxRate, .feeRate].contains(kind) {
      optionPicker(
        L10n.text("Cost Basis Method"), key: "COST_METHOD",
        options: [("FIFO", "FIFO"), ("MOVING_AVERAGE", L10n.text("Moving Average"))])
    }
    if chartKind {
      optionPicker(
        L10n.text("Chart Height"), key: "HEIGHT",
        options: [
          ("SMALLER", L10n.text("Small")), ("NORMAL", L10n.text("Normal")), ("BIGGER", L10n.text("Large")),
          ("TWOX", L10n.text("Double")), ("THREEX", L10n.text("Triple")),
          ("FOURX", L10n.text("Quadruple")), ("FIVEX", L10n.text("Quintuple")),
        ])
      optionPicker(
        L10n.text("Y-Axis"), key: "SHOW_Y_AXIS",
        options: [("true", L10n.text("Show")), ("false", L10n.text("Hide"))])
    }
  }

  private var contributorCount: Int { min(10, dashboardContributorCount(widget)) }

  private var clientSeriesOptions: some View {
    let selection = DashboardClientSeriesSelection(
      widget.configuration[DashboardClientSeriesSelection.key])
    return DisclosureGroup(L10n.text("Chart Series")) {
      if selection.isEditable {
        ForEach(DashboardClientSeriesSelection.options, id: \.self) { series in
          Toggle(
            series.selectionLabel,
            isOn: Binding(
              get: { selection.editorSeries.contains(series) },
              set: { DashboardClientSeriesSelection.set(series, enabled: $0, in: &widget) }
            ))
        }
        if selection.editorSeries.isEmpty {
          Text(L10n.text("If the selection is empty, the chart loads the three default series."))
            .font(.caption).foregroundStyle(.secondary)
        }
        Button(L10n.text("Restore Default Series")) {
          DashboardClientSeriesSelection.reset(in: &widget)
        }
        .disabled(selection.code == nil)
      } else {
        Text(
          L10n.text("The imported selection contains unknown entries and is preserved.")
        )
        .font(.caption).foregroundStyle(.secondary)
        Text(selection.code ?? "").font(.caption.monospaced()).textSelection(.enabled)
      }
    }
  }

  private var grossNetPicker: some View {
    optionPicker(
      L10n.text("Calculation"), key: "NET_GROSS",
      options: [("NET", L10n.text("Net")), ("GROSS", L10n.text("Gross"))])
  }

  private var selectsFilter: Bool {
    kind.usesEarnings
      || [
        .dividendEvents, .investmentsHeatmap, .monthlyTransfers, .feesHeatmap, .taxesHeatmap,
        .tradeStatistics, .tradeProfitLoss, .tradeHoldingPeriod, .activityChart, .holdingsChart,
      ].contains(kind)
  }

  private var selectsSeries: Bool {
    [
      .totalSum, .ttwr, .ttwrAnnualized, .irr, .absoluteChange, .delta, .absoluteDelta, .savings,
      .investedCapital, .fire, .absoluteInvestedCapital, .ratio, .maxDrawdown, .currentDrawdown,
      .drawdownDuration, .drawdownChart, .volatility, .annualVolatility, .sharpe, .semiVolatility,
      .calculation, .topContributors, .topContributorsReturn, .clientSeriesChart, .tradeTurnover,
      .taxRate, .feeRate, .allTimeHigh,
    ].contains(kind)
  }

  private var chartKind: Bool {
    [
      .returnChart, .assetChart, .clientSeriesChart, .drawdownChart, .monthlyEarnings,
      .quarterlyEarnings, .yearlyEarnings, .activityChart,
    ].contains(kind)
  }

  private var portfolioFilters: [(String, String)] {
    visibility.portfolios(in: document).flatMap { row -> [(String, String)] in
      let name = assetStatusLabel(row.name, retired: row.retired)
      var result = [(row.id, name)]
      if let account = row.referenceAccountId {
        result.append((row.id + "," + account, name + L10n.text(" + Reference Account")))
      }
      return result
    }
  }

  private var monthlyHeatmapOptions: some View {
    typealias Config = DashboardMonthlyHeatmapConfiguration
    typealias Shared = DashboardYearlyHeatmapConfiguration
    let rows = visibleDashboardHeatmapOptions(document, visibility: visibility)
      .map { ($0.id, $0.title) }
    let layout = Shared.ornaments(widget.configuration[Shared.layoutKey])
    let calculation = Config.calculation(widget.configuration[Config.operatorKey])
    return Group {
      optionPicker(
        L10n.text("Data Series"), key: Config.primaryKey, options: rows,
        defaultLabel: L10n.text("Default · Entire Portfolio"))
      optionPicker(
        L10n.text("Comparison Series"), key: Config.baselineKey, options: rows,
        defaultLabel: L10n.text("No Comparison"))
      if widget.configuration[Config.baselineKey]?.isEmpty == false {
        optionPicker(
          L10n.text("Comparison Method"), key: Config.operatorKey,
          options: Config.Operator.allCases.map { ($0.rawValue, $0.title) },
          defaultLabel: L10n.text("Default · Difference in Percentage Points")
        ).disabled(!calculation.valid)
      }
      DisclosureGroup(L10n.text("Monthly Summary Options")) {
        ForEach(Shared.Ornament.allCases, id: \.self) { ornament in
          Toggle(
            ornament.title,
            isOn: Binding(
              get: { layout.values.contains(ornament) },
              set: { Shared.set(ornament, enabled: $0, in: &widget) }))
        }.disabled(!layout.valid)
        if !layout.valid {
          Text(L10n.text("An unknown imported summary option is preserved."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      optionPicker(
        L10n.text("Colour Scheme for Portfolio Performance"), key: Shared.schemaKey,
        options: Shared.ColorSchema.allCases.map { ($0.rawValue, $0.title) }
      ).disabled(
        widget.configuration[Shared.schemaKey].map {
          !$0.isEmpty && Shared.ColorSchema(rawValue: $0) == nil
        } ?? false
      ).help(
        L10n.text(
          "This setting is used for PP XML exchange. Cockpit displays shades of green."))
    }
  }

  private var seriesOptions: [(String, String)] {
    var options = document.accounts.map { ("Account" + $0.id, L10n.text("Account · ") + $0.name) }
    options += visibility.portfolios(in: document).flatMap { row -> [(String, String)] in
      let name = assetStatusLabel(row.name, retired: row.retired)
      var result = [("Portfolio" + row.id, L10n.text("Portfolio · ") + name)]
      if row.referenceAccountId != nil {
        result.append(
          ("[+]Portfolio" + row.id, L10n.text("Portfolio + Reference Account · ") + name))
      }
      return result
    }
    if ![
      .calculation, .topContributors, .topContributorsReturn, .taxRate, .feeRate, .tradeTurnover,
    ].contains(kind) {
      options += visibility.securities(in: document).map {
        (
          "Security" + $0.id,
          L10n.text("Security · ") + assetStatusLabel($0.name, retired: $0.retired)
        )
      }
    }
    if kind == .ttwr || kind == .ttwrAnnualized {
      options += visibility.securities(in: document).map {
        ("[b]Security" + $0.id, "Benchmark · " + assetStatusLabel($0.name, retired: $0.retired))
      }
    }
    return options
  }

  @ViewBuilder private func optionPicker(
    _ label: String, key: String, options: [(String, String)], defaultLabel: String? = nil
  ) -> some View {
    let current = widget.configuration[key] ?? ""
    let fallback = defaultLabel
      ?? ((key == "DATA_SERIES" || key == "SECONDARY_DATA_SERIES" || key == "CLIENT_FILTER")
        ? L10n.text("Entire Portfolio") : L10n.text("Default"))
    let selection = Binding(
      get: { widget.configuration[key] ?? "" },
      set: { widget.configuration[key] = nonempty($0) })
    let saved = !current.isEmpty && !options.contains(where: { $0.0 == current })
    let choices = [("", fallback)] + (saved ? [(current, L10n.text("Saved Selection"))] : []) + options
    if usesInspectorMenus {
      DashboardSettingMenu(title: label,
        valueTitle: choices.first { $0.0 == current }?.1 ?? fallback,
        options: choices, selection: selection)
    } else {
      Picker(label, selection: selection) {
        ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
      }
    }
  }

  package init(
    kind: DashboardWidgetKind, widget: Binding<DashboardWidget>, document: PortfolioDocument,
    usesInspectorMenus: Bool = false
  ) {
    self.kind = kind
    self._widget = widget
    self.document = document
    self.usesInspectorMenus = usesInspectorMenus
  }
}

package func visibleDashboardHeatmapOptions(
  _ document: PortfolioDocument, visibility: AssetVisibility
)
  -> [DashboardYearlyHeatmap.Column]
{
  let securities = visibility.hiddenSecurityIDs(in: document)
  let portfolios = visibility.hiddenPortfolioIDs(in: document)
  return DashboardYearlyHeatmapConfiguration.options(document).filter { row in
    guard let series = DashboardDataSeriesKind.parse(row.id) else { return true }
    switch series.kind {
    case .security, .securityBenchmark: return !securities.contains(series.value)
    case .portfolio, .portfolioWithAccount: return !portfolios.contains(series.value)
    default: return true
    }
  }
}
