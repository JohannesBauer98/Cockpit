import PortfolioCore
import SwiftUI

struct DashboardWidgetOptions: View {
  let kind: DashboardWidgetKind
  @Binding var widget: DashboardWidget
  let document: PortfolioDocument
  @Environment(\.assetVisibility) private var visibility

  var body: some View {
    if selectsFilter {
      optionPicker("Konto-/Depotfilter", key: "CLIENT_FILTER", options: portfolioFilters)
    } else if selectsSeries {
      optionPicker("Datenreihe", key: "DATA_SERIES", options: seriesOptions)
    }
    if kind == .ratio {
      optionPicker("Vergleichsdatenreihe", key: "SECONDARY_DATA_SERIES", options: seriesOptions)
    }
    if kind.usesEarnings {
      optionPicker(
        "Ertragsart", key: "EARNING_TYPE",
        options: [
          ("EARNINGS", "Dividenden und Zinsen"), ("DIVIDENDS", "Dividenden"),
          ("INTEREST", "Zinsen"),
        ])
      grossNetPicker
    }
    if kind == .investmentsHeatmap {
      optionPicker(
        "Buchungsauswahl", key: "EARNING_TYPE",
        options: [
          ("INVESTMENTS_MINUS_REVENUE", "Zugänge abzüglich Abgänge"),
          ("INVESTMENTS", "Nur Käufe und Einlieferungen"),
        ], defaultLabel: "Zugänge abzüglich Abgänge")
      optionPicker("Berechnung", key: "NET_GROSS",
        options: [("NET", "Netto"), ("GROSS", "Brutto")], defaultLabel: "Netto")
      if settingValues(widget, "LAYOUT").isSubset(of: ["AVERAGE"]) {
        Toggle(
          "Monatsdurchschnitt pro Jahr anzeigen",
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("AVERAGE") },
            set: { widget.configuration["LAYOUT"] = $0 ? "AVERAGE" : nil }
          ))
      } else {
        Text("Das importierte Layout enthält unbekannte Optionen und bleibt erhalten.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if kind == .returnChart {
      optionPicker(
        "Zeitliche Gruppierung", key: "AGGREGATION",
        options: DashboardChartAggregation.allCases.map { ($0.rawValue, $0.label) },
        defaultLabel: "Täglich")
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
      optionPicker("Zeiteinheit", key: "METRIC", options: [("DAY", "Tage"), ("YEAR", "Jahre")])
    }
    if kind == .topContributors || kind == .topContributorsReturn {
      Stepper(
        "Anzahl der Einträge: \(contributorCount)",
        value: Binding(
          get: { contributorCount },
          set: { widget.configuration["COUNT"] = String($0) }
        ), in: 1...10)
      if kind == .topContributors {
        Toggle(
          "Nur Wertpapier-Kursbeiträge",
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") },
            set: { widget.configuration["LAYOUT"] = $0 ? "ONLY_SECURITIES" : nil }
          ))
        if !settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") {
          Text("Das erweiterte Layout ist noch nicht verfügbar.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    if kind == .activityChart {
      optionPicker(
        "Gruppierung", key: "AGGREGATION",
        options: [
          ("COUNT", "Anzahl je Monat"), ("SUM", "Betrag je Monat"),
          ("COUNT_BY_YEAR", "Anzahl je Jahr"), ("SUM_BY_YEAR", "Betrag je Jahr"),
        ])
      optionPicker(
        "Buchungen", key: "TRANSACTION_FILTER",
        options: [
          ("ALL_TRANSACTIONS", "Alle Wertpapiergeschäfte"), ("BUYS_ONLY", "Nur Käufe"),
          ("SELLS_ONLY", "Nur Verkäufe"), ("ALL_INBOUND", "Käufe und Einlieferungen"),
          ("ALL_OUTBOUND", "Verkäufe und Auslieferungen"),
        ])
    }
    if kind == .dividendEvents {
      optionPicker(
        "Wertpapierauswahl", key: "SECURITY_FILTER",
        options: [("ALL", "Alle"), ("ACTIVE", "Aktive"), ("OWNED", "Gehaltene")])
      optionPicker(
        "Datumsart", key: "DATE_TYPE_FILTER",
        options: [
          ("ALL_DATES", "Ex- und Zahlungstage"), ("EX_DIVIDEND_DATE", "Ex-Tage"),
          ("PAYMENT_DATE", "Zahlungstage"),
        ])
      optionPicker(
        "Termine ab", key: "START_YEAR",
        options: [
          ("TODAY", "Heute"), ("ONE_WEEK_AGO", "Vor einer Woche"),
          ("ONE_MONTH_AGO", "Vor einem Monat"), ("THREE_MONTHS_AGO", "Vor drei Monaten"),
        ])
    }
    if [.calculation, .taxRate, .feeRate].contains(kind) {
      optionPicker(
        "Einstandsmethode", key: "COST_METHOD",
        options: [("FIFO", "FIFO"), ("MOVING_AVERAGE", "Gleitender Durchschnitt")])
    }
    if chartKind {
      optionPicker(
        "Diagrammhöhe", key: "HEIGHT",
        options: [
          ("SMALLER", "Klein"), ("NORMAL", "Normal"), ("BIGGER", "Groß"),
          ("TWOX", "Doppelt"), ("THREEX", "Dreifach"), ("FOURX", "Vierfach"), ("FIVEX", "Fünffach"),
        ])
      optionPicker(
        "Y-Achse", key: "SHOW_Y_AXIS", options: [("true", "Anzeigen"), ("false", "Ausblenden")])
    }
  }

  private var contributorCount: Int { min(10, dashboardContributorCount(widget)) }

  private var clientSeriesOptions: some View {
    let selection = DashboardClientSeriesSelection(
      widget.configuration[DashboardClientSeriesSelection.key])
    return DisclosureGroup("Diagrammreihen") {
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
          Text("Bei leerer Auswahl lädt das Diagramm die drei Standardreihen.")
            .font(.caption).foregroundStyle(.secondary)
        }
        Button("Standardreihen wiederherstellen") {
          DashboardClientSeriesSelection.reset(in: &widget)
        }
        .disabled(selection.code == nil)
      } else {
        Text("Die importierte Auswahl enthält unbekannte Einträge und bleibt unverändert.")
          .font(.caption).foregroundStyle(.secondary)
        Text(selection.code ?? "").font(.caption.monospaced()).textSelection(.enabled)
      }
    }
  }

  private var grossNetPicker: some View {
    optionPicker("Berechnung", key: "NET_GROSS", options: [("NET", "Netto"), ("GROSS", "Brutto")])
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
        result.append((row.id + "," + account, name + " + Verrechnungskonto"))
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
        "Datenreihe", key: Config.primaryKey, options: rows,
        defaultLabel: "Standard · Gesamtes Portfolio")
      optionPicker(
        "Vergleichsreihe", key: Config.baselineKey, options: rows, defaultLabel: "Ohne Vergleich")
      if widget.configuration[Config.baselineKey]?.isEmpty == false {
        optionPicker(
          "Vergleichsmethode", key: Config.operatorKey,
          options: Config.Operator.allCases.map { ($0.rawValue, $0.title) },
          defaultLabel: "Standard · Differenz in Prozentpunkten"
        ).disabled(!calculation.valid)
      }
      DisclosureGroup("Monatszusätze") {
        ForEach(Shared.Ornament.allCases, id: \.self) { ornament in
          Toggle(
            ornament.title,
            isOn: Binding(
              get: { layout.values.contains(ornament) },
              set: { Shared.set(ornament, enabled: $0, in: &widget) }))
        }.disabled(!layout.valid)
        if !layout.valid {
          Text("Ein unbekannter importierter Zusatz bleibt erhalten.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      optionPicker(
        "Farbschema für Portfolio Performance", key: Shared.schemaKey,
        options: Shared.ColorSchema.allCases.map { ($0.rawValue, $0.title) }
      ).disabled(
        widget.configuration[Shared.schemaKey].map {
          !$0.isEmpty && Shared.ColorSchema(rawValue: $0) == nil
        } ?? false
      ).help("Diese Einstellung wird beim PP-XML-Austausch verwendet. Vermögen zeigt Grüntöne.")
    }
  }

  private var seriesOptions: [(String, String)] {
    var options = document.accounts.map { ("Account" + $0.id, "Konto · " + $0.name) }
    options += visibility.portfolios(in: document).flatMap { row -> [(String, String)] in
      let name = assetStatusLabel(row.name, retired: row.retired)
      var result = [("Portfolio" + row.id, "Depot · " + name)]
      if row.referenceAccountId != nil {
        result.append(("[+]Portfolio" + row.id, "Depot + Verrechnungskonto · " + name))
      }
      return result
    }
    if ![
      .calculation, .topContributors, .topContributorsReturn, .taxRate, .feeRate, .tradeTurnover,
    ].contains(kind) {
      options += visibility.securities(in: document).map {
        ("Security" + $0.id, "Wertpapier · " + assetStatusLabel($0.name, retired: $0.retired))
      }
    }
    if kind == .ttwr || kind == .ttwrAnnualized {
      options += visibility.securities(in: document).map {
        ("[b]Security" + $0.id, "Benchmark · " + assetStatusLabel($0.name, retired: $0.retired))
      }
    }
    return options
  }

  private func optionPicker(
    _ label: String, key: String, options: [(String, String)], defaultLabel: String? = nil
  ) -> some View {
    let current = widget.configuration[key] ?? ""
    return Picker(
      label,
      selection: Binding(
        get: { widget.configuration[key] ?? "" },
        set: { widget.configuration[key] = optional($0) }
      )
    ) {
      Text(
        defaultLabel
          ?? ((key == "DATA_SERIES" || key == "SECONDARY_DATA_SERIES" || key == "CLIENT_FILTER")
            ? "Gesamtes Portfolio" : "Standard")
      ).tag("")
      if !current.isEmpty && !options.contains(where: { $0.0 == current }) {
        Text("Gespeicherte Auswahl").tag(current)
      }
      ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
    }
  }
}

func visibleDashboardHeatmapOptions(_ document: PortfolioDocument, visibility: AssetVisibility)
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
