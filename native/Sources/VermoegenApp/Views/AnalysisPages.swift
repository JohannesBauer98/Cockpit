import Charts
import Foundation
import PortfolioCore
import SwiftUI

private enum AnalysisTab: String, CaseIterable, Identifiable {
  case returns = "Rendite"
  case income = "Erträge"
  case risk = "Risiko"
  case securities = "Wertpapiere"
  case benchmark = "Benchmark"
  var id: Self { self }
}

struct AnalysisKey: Equatable {
  var options: OverviewOptions
  var scope: ReportScopeSelection
  var document: DocumentStamp
  var count: Int
  var selection: String

  @MainActor init(_ model: AppModel, selection: String = "") {
    options = model.options
    scope = model.reportScopeSelection
    document = DocumentStamp(model)
    count = model.document.transactions.count
    self.selection = selection
  }
}

extension ReportAnalysisRequest {
  @MainActor init(_ model: AppModel, options: OverviewOptions? = nil) {
    self.init(
      document: model.document, scope: model.reportScopeSelection, options: options ?? model.options
    )
  }
}

struct PerformancePage: View {
  @ObservedObject var model: AppModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let onSecurity: (String) -> Void
  let edit: (PortfolioCore.Transaction) -> Void
  @State private var tab: AnalysisTab = .returns
  @State private var attribution: PerformanceAttribution?
  @State private var items: [SecurityPerformance] = []
  @State private var benchmark: BenchmarkResult?
  @State private var income: [PortfolioCore.Transaction] = []
  @State private var benchmarkId = ""
  @State private var profileId = ""
  @State private var search = ""
  @State private var completed: AnalysisKey?
  @State private var failure: String?

  private var benchmarks: [Security] { visibility.securities(in: model.document) }
  private var selectedBenchmark: String {
    benchmarks.contains { $0.id == benchmarkId } ? benchmarkId : ""
  }
  private var key: AnalysisKey {
    AnalysisKey(model, selection: tab.rawValue + selectedBenchmark)
  }
  private var pending: Bool { completed != key }

  var body: some View {
    PageTitle(
      title: "Performance",
      subtitle: L10n.text("Wertentwicklung, Rendite und Erträge im gewählten Zeitraum.")
    ) { ReportScopePicker(model: model) }
    HStack {
      Picker(L10n.text("Analyse"), selection: $tab) {
        ForEach(AnalysisTab.allCases) { Text(L10n.text($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 385)
      Spacer()
      PeriodPicker(model: model)
    }
    DataWarnings(
      title: L10n.text("Bewertungshinweise"), messages: valuationWarnings(model.overview))
    if !pending, let failure {
      DataWarnings(
        title: L10n.text("Kennzahlen konnten nicht berechnet werden"), messages: [failure])
    }
    Group {
      switch tab {
      case .returns: returnsPanel
      case .income: incomePanel
      case .risk: riskPanel
      case .securities: securityPanel
      case .benchmark: benchmarkPanel
      }
    }.task(id: key) { await load() }
      .onChange(of: model.documentIdentity) { _, _ in profileId = "" }
  }

  private var returnsPanel: some View {
    let overview = model.overview
    return Group {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 145), spacing: 10), count: 3),
        spacing: 10
      ) {
        MetricCard(
          title: L10n.text("Interner Zinsfuß"),
          value: WorkbenchFormat.percent(overview?.irr, signed: true),
          detail: L10n.text("Geldgewichtete Rendite"), symbol: "chart.xyaxis.line", featured: true,
          masksValue: false)
        MetricCard(
          title: L10n.text("Zeitgewichtete Rendite"),
          value: WorkbenchFormat.percent(overview?.twr, signed: true),
          detail: L10n.text("Bereinigt um externe Zahlungsflüsse"), symbol: "waveform.path",
          masksValue: false)
        MetricCard(
          title: L10n.text("Einstandswert"),
          value: WorkbenchFormat.money(
            overview?.invested, overview?.baseCurrency ?? model.document.baseCurrency),
          detail: L10n.text("Offene Positionen zum Stichtag"), symbol: "wallet.bifold")
      }
      PerformanceProfilePanel(model: model, selection: $profileId)
      if !pending, let attribution { attributionPanel(attribution) }
    }
  }

  private func attributionPanel(_ value: PerformanceAttribution) -> some View {
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          L10n.text("Beiträge zur Wertentwicklung"),
          L10n.text("Erträge, Kosten und Marktbewegungen im Zeitraum"))
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], alignment: .leading,
          spacing: 11
        ) {
          metricDetail(
            L10n.text("Anfangswert"), WorkbenchFormat.money(value.startValue, value.currency))
          metricDetail(L10n.text("Endwert"), WorkbenchFormat.money(value.endValue, value.currency))
          metricDetail(
            L10n.text("Externe Nettozuflüsse"),
            WorkbenchFormat.money(value.netExternalFlows, value.currency))
          metricDetail(
            L10n.text("Bruttoerträge"), WorkbenchFormat.money(value.earningsGross, value.currency))
          metricDetail(L10n.text("Gebühren"), WorkbenchFormat.money(value.fees, value.currency))
          metricDetail(L10n.text("Steuern"), WorkbenchFormat.money(value.taxes, value.currency))
          metricDetail(
            L10n.text("Realisierte Kursgewinne"),
            WorkbenchFormat.money(value.realizedGain, value.currency))
          metricDetail(
            L10n.text("Unrealisierte Kursgewinne"),
            WorkbenchFormat.money(value.unrealizedGain, value.currency)
          )
          metricDetail(
            L10n.text("Währungseffekt"), WorkbenchFormat.money(value.currencyGain, value.currency))
          metricDetail(
            L10n.text("Anlage- und Währungseffekt"),
            WorkbenchFormat.money(value.investmentAndCurrencyChange, value.currency))
        }
        DataWarnings(title: L10n.text("Hinweise"), messages: value.warnings)
      }.padding(14)
    }
  }

  private var incomePanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          L10n.text("Ertragsbuchungen"), L10n.text("Dividenden und Zinsen im Berichtsbereich")
        ).padding(
          [.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if income.isEmpty {
          EmptyPanel(
            L10n.text("Keine Erträge im Zeitraum"),
            L10n.text("Ändere den Zeitraum oder den Berichtsbereich."))
        } else {
          if case .group = model.reportScopeSelection {
            Text(
              L10n.text(
                "Beträge gemäß Gruppenanteilen. Beim Bearbeiten öffnet sich die Originalbuchung.")
            )
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
          }
          BookingTable(rows: income, document: model.document) { row in
            if let original = originalReportBooking(row, in: model.document) {
              edit(original)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private var riskPanel: some View {
    let result = calculateRisk(model.overview?.timeline ?? [])
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          L10n.text("Risikokennzahlen"), L10n.text("Schwankung und Rückgänge im gewählten Zeitraum")
        )
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], alignment: .leading,
          spacing: 12
        ) {
          metricDetail(
            L10n.text("Volatilität (annualisiert)"),
            WorkbenchFormat.percent(result.annualizedVolatilityPercent))
          metricDetail(
            L10n.text("Volatilität im Zeitraum"),
            WorkbenchFormat.percent(result.periodVolatilityPercent))
          metricDetail(
            L10n.text("Abwärtsabweichung"), WorkbenchFormat.percent(result.downsideDeviationPercent)
          )
          metricDetail(
            L10n.text("Maximaler Drawdown"), WorkbenchFormat.percent(result.maxDrawdownPercent))
          metricDetail(
            L10n.text("Drawdown von / bis"),
            "\(WorkbenchFormat.dayLabel(result.maxDrawdownStart)) – \(WorkbenchFormat.dayLabel(result.maxDrawdownEnd))"
          )
          metricDetail(
            L10n.text("Längster Drawdown"),
            result.longestDrawdownDays.map { L10n.text("%@ Tage", String(describing: $0)) } ?? "—")
          metricDetail(
            L10n.text("Längste Erholungszeit"),
            result.longestRecoveryDays.map { L10n.text("%@ Tage", String(describing: $0)) } ?? "—")
          metricDetail(L10n.text("Beobachtete Handelstage"), String(result.observations))
        }
        DataWarnings(title: L10n.text("Hinweise zur Risikobewertung"), messages: result.warnings)
      }.padding(14)
    }
    RiskReturnPanel(model: model, portfolioRisk: result, onSecurity: onSecurity)
  }

  private var securityPanel: some View {
    let securities = visibility.visibleSecurityIDs(in: model.document)
    let visible = items.filter { securities.contains($0.securityId) }
    let rows = visible.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
      .sorted { left, right in
        if hidesFinancialValues {
          return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
        return (WorkbenchFormat.decimal(left.endValue) ?? 0)
          > (WorkbenchFormat.decimal(right.endValue) ?? 0)
      }.map(SecurityResult.init)
    return Panel {
      VStack(alignment: .leading, spacing: 8) {
        PanelTitle(
          title: L10n.text("Wertpapierperformance"),
          subtitle: L10n.text("Rendite und Erträge je Wertpapier")
        ) {
          SearchField(placeholder: L10n.text("Wertpapier suchen"), value: $search)
        }.padding([.horizontal, .top], 14)
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        } else if rows.isEmpty {
          EmptyPanel(
            L10n.text("Keine Wertpapierperformance"),
            visible.isEmpty && !items.isEmpty
              ? L10n.text(
                "Inaktive Wertpapiere kannst du unter Einstellungen → Allgemein einblenden.")
              : L10n.text("Für diese Auswahl liegen keine Kennzahlen vor."))
        } else {
          Table(rows) {
            TableColumn(L10n.text("Wertpapier")) { row in
              Button(row.value.name) { onSecurity(row.id) }.buttonStyle(.link).lineLimit(1)
            }.width(min: 140)
            TableColumn(L10n.text("Endwert")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.endValue, row.value.currency)
              ).monospacedDigit()
            }.width(min: 74, ideal: 100)
            TableColumn(L10n.text("Zeitgew. Rendite")) { row in
              Text(WorkbenchFormat.percent(row.value.twr, signed: true)).monospacedDigit()
            }.width(min: 80, ideal: 96)
            TableColumn(L10n.text("Int. Zinsfuß")) { row in
              Text(WorkbenchFormat.percent(row.value.irr, signed: true)).monospacedDigit()
            }.width(min: 67, ideal: 85)
            TableColumn(L10n.text("Dividenden")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.dividends, row.value.currency)
              ).monospacedDigit()
            }.width(min: 71, ideal: 92)
            TableColumn(L10n.text("Gebühren")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.fees, row.value.currency)
              ).monospacedDigit()
            }.width(min: 62, ideal: 76)
            TableColumn(L10n.text("Steuern")) { row in
              FinancialValue(
                WorkbenchFormat.money(row.value.taxes, row.value.currency)
              ).monospacedDigit()
            }.width(min: 56, ideal: 70)
          }.tableStyle(.inset(alternatesRowBackgrounds: true)).frame(
            height: tableHeight(rows.count))
        }
        DataWarnings(
          title: L10n.text("Hinweise zur Wertpapierperformance"),
          messages: visible.flatMap { row in row.warnings.map { "\(row.name): \($0)" } }
        )
        .padding(.horizontal, 14).padding(.bottom, 8)
      }
    }
  }

  private var benchmarkPanel: some View {
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        PanelTitle(
          title: "Benchmark", subtitle: L10n.text("Vergleich mit dem Kursverlauf eines Wertpapiers")
        ) {
          Picker(
            L10n.text("Wertpapier"),
            selection: Binding(get: { selectedBenchmark }, set: { benchmarkId = $0 })
          ) {
            Text(L10n.text("Benchmark wählen")).tag("")
            ForEach(benchmarks) {
              Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id)
            }
          }.labelsHidden().frame(maxWidth: 215)
        }
        if pending {
          ProgressView().frame(maxWidth: .infinity, minHeight: 130)
        } else if let benchmark {
          HStack(spacing: 20) {
            metricDetail(
              L10n.text("Benchmark im Zeitraum"),
              WorkbenchFormat.percent(benchmark.changePercent, signed: true))
            metricDetail(
              L10n.text("Benchmark annualisiert"),
              WorkbenchFormat.percent(benchmark.annualizedReturnPercent, signed: true))
            metricDetail(
              L10n.text("Portfolio, zeitgewichtet"),
              WorkbenchFormat.percent(model.overview?.twr, signed: true)
            )
          }
          FinancialContent(minHeight: 215) {
            BenchmarkChart(benchmark: benchmark, portfolio: model.overview?.timeline ?? [])
              .id(selectedBenchmark)
          }
          DataWarnings(title: L10n.text("Benchmark-Hinweise"), messages: benchmark.warnings)
        } else {
          EmptyPanel(
            L10n.text("Keine Benchmark gewählt"),
            L10n.text("Wähle ein Wertpapier mit Kurshistorie aus."),
            symbol: "chart.line.uptrend.xyaxis")
        }
      }.padding(14)
    }
  }

  @MainActor private func load() async {
    let key = key
    let request = ReportAnalysisRequest(model)
    let selection = tab
    let securityId = selectedBenchmark
    failure = nil
    do {
      switch selection {
      case .returns:
        attribution = try await calculateReport {
          let context = try request.prepare()
          return try calculateAttribution(
            context.document, options: reportOptionsWithStart(context))
        }
      case .securities:
        items = try await calculateReport {
          let context = try request.prepare()
          return try calculateSecurityPerformance(
            context.document, options: reportOptionsWithStart(context))
        }
      case .benchmark:
        benchmark = nil
        if !securityId.isEmpty {
          benchmark = try await calculateReport {
            let context = try request.prepare()
            return try calculateBenchmark(
              context.document, securityId: securityId, options: reportOptionsWithStart(context))
          }
        }
      case .income:
        income = try await calculateReport { reportIncomeBookings(try request.prepare()) }
      case .risk: break
      }
    } catch {
      if !Task.isCancelled {
        failure = error.localizedDescription
        attribution = nil
        items = []
        income = []
      }
    }
    if !Task.isCancelled { completed = key }
  }
}

private struct PerformanceProfilePanel: View {
  @ObservedObject var model: AppModel
  @Binding var selection: String
  @State private var rendered: DashboardReportResult?
  @State private var completed: AnalysisKey?

  private var profiles: [ChartProfile] {
    DashboardChartCatalog(model.document.chartProfiles).profiles(isReturn: true)
  }

  private var profileId: String? {
    profiles.first { $0.id == selection }?.id ?? profiles.first?.id
  }

  private var key: AnalysisKey { AnalysisKey(model, selection: profileId ?? "") }

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 9) {
        PanelTitle(
          title: L10n.text("Renditeentwicklung"),
          subtitle: L10n.text("Zeitgewichtete Rendite und ausgewählte Vergleiche")
        ) {
          ChartProfileManagerButton(
            model: model, initialSet: .performance, initialProfileId: profileId
          ) { profile in
            if profile?.set == .performance { selection = profile?.id ?? "" }
          }
        }
        if profiles.isEmpty {
          WealthChart(
            points: model.overview?.timeline ?? [],
            currency: model.overview?.baseCurrency ?? model.document.baseCurrency,
            returnSeries: true)
        } else {
          ChartProfilePicker(profiles: profiles, selection: $selection).frame(maxWidth: 350)
          if completed != key {
            ProgressView(L10n.text("Diagramm wird berechnet"))
              .frame(maxWidth: .infinity, minHeight: 110)
          } else if let rendered {
            switch rendered.report {
            case .chart(let output, let isReturn):
              DashboardSeriesChart(
                output: output, isReturn: isReturn, currency: model.document.baseCurrency,
                height: 230)
            case .unavailable(let message):
              DataWarnings(
                title: L10n.text("Profil konnte nicht berechnet werden"), messages: [message])
            default: EmptyView()
            }
            DataWarnings(title: L10n.text("Bewertungshinweise"), messages: rendered.warnings)
          }
        }
      }.padding(14)
    }
    .task(id: key) { await load() }
    .onChange(of: model.documentIdentity) { _, _ in
      completed = nil
      rendered = nil
    }
    .onChange(of: profiles.map(\.id)) { _, ids in
      if !ids.contains(selection) { selection = "" }
    }
  }

  private func load() async {
    guard let profileId else { return }
    let key = key
    let request = ReportAnalysisRequest(model)
    let result: DashboardReportResult
    do {
      result = try await calculateReport {
        try renderPerformanceChartProfile(profileId, request: request)
      }
    } catch {
      result = DashboardReportResult(report: .unavailable(error.localizedDescription))
    }
    guard !Task.isCancelled, key == self.key else { return }
    rendered = result
    completed = key
  }
}

private struct SecurityResult: Identifiable {
  var id: String { value.securityId }
  let value: SecurityPerformance
}

private struct BenchmarkChart: View {
  private struct Point: Identifiable {
    let date: Date
    var portfolio: Double?
    var benchmark: Double?
    var id: Date { date }
  }

  private let points: [Point]
  private let dates: [Date]
  private let portfolioCount: Int
  private let benchmarkCount: Int
  private let baseline: Double
  @State private var selection = ChartSelection<Date>()

  init(benchmark: BenchmarkResult, portfolio: [TimelinePoint]) {
    var byDate: [Date: Point] = [:]
    for point in portfolio {
      guard let date = WorkbenchFormat.day(point.date), let value = point.returnPercent,
        value.isFinite
      else { continue }
      byDate[date, default: Point(date: date)].portfolio = value
    }
    for point in benchmark.timeline {
      guard let date = WorkbenchFormat.day(point.date), point.returnPercent.isFinite else {
        continue
      }
      byDate[date, default: Point(date: date)].benchmark = point.returnPercent
    }
    let dates = byDate.keys.sorted()
    let points = dates.compactMap { byDate[$0] }
    let portfolioValues = points.compactMap(\.portfolio)
    self.dates = dates
    self.points = points
    portfolioCount = portfolioValues.count
    benchmarkCount = points.count { $0.benchmark != nil }
    baseline = portfolioValues.min() ?? 0
  }

  var body: some View {
    if let first = dates.first, let last = dates.last {
      let selected = selection.value.flatMap { date in points.first { $0.date == date } }
      let calendar = WorkbenchFormat.calendar
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(points) { point in
            if let value = point.portfolio {
              if portfolioCount > 1 {
                AreaMark(
                  x: .value(L10n.text("Datum"), point.date),
                  yStart: .value(L10n.text("Untergrenze"), baseline),
                  yEnd: .value(L10n.text("Rendite"), value)
                )
                .foregroundStyle(WorkbenchChartStyle.areaGradient())
                .accessibilityHidden(true)
                LineMark(
                  x: .value(L10n.text("Datum"), point.date), y: .value(L10n.text("Rendite"), value),
                  series: .value(L10n.text("Reihe"), "Portfolio")
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
                .lineStyle(WorkbenchChartStyle.lineStroke)
              } else {
                returnPoint(date: point.date, value: value, color: WorkbenchChartStyle.primary)
              }
            }
            if let value = point.benchmark {
              if benchmarkCount > 1 {
                LineMark(
                  x: .value(L10n.text("Datum"), point.date), y: .value(L10n.text("Rendite"), value),
                  series: .value(L10n.text("Reihe"), "Benchmark")
                )
                .foregroundStyle(WorkbenchChartStyle.muted)
                .lineStyle(WorkbenchChartStyle.comparisonStroke)
              } else {
                returnPoint(date: point.date, value: value, color: WorkbenchChartStyle.muted)
              }
            }
          }
          if let selected {
            ChartSelectionRule(date: selected.date)
            if let value = selected.portfolio, portfolioCount > 1 {
              returnPoint(date: selected.date, value: value, color: WorkbenchChartStyle.primary)
                .accessibilityHidden(true)
            }
            if let value = selected.benchmark, benchmarkCount > 1 {
              returnPoint(date: selected.date, value: value, color: WorkbenchChartStyle.muted)
                .accessibilityHidden(true)
            }
          }
        }
        .chartPointerSelection($selection) { proxy, point, _ in
          nearestChartValue(to: proxy.value(atX: point.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(spansYears: !calendar.isDate(first, equalTo: last, toGranularity: .year))
        .workbenchValueAxis { WorkbenchFormat.percent($0, fractionDigits: 0...2) }
        .frame(height: 215)
        .accessibilityLabel(L10n.text("Vergleich von Benchmark und Portfolio"))

        HStack(spacing: 14) {
          Label("Portfolio", systemImage: "minus").foregroundStyle(WorkbenchChartStyle.primary)
          Label("Benchmark", systemImage: "ellipsis").foregroundStyle(WorkbenchChartStyle.muted)
        }.font(.caption)

        ChartDetailStrip(
          title: selected.map { WorkbenchFormat.dayLabel(WorkbenchFormat.iso($0.date)) },
          values: [
            .init(
              label: "Portfolio", value: WorkbenchFormat.percent(selected?.portfolio, signed: true),
              color: WorkbenchChartStyle.primary),
            .init(
              label: "Benchmark", value: WorkbenchFormat.percent(selected?.benchmark, signed: true),
              color: WorkbenchChartStyle.muted),
          ])
      }
      .onChange(of: first) { _, _ in selection.reset() }
      .onChange(of: last) { _, _ in selection.reset() }
    } else {
      EmptyPanel(
        L10n.text("Keine bewertbare Zeitreihe"),
        L10n.text("Für den Zeitraum liegen keine vollständigen Renditen vor."),
        symbol: "chart.xyaxis.line")
    }
  }

  private func returnPoint(date: Date, value: Double, color: Color) -> some ChartContent {
    PointMark(x: .value(L10n.text("Datum"), date), y: .value(L10n.text("Rendite"), value))
      .foregroundStyle(color)
      .symbolSize(48)
  }
}

@MainActor func metricDetail(_ title: String, _ value: String) -> some View {
  VStack(alignment: .leading, spacing: 4) {
    Text(title).font(.caption).foregroundStyle(.secondary)
    FinancialValue(value).font(.subheadline.weight(.semibold)).monospacedDigit()
  }.accessibilityElement(children: .combine)
}
