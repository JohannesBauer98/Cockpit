import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneBenchmark: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Binding var selection: String
  @State private var completed: Query?
  @State private var comparison: BenchmarkResult?
  @State private var error: String?
  let push: (PhoneRoute) -> Void

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let id: String
  }

  var body: some View {
    let securities = visibility.securities(in: model.document)
    let selected = securities.first { $0.id == selection }
    let current = selected?.id ?? ""
    let selectedName = selected.map { assetStatusLabel($0.name, retired: $0.retired) } ?? L10n.text("Select Benchmark")
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options, id: current)
    VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      PhoneReportScopeControls { push(.reportSettings) }
      PhoneCard {
        PhoneReportPeriodControl().padding(.horizontal, 13).padding(.top, 6)
        PhoneSelectionMenu(title: L10n.text("Security"), selection: selectedName) {
          Picker(L10n.text("Security"), selection: Binding(get: { current }, set: { selection = $0 })) {
            Text(L10n.text("Select Benchmark")).tag("")
            ForEach(securities) { Text(assetStatusLabel($0.name, retired: $0.retired)).tag($0.id) }
          }.pickerStyle(.inline)
        }.padding(.horizontal, 13).padding(.vertical, 7)
          .accessibilityIdentifier("phone.benchmark.security")

        Divider()
        if query.id.isEmpty {
          PhoneEmpty(title: L10n.text("No Benchmark Selected"), symbol: "chart.line.uptrend.xyaxis",
            detail: L10n.text("Select a security with quote history."))
        } else if completed != query || model.reporting {
          ChartLoadingPlaceholder(height: BenchmarkChart.plotHeight, legendItems: 2).padding(13)
        } else if let error {
          PhoneMessages(title: L10n.text("Could Not Calculate Metrics"), messages: [error],
            symbol: "exclamationmark.triangle")
        } else if let comparison {
          PhoneRow(title: L10n.text("Benchmark Return in Period"),
            value: WorkbenchFormat.percent(comparison.changePercent, signed: true))
          PhoneRow(title: L10n.text("Annualized Benchmark Return"),
            value: WorkbenchFormat.percent(comparison.annualizedReturnPercent, signed: true))
          PhoneRow(title: L10n.text("Portfolio, Time-Weighted"),
            value: WorkbenchFormat.percent(model.overview?.twr, signed: true))
          FinancialContent(minHeight: BenchmarkChart.plotHeight) {
            BenchmarkChart(benchmark: comparison, portfolio: model.overview?.timeline ?? [])
              .id(query.id).padding(13)
          }
        }
      }
      if completed == query, let comparison, !comparison.warnings.isEmpty {
        PhoneMessages(title: L10n.text("Benchmark Notes"), messages: comparison.warnings,
          symbol: "exclamationmark.triangle")
      }
    }.task(id: query) {
      guard !query.id.isEmpty else { return }
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      do {
        let result = try await calculateReport {
          let context = try request.prepare()
          return try calculateBenchmark(context.document, securityId: query.id, options: reportOptionsWithStart(context))
        }
        guard !Task.isCancelled else { return }
        comparison = result
        error = nil
      } catch {
        guard !Task.isCancelled else { return }
        comparison = nil
        self.error = error.localizedDescription
      }
      completed = query
    }
  }
}
