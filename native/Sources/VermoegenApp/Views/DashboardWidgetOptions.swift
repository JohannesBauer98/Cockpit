import PortfolioCore
import SwiftUI

struct DashboardWidgetOptions: View {
  let kind: DashboardWidgetKind
  @Binding var widget: DashboardWidget
  let document: PortfolioDocument
  @Environment(\.assetVisibility) private var visibility

  var body: some View {
    if selectsFilter {
      optionPicker(L10n.text("Konto-/Depotfilter"), key: "CLIENT_FILTER", options: portfolioFilters)
    } else if selectsSeries {
      optionPicker(L10n.text("Datenreihe"), key: "DATA_SERIES", options: seriesOptions)
    }
    if kind == .ratio {
      optionPicker(
        L10n.text("Vergleichsdatenreihe"), key: "SECONDARY_DATA_SERIES", options: seriesOptions)
    }
    if kind.usesEarnings {
      optionPicker(
        L10n.text("Ertragsart"), key: "EARNING_TYPE",
        options: [
          ("EARNINGS", L10n.text("Dividenden und Zinsen")), ("DIVIDENDS", L10n.text("Dividenden")),
          ("INTEREST", L10n.text("Zinsen")),
        ])
      grossNetPicker
    }
    if kind == .investmentsHeatmap {
      optionPicker(
        L10n.text("Buchungsauswahl"), key: "EARNING_TYPE",
        options: [
          ("INVESTMENTS_MINUS_REVENUE", L10n.text("Zugänge abzüglich Abgänge")),
          ("INVESTMENTS", L10n.text("Nur Käufe und Einlieferungen")),
        ], defaultLabel: L10n.text("Zugänge abzüglich Abgänge"))
      optionPicker(
        L10n.text("Berechnung"), key: "NET_GROSS",
        options: [("NET", L10n.text("Netto")), ("GROSS", L10n.text("Brutto"))],
        defaultLabel: L10n.text("Netto"))
      if settingValues(widget, "LAYOUT").isSubset(of: ["AVERAGE"]) {
        Toggle(
          L10n.text("Monatsdurchschnitt pro Jahr anzeigen"),
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("AVERAGE") },
            set: { widget.configuration["LAYOUT"] = $0 ? "AVERAGE" : nil }
          ))
      } else {
        Text(L10n.text("Das importierte Layout enthält unbekannte Optionen und bleibt erhalten."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if kind == .returnChart {
      optionPicker(
        L10n.text("Zeitliche Gruppierung"), key: "AGGREGATION",
        options: DashboardChartAggregation.allCases.map { ($0.rawValue, $0.label) },
        defaultLabel: L10n.text("Täglich"))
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
        L10n.text("Zeiteinheit"), key: "METRIC",
        options: [("DAY", L10n.text("Tage")), ("YEAR", L10n.text("Jahre"))])
    }
    if kind == .topContributors || kind == .topContributorsReturn {
      Stepper(
        L10n.text("Anzahl der Einträge: %@", String(contributorCount)),
        value: Binding(
          get: { contributorCount },
          set: { widget.configuration["COUNT"] = String($0) }
        ), in: 1...10)
      if kind == .topContributors {
        Toggle(
          L10n.text("Nur Wertpapier-Kursbeiträge"),
          isOn: Binding(
            get: { settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") },
            set: { widget.configuration["LAYOUT"] = $0 ? "ONLY_SECURITIES" : nil }
          ))
        if !settingValues(widget, "LAYOUT").contains("ONLY_SECURITIES") {
          Text(L10n.text("Das erweiterte Layout ist noch nicht verfügbar."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    if kind == .activityChart {
      optionPicker(
        L10n.text("Gruppierung"), key: "AGGREGATION",
        options: [
          ("COUNT", L10n.text("Anzahl je Monat")), ("SUM", L10n.text("Betrag je Monat")),
          ("COUNT_BY_YEAR", L10n.text("Anzahl je Jahr")),
          ("SUM_BY_YEAR", L10n.text("Betrag je Jahr")),
        ])
      optionPicker(
        L10n.text("Buchungen"), key: "TRANSACTION_FILTER",
        options: [
          ("ALL_TRANSACTIONS", L10n.text("Alle Wertpapiergeschäfte")),
          ("BUYS_ONLY", L10n.text("Nur Käufe")),
          ("SELLS_ONLY", L10n.text("Nur Verkäufe")),
          ("ALL_INBOUND", L10n.text("Käufe und Einlieferungen")),
          ("ALL_OUTBOUND", L10n.text("Verkäufe und Auslieferungen")),
        ])
    }
    if kind == .dividendEvents {
      optionPicker(
        L10n.text("Wertpapierauswahl"), key: "SECURITY_FILTER",
        options: [
          ("ALL", L10n.text("Alle")), ("ACTIVE", L10n.text("Aktive")),
          ("OWNED", L10n.text("Gehaltene")),
        ])
      optionPicker(
        L10n.text("Datumsart"), key: "DATE_TYPE_FILTER",
        options: [
          ("ALL_DATES", L10n.text("Ex- und Zahlungstage")),
          ("EX_DIVIDEND_DATE", L10n.text("Ex-Tage")),
          ("PAYMENT_DATE", L10n.text("Zahlungstage")),
        ])
      optionPicker(
        L10n.text("Termine ab"), key: "START_YEAR",
        options: [
          ("TODAY", L10n.text("Heute")), ("ONE_WEEK_AGO", L10n.text("Vor einer Woche")),
          ("ONE_MONTH_AGO", L10n.text("Vor einem Monat")),
          ("THREE_MONTHS_AGO", L10n.text("Vor drei Monaten")),
        ])
    }
    if [.calculation, .taxRate, .feeRate].contains(kind) {
      optionPicker(
        L10n.text("Einstandsmethode"), key: "COST_METHOD",
        options: [("FIFO", "FIFO"), ("MOVING_AVERAGE", L10n.text("Gleitender Durchschnitt"))])
    }
    if chartKind {
      optionPicker(
        L10n.text("Diagrammhöhe"), key: "HEIGHT",
        options: [
          ("SMALLER", L10n.text("Klein")), ("NORMAL", "Normal"), ("BIGGER", L10n.text("Groß")),
          ("TWOX", L10n.text("Doppelt")), ("THREEX", L10n.text("Dreifach")),
          ("FOURX", L10n.text("Vierfach")), ("FIVEX", L10n.text("Fünffach")),
        ])
      optionPicker(
        L10n.text("Y-Achse"), key: "SHOW_Y_AXIS",
        options: [("true", L10n.text("Anzeigen")), ("false", L10n.text("Ausblenden"))])
    }
  }

  private var contributorCount: Int { min(10, dashboardContributorCount(widget)) }

  private var clientSeriesOptions: some View {
    let selection = DashboardClientSeriesSelection(
      widget.configuration[DashboardClientSeriesSelection.key])
    return DisclosureGroup(L10n.text("Diagrammreihen")) {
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
          Text(L10n.text("Bei leerer Auswahl lädt das Diagramm die drei Standardreihen."))
            .font(.caption).foregroundStyle(.secondary)
        }
        Button(L10n.text("Standardreihen wiederherstellen")) {
          DashboardClientSeriesSelection.reset(in: &widget)
        }
        .disabled(selection.code == nil)
      } else {
        Text(
          L10n.text("Die importierte Auswahl enthält unbekannte Einträge und bleibt unverändert.")
        )
        .font(.caption).foregroundStyle(.secondary)
        Text(selection.code ?? "").font(.caption.monospaced()).textSelection(.enabled)
      }
    }
  }

  private var grossNetPicker: some View {
    optionPicker(
      L10n.text("Berechnung"), key: "NET_GROSS",
      options: [("NET", L10n.text("Netto")), ("GROSS", L10n.text("Brutto"))])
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
        result.append((row.id + "," + account, name + L10n.text(" + Verrechnungskonto")))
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
        L10n.text("Datenreihe"), key: Config.primaryKey, options: rows,
        defaultLabel: L10n.text("Standard · Gesamtes Portfolio"))
      optionPicker(
        L10n.text("Vergleichsreihe"), key: Config.baselineKey, options: rows,
        defaultLabel: L10n.text("Ohne Vergleich"))
      if widget.configuration[Config.baselineKey]?.isEmpty == false {
        optionPicker(
          L10n.text("Vergleichsmethode"), key: Config.operatorKey,
          options: Config.Operator.allCases.map { ($0.rawValue, $0.title) },
          defaultLabel: L10n.text("Standard · Differenz in Prozentpunkten")
        ).disabled(!calculation.valid)
      }
      DisclosureGroup(L10n.text("Monatszusätze")) {
        ForEach(Shared.Ornament.allCases, id: \.self) { ornament in
          Toggle(
            ornament.title,
            isOn: Binding(
              get: { layout.values.contains(ornament) },
              set: { Shared.set(ornament, enabled: $0, in: &widget) }))
        }.disabled(!layout.valid)
        if !layout.valid {
          Text(L10n.text("Ein unbekannter importierter Zusatz bleibt erhalten."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      optionPicker(
        L10n.text("Farbschema für Portfolio Performance"), key: Shared.schemaKey,
        options: Shared.ColorSchema.allCases.map { ($0.rawValue, $0.title) }
      ).disabled(
        widget.configuration[Shared.schemaKey].map {
          !$0.isEmpty && Shared.ColorSchema(rawValue: $0) == nil
        } ?? false
      ).help(
        L10n.text(
          "Diese Einstellung wird beim PP-XML-Austausch verwendet. Vermögen zeigt Grüntöne."))
    }
  }

  private var seriesOptions: [(String, String)] {
    var options = document.accounts.map { ("Account" + $0.id, L10n.text("Konto · ") + $0.name) }
    options += visibility.portfolios(in: document).flatMap { row -> [(String, String)] in
      let name = assetStatusLabel(row.name, retired: row.retired)
      var result = [("Portfolio" + row.id, L10n.text("Depot · ") + name)]
      if row.referenceAccountId != nil {
        result.append(("[+]Portfolio" + row.id, L10n.text("Depot + Verrechnungskonto · ") + name))
      }
      return result
    }
    if ![
      .calculation, .topContributors, .topContributorsReturn, .taxRate, .feeRate, .tradeTurnover,
    ].contains(kind) {
      options += visibility.securities(in: document).map {
        (
          "Security" + $0.id,
          L10n.text("Wertpapier · ") + assetStatusLabel($0.name, retired: $0.retired)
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
            ? L10n.text("Gesamtes Portfolio") : L10n.text("Standard"))
      ).tag("")
      if !current.isEmpty && !options.contains(where: { $0.0 == current }) {
        Text(L10n.text("Gespeicherte Auswahl")).tag(current)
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
