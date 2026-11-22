import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhonePerformanceProfile: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @Binding var selection: String
  let overview: Overview?
  let openProfiles: () -> Void
  @State private var completed: Query?
  @State private var report: DashboardReportResult?
  private let plotHeight: CGFloat = 218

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
          profileSettings
          profileMenu(profiles).fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 0)
          periodControl.fixedSize(horizontal: true, vertical: false)
        }
        VStack(alignment: .leading, spacing: 4) {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              profileSettings
              Spacer(minLength: 0)
              periodControl.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
              profileSettings
              periodControl
            }
          }
          profileMenu(profiles)
        }
      }
      if previewsReportLoading || (model.reporting && overview == nil) {
        ChartLoadingPlaceholder(height: plotHeight, legendItems: profile == nil ? 0 : 3)
      } else if let overview, profile == nil {
        WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: true,
          chartHeight: plotHeight, showsInspectionHint: false)
      } else if overview == nil {
        PhoneReportState()
      } else if query != completed {
        ChartLoadingPlaceholder(height: plotHeight, legendItems: 3)
      } else if let report {
        switch report.report {
        case .chart(let output, let isReturn):
          DashboardSeriesChart(output: output, isReturn: isReturn, currency: model.document.baseCurrency,
            height: plotHeight, compactLegend: true, showsInspectionHint: false)
        case .unavailable(let message):
          DataWarnings(title: L10n.text("Could Not Calculate Profile"), messages: [message])
        default:
          EmptyView()
        }
        DataWarnings(title: L10n.text("Valuation Notes"), messages: report.warnings)
      }
    }
    .task(id: query) {
      guard !previewsReportLoading, let id = query.profile else { return }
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

  @ViewBuilder private func profileMenu(_ profiles: [ChartProfile]) -> some View {
    if !profiles.isEmpty {
      ChartProfilePicker(profiles: profiles, selection: $selection, compact: true, plainCompactLabel: true)
    }
  }

  private var profileSettings: some View {
    Button(action: openProfiles) {
      PhoneCompactLabel(title: L10n.text("Chart Profiles"), symbol: "slider.horizontal.3", iconOnly: true)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("chart.profiles.open")
  }

  private var periodControl: some View {
    PhoneReportPeriodControl(appearance: .glass).accessibilityIdentifier("phone.performance.period")
  }
}
