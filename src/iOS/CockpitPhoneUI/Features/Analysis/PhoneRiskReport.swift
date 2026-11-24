import AnalysisState
import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneRiskReport: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var returns = RiskReturnMetric.twr
  @State private var measure = RiskMeasure.volatility
  @State private var includeSecurities = true
  @State private var benchmarkID = ""
  @State private var showUnitLine = false
  @State private var selection = ChartSelection<String>()
  @State private var completed: Query?
  @State private var comparison = RiskReturnComparisons()
  let push: (PhoneRoute) -> Void

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let includeSecurities: Bool
    let benchmarkID: String?
    let securityIDs: Set<String>
  }

  var body: some View {
    let benchmarks = visibility.securities(in: model.document).filter { !$0.prices.isEmpty }
    let current = benchmarks.contains { $0.id == benchmarkID } ? benchmarkID : ""
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options,
      includeSecurities: includeSecurities, benchmarkID: current.isEmpty ? nil : current,
      securityIDs: visibility.visibleSecurityIDs(in: model.document))
    let overview = model.overview
    let risk = overview.map { calculateRisk($0.timeline) }
    let portfolio: RiskReturnSeries? = if let overview, let risk {
      RiskReturnSeries.portfolio(overview, name: query.scope.title(in: model.document), risk: risk)
    } else { nil }
    let series = portfolio.map { [$0] + comparison.series } ?? []
    let points = series.compactMap { $0.point(returns: returns, measure: measure) }
    VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      PhoneReportScopeControls { push(.reportSettings) }
      PhoneCard {
        PhoneReportPeriodControl().padding(.horizontal, 13).padding(.top, 6)
        controls(benchmarks, current: current).padding(13)
        if model.reporting && overview == nil {
          ChartLoadingPlaceholder(height: RiskReturnChart.plotHeight).padding(13)
        } else if overview == nil {
          PhoneReportState().padding(13)
        } else if completed != query {
          ChartLoadingPlaceholder(height: RiskReturnChart.plotHeight).padding(13)
        } else if points.isEmpty {
          PhoneEmpty(title: L10n.text("No Comparison Data"), symbol: "chart.dots.scatter",
            detail: L10n.text("Select a period with quotes and holdings or add a benchmark."))
        } else {
          FinancialContent(minHeight: RiskReturnChart.plotHeight) {
            RiskReturnChart(points: points, measure: measure, returns: returns,
              showUnitLine: showUnitLine, selection: $selection).padding(13)
          }
        }
      }
      if let risk {
        if completed == query, !points.isEmpty {
          PhoneSection(L10n.text("Data Series")) {
            PhoneCard {
              ForEach(points) { point in
                if let id = point.series.securityId {
                  Button { push(.security(id)) } label: { pointRow(point, next: true) }
                    .buttonStyle(.plain)
                } else { pointRow(point, next: false) }
                Divider().padding(.leading, 54)
              }
            }
          }
          let unavailable = series.count - points.count
          if unavailable > 0 {
            Text(L10n.text("%@ series with incomplete return or risk data.", String(unavailable)))
              .font(.footnote).foregroundStyle(.secondary)
          }
        }
        if completed == query, !comparison.warnings.isEmpty {
          PhoneMessages(title: L10n.text("Comparison Series Notes"), messages: comparison.warnings,
            symbol: "exclamationmark.triangle")
        }
        metrics(risk)
      }
    }
    .task(id: query) {
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let result = try await calculateReport {
          let context = try request.prepare()
          return loadRiskReturnComparisons(context.document, options: reportOptionsWithStart(context),
            includeSecurities: query.includeSecurities, benchmarkId: query.benchmarkID, securityIDs: query.securityIDs)
        }
        guard !Task.isCancelled else { return }
        comparison = result
      } catch {
        guard !Task.isCancelled else { return }
        comparison = RiskReturnComparisons(warnings: [error.localizedDescription])
      }
      completed = query
    }
    .onChange(of: query) { selection.reset() }
    .onChange(of: measure) { selection.reset() }
    .onChange(of: returns) { selection.reset() }
    .onChange(of: hidden) { selection.reset() }
  }

  private func controls(_ benchmarks: [Security], current: String) -> some View {
    let selectedBenchmark = benchmarks.first { $0.id == current }.map {
      assetStatusLabel($0.name, retired: $0.retired)
    }
    let riskMeasure = L10n.legacyText(measure.rawValue)
    return VStack(alignment: .leading, spacing: 6) {
      Picker(L10n.text("Return"), selection: $returns) {
        ForEach(RiskReturnMetric.allCases) { Text(L10n.legacyText($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).controlSize(.small)
      ChartSettingsMenu(selection: [riskMeasure, selectedBenchmark].compactMap { $0 }.joined(separator: " · ")) {
        Menu(L10n.text("Risk Measure")) {
          ForEach(RiskMeasure.allCases) { option in
            Button { measure = option } label: {
              if measure == option { Label(L10n.legacyText(option.rawValue), systemImage: "checkmark") }
              else { Text(L10n.legacyText(option.rawValue)) }
            }
          }
        }
        .accessibilityIdentifier("phone.risk.measure")
        Toggle(L10n.text("Compare Securities"), isOn: $includeSecurities)
        Menu(L10n.text("Benchmark")) {
          Button(L10n.text("None")) { benchmarkID = "" }
          ForEach(benchmarks) { security in
            let title = assetStatusLabel(security.name, retired: security.retired)
            Button { benchmarkID = security.id } label: {
              if current == security.id { Label(title, systemImage: "checkmark") }
              else { Text(title) }
            }
          }
        }
        .accessibilityIdentifier("phone.risk.benchmark")
        Toggle(L10n.text("Unit Risk Line"), isOn: $showUnitLine)
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
      .accessibilityIdentifier("phone.risk.chart-settings")
    }
  }

  private func pointRow(_ point: RiskReturnPoint, next: Bool) -> some View {
    PhoneRow(title: point.series.name, detail: L10n.legacyText(point.series.kind.rawValue),
      symbol: "chart.dots.scatter",
      value: L10n.text("%@ risk, %@ return", WorkbenchFormat.percent(point.volatility),
        WorkbenchFormat.percent(point.performance, signed: true)), next: next)
  }

  private func metrics(_ risk: RiskMetrics) -> some View {
    PhoneSection(L10n.text("Risk Metrics")) {
      PhoneCard {
        PhoneRow(title: L10n.text("Volatility (Annualised)"),
          value: WorkbenchFormat.percent(risk.annualizedVolatilityPercent))
        PhoneRow(title: L10n.text("Volatility in Period"),
          value: WorkbenchFormat.percent(risk.periodVolatilityPercent))
        PhoneRow(title: L10n.text("Downside Deviation"),
          value: WorkbenchFormat.percent(risk.downsideDeviationPercent))
        PhoneRow(title: L10n.text("Maximum Drawdown"),
          value: WorkbenchFormat.percent(risk.maxDrawdownPercent))
        PhoneRow(title: L10n.text("Drawdown Start / End"),
          value: "\(WorkbenchFormat.dayLabel(risk.maxDrawdownStart)) – \(WorkbenchFormat.dayLabel(risk.maxDrawdownEnd))")
        PhoneRow(title: L10n.text("Longest Drawdown"), value: duration(risk.longestDrawdownDays))
        PhoneRow(title: L10n.text("Longest Recovery Time"), value: duration(risk.longestRecoveryDays))
        PhoneRow(title: L10n.text("Trading Days Observed"), value: String(risk.observations))
      }
      if !risk.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Risk Assessment Notes"), messages: risk.warnings,
          symbol: "exclamationmark.triangle")
      }
    }
  }

  private func duration(_ days: Int?) -> String {
    days.map { L10n.text("%@ days", String($0)) } ?? "—"
  }
}
