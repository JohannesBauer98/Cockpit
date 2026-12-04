import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

package let reportingPeriods: [(String, String)] = [
  ("E", L10n.text("Last Trading Day")), ("A", L10n.text("Previous Week")),
  ("B", L10n.text("Previous Month")),
  ("C", L10n.text("Previous Quarter")),
  ("Z", L10n.text("Previous Year")), ("X", L10n.text("Year to date")),
  ("L0Y1", L10n.text("1 month")), ("L0Y3", L10n.text("3 months")),
  ("L1Y0", L10n.text("1 year")), ("L3Y0", L10n.text("3 Years")), ("G", L10n.text("Past")),
  ("H", L10n.text("Future")),
]

package struct DashboardWidgetSettings: View {
  @Binding package var widget: DashboardWidget
  package let document: PortfolioDocument
  package let defaultPeriod: String
  private let manageProfiles: ((ChartProfileSet, String?) -> Void)?
  @Environment(\.assetVisibility) private var visibility

  private var kind: DashboardWidgetKind? { DashboardWidgetKind(rawValue: widget.type) }
  package var body: some View {
    if let kind, kind == .returnChart || kind == .assetChart {
      VStack(alignment: .leading, spacing: 12) {
        sectionTitle(L10n.text("General"))
        VStack(alignment: .leading, spacing: 5) {
          Text(L10n.text("Label")).font(.subheadline).accessibilityHidden(true)
          labelField(prompt: Text(kind.label)).textFieldStyle(.roundedBorder)
        }
        if kind.needsPeriod { periodField }
        Divider()
        sectionTitle(L10n.text("Chart Profile"))
        ChartProfilePicker(
          profiles: DashboardChartCatalog(document.chartProfiles).profiles(isReturn: kind == .returnChart),
          selection: setting("CONFIG_UUID"), inspector: true)
        if let manageProfiles {
          ChartProfilesButton(title: L10n.text("Manage Chart Profiles"), fillsWidth: true) {
            manageProfiles(kind == .returnChart ? .performance : .assets, widget.configuration["CONFIG_UUID"])
          }
          Text(L10n.text("Changes to saved profiles affect every chart that uses them."))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Divider()
        sectionTitle(L10n.text("Appearance", key: "dashboard.widget.appearance"))
        DashboardWidgetOptions(kind: kind, widget: $widget, document: document, usesInspectorMenus: true)
      }
    } else {
      generalFields
      if let kind { DashboardWidgetOptions(kind: kind, widget: $widget, document: document) }
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
  }

  private var periodField: some View {
    let period = widget.configuration["REPORTING_PERIOD"] ?? defaultPeriod
    let known = reportingPeriods.first { $0.0 == period }
    let currentTitle = known?.1 ?? L10n.text("Imported Period")
    let options = known == nil ? [(period, currentTitle)] + reportingPeriods : reportingPeriods
    return DashboardSettingMenu(title: L10n.text("Period"), valueTitle: currentTitle,
      symbol: "calendar", stacked: true, options: options, selection: Binding(
        get: { widget.configuration["REPORTING_PERIOD"] ?? defaultPeriod },
        set: { widget.configuration["REPORTING_PERIOD"] = $0 }))
  }

  @ViewBuilder private var generalFields: some View {
    if kind == .description {
      FinancialContent(minHeight: 25) { labelField() }
    } else {
      labelField()
    }
    if kind?.needsPeriod == true {
      let period = widget.configuration["REPORTING_PERIOD"] ?? defaultPeriod
      Picker(
        L10n.text("Period"),
        selection: Binding(
          get: { period },
          set: { widget.configuration["REPORTING_PERIOD"] = $0 })
      ) {
        if !reportingPeriods.contains(where: { $0.0 == period }) {
          Text(L10n.text("Imported Period")).tag(period)
        }
        ForEach(reportingPeriods, id: \.0) { Text($0.1).tag($0.0) }
      }
    }
    if kind?.requiresSecurity == true {
      let securities = visibility.securities(in: document)
      let current = widget.configuration["DATA_SERIES"] ?? ""
      Picker(L10n.text("Security"), selection: setting("DATA_SERIES")) {
        Text(L10n.text("Please select")).tag("")
        if !current.isEmpty && !securities.contains(where: { "Security" + $0.id == current }) {
          Text(L10n.text("Saved Selection")).tag(current)
        }
        ForEach(securities) {
          Text(assetStatusLabel($0.name, retired: $0.retired)).tag("Security" + $0.id)
        }
      }
    }
    if kind?.acceptsTaxonomy == true {
      Picker(
        L10n.text("Classification"), selection: setting("TAXONOMY")
      ) {
        Text(L10n.text("First Classification")).tag("")
        ForEach(document.taxonomies) { Text($0.name).tag($0.id) }
      }
    }
    if kind == .exchangeRate {
      TextField(
        L10n.text("Currency Pair (EUR/USD)"),
        text: setting("EXCHANGE_RATE_SERIES"))
    }
    if kind == .website {
      TextField(L10n.text("Web Address"), text: setting("URL"))
    }
    if kind == .fire {
      FinancialContent(minHeight: 25) {
        TextField(
          L10n.text("Target Assets"),
          value: scaledSetting("FIRE_NUMBER", multiplier: 100),
          format: .number.locale(WorkbenchFormat.locale))
        TextField(
          L10n.text("Monthly Savings"),
          value: scaledSetting("FIRE_MONTHLY_SAVINGS", multiplier: 100),
          format: .number.locale(WorkbenchFormat.locale))
        TextField(
          L10n.text("Assumed Return in %"),
          value: scaledSetting("FIRE_RETURNS", multiplier: 0.01),
          format: .number.locale(WorkbenchFormat.locale))
      }
    }
    if let kind,
      kind == .limitExceeded || kind == .followUp
    {
      let type = kind == .limitExceeded ? "limit" : "date"
      let options = (document.securityAttributeDefinitions ?? []).filter {
        $0.kind == type
      }
      Picker(L10n.text("Attribute"), selection: setting("ATTRIBUTE_UUID")) {
        Text(L10n.text("All Matching Attributes")).tag("")
        ForEach(options) { Text($0.name).tag($0.id) }
      }
      if kind == .followUp {
        Picker(
          L10n.text("Due Date"), selection: setting("REPORTING_PERIOD")
        ) {
          Text(L10n.text("Today and Earlier")).tag("")
          Text(L10n.text("Today and Earlier")).tag("PAST")
          Text(L10n.text("Today and Later")).tag("FUTURE")
        }
        Picker(
          L10n.text("Order"), selection: setting("SORT_DIRECTION")
        ) {
          Text(L10n.text("Earliest First")).tag("")
          Text(L10n.text("Earliest First")).tag("ASCENDING")
          Text(L10n.text("Latest First")).tag("DESCENDING")
        }
      }
    }
  }

  private func labelField(prompt: Text? = nil) -> some View {
    TextField(
      L10n.text("Label"),
      text: Binding(
        get: { widget.label ?? "" },
        set: { value in
          // Keep the space being typed between words in the live draft.
          widget.label = nonempty(value) == nil ? nil : value
        }),
      prompt: prompt)
      .accessibilityLabel(L10n.text("Label"))
      .accessibilityIdentifier("dashboard.widget.label")
  }

  private func scaledSetting(_ key: String, multiplier: Decimal)
    -> Binding<Decimal?>
  {
    Binding(
      get: {
        WorkbenchFormat.decimal(widget.configuration[key]).map {
          $0 / multiplier
        }
      },
      set: { value in
        widget.configuration[key] = value.map {
          var result = $0 * multiplier
          if multiplier == 100 {
            var rounded = Decimal()
            NSDecimalRound(&rounded, &result, 0, .plain)
            result = rounded
          }
          return NSDecimalNumber(decimal: result).stringValue
        }
      })
  }

  private func setting(_ key: String) -> Binding<String> {
    Binding(
      get: { widget.configuration[key] ?? "" },
      set: {
        widget.configuration[key] = nonempty($0)
      })
  }

  package init(
    widget: Binding<DashboardWidget>, document: PortfolioDocument, defaultPeriod: String,
    manageProfiles: ((ChartProfileSet, String?) -> Void)? = nil
  ) {
    self._widget = widget
    self.document = document
    self.defaultPeriod = defaultPeriod
    self.manageProfiles = manageProfiles
  }
}
