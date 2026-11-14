import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

/// The preview uses the production chart's palette. The editor rows replace its legend.
struct ChartProfilePreview<Rows: View>: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var completed: Query?
  @State private var result: DashboardReportResult?
  let profile: ChartProfile
  let stamp: DocumentStamp
  let request: ReportAnalysisRequest
  @ViewBuilder let rows: ([String: Color]) -> Rows

  private struct Query: Equatable {
    let profile: ChartProfile
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let isMasked: Bool
  }

  var body: some View {
    var draft = profile
    // Renaming the profile does not change the plot.
    draft.name = ""
    let query = Query(profile: draft, stamp: stamp, scope: request.scope, options: request.options,
      isMasked: hidesFinancialValues && !profile.set.isReturn)
    let current = query == completed && !query.isMasked ? result : nil
    return VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 8) {
        Text(L10n.text("Preview")).font(.headline).accessibilityAddTraits(.isHeader)
        content(query, report: current)
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10).strokeBorder(WorkbenchStyle.panelBorder.opacity(0.5))
          .allowsHitTesting(false)
      }
      rows(seriesColors(current))
    }
    .task(id: query) { await load(query) }
  }

  @ViewBuilder private func content(_ query: Query, report: DashboardReportResult?) -> some View {
    if query.isMasked {
      FinancialPrivacyNotice(minHeight: 140)
    } else if !hasVisibleSeries(query.profile) {
      EmptyPanel(L10n.text("No Visible Lines"), L10n.text("Turn on a series to preview it."),
        symbol: "eye.slash")
    } else if let report {
      switch report.report {
      case .chart(let output, let isReturn):
        DashboardSeriesChart(output: output, isReturn: isReturn,
          currency: request.options.currency ?? request.document.baseCurrency, height: 160,
          isPreview: true)
        DataWarnings(title: L10n.text("Valuation Notes"), messages: report.warnings)
      case .unavailable(let message):
        DataWarnings(title: L10n.text("Could Not Calculate Profile"), messages: [message])
      default:
        EmptyPanel(L10n.text("No Valuation Series Available"),
          L10n.text("There is no complete valuation data for this chart."), symbol: "chart.xyaxis.line")
      }
    } else {
      ProgressView(L10n.text("Calculating Chart")).frame(maxWidth: .infinity, minHeight: 160)
    }
  }

  private func seriesColors(_ report: DashboardReportResult?) -> [String: Color] {
    guard let report, case .chart(let output, _) = report.report else { return [:] }
    return Dictionary(uniqueKeysWithValues: output.series.enumerated().compactMap { index, series in
      series.drawsMarks ? (series.id, WorkbenchChartStyle.seriesColor(at: index)) : nil
    })
  }

  private func hasVisibleSeries(_ profile: ChartProfile) -> Bool {
    chartProfileSeries(ChartProfileDraft.withDefaults(profile)).contains {
      DashboardProfileStyle($0, isReturn: profile.set.isReturn).isVisible
    }
  }

  private func load(_ query: Query) async {
    guard !query.isMasked, hasVisibleSeries(query.profile) else {
      completed = nil
      result = nil
      return
    }
    // Coalesce rapid visibility and ordering edits before starting report work.
    let input = request
    let profile = query.profile
    do {
      try await Task.sleep(for: .milliseconds(150))
      let report = try await calculateReport { try renderChartProfilePreview(profile, request: input) }
      guard !Task.isCancelled else { return }
      result = report
    } catch {
      guard !Task.isCancelled else { return }
      result = DashboardReportResult(report: .unavailable(error.localizedDescription))
    }
    completed = query
  }
}
