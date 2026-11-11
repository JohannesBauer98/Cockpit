import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhonePerformanceProfile: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selection: String
  let overview: Overview
  let openProfiles: () -> Void
  let openPeriod: () -> Void
  @State private var completed: Query?
  @State private var report: DashboardReportResult?

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let scope: ReportScopeSelection
    let options: OverviewOptions
    let profile: String?
  }

  var body: some View {
    let profiles = DashboardChartCatalog(model.document.chartProfiles).profiles(isReturn: true)
    let profile = profiles.first { $0.id == selection } ?? profiles.first
    let query = Query(stamp: model.stamp, scope: model.reportScopeSelection, options: model.options,
      profile: profile?.id)
    VStack(alignment: .leading, spacing: 10) {
      PhoneControlGroup {
        Button(action: openProfiles) {
          Label(L10n.text("Chart Profiles"), systemImage: "slider.horizontal.3")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }.buttonStyle(.plain)
        Button(action: openPeriod) {
          PhoneCompactLabel(title: model.period.title, symbol: "calendar", compact: true)
        }.buttonStyle(.plain)
          .accessibilityLabel(L10n.text("Reporting period")).accessibilityValue(model.period.title)
          .accessibilityIdentifier("phone.performance.period")
          .fixedSize(horizontal: true, vertical: false)
      }
      if !profiles.isEmpty { ChartProfilePicker(profiles: profiles, selection: $selection) }
      if profile == nil {
        WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: true, chartHeight: 218)
      } else if query != completed {
        ProgressView(L10n.text("Calculating Chart")).frame(maxWidth: .infinity, minHeight: 110)
      } else if let report {
        switch report.report {
        case .chart(let output, let isReturn):
          DashboardSeriesChart(output: output, isReturn: isReturn, currency: overview.baseCurrency, height: 218)
        case .unavailable(let message):
          DataWarnings(title: L10n.text("Could Not Calculate Profile"), messages: [message])
        default:
          EmptyView()
        }
        DataWarnings(title: L10n.text("Valuation Notes"), messages: report.warnings)
      }
    }
    .task(id: query) {
      guard let id = query.profile else { return }
      let request = ReportAnalysisRequest(document: model.document, scope: query.scope, options: query.options)
      let result: DashboardReportResult
      do {
        result = try await calculateReport { try renderPerformanceChartProfile(id, request: request) }
      } catch {
        result = DashboardReportResult(report: .unavailable(error.localizedDescription))
      }
      guard !Task.isCancelled else { return }
      report = result
      completed = query
    }
    .onChange(of: profiles.map(\.id)) { _, ids in
      if !ids.contains(selection) { selection = "" }
    }
  }
}
