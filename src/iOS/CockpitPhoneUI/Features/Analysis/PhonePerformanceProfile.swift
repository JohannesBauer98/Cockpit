import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhonePerformanceProfile: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selection: String
  let overview: Overview?
  let openProfiles: () -> Void
  let openSettings: () -> Void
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
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          ChartProfilesButton(action: openProfiles).fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 0)
          reportControls
        }
        VStack(alignment: .leading, spacing: 8) {
          ChartProfilesButton(action: openProfiles)
          reportControls
        }
      }
      if !profiles.isEmpty { ChartProfilePicker(profiles: profiles, selection: $selection) }
      if let overview, profile == nil {
        WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: true, chartHeight: 218)
      } else if overview == nil {
        PhoneReportState()
      } else if query != completed {
        ProgressView(L10n.text("Calculating Chart")).frame(maxWidth: .infinity, minHeight: 110)
      } else if let report {
        switch report.report {
        case .chart(let output, let isReturn):
          DashboardSeriesChart(output: output, isReturn: isReturn, currency: model.document.baseCurrency, height: 218)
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
  private var reportControls: some View {
    PhoneControlGroup {
      PhoneReportPeriodControl().accessibilityIdentifier("phone.performance.period")
      PhoneChartReportSettingsButton(action: openSettings)
    }
  }

}
