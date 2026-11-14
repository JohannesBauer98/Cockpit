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
          profileMenu(profiles).fixedSize(horizontal: true, vertical: false)
          Spacer(minLength: 0)
          periodControl.fixedSize(horizontal: true, vertical: false)
          profileSettings
        }
        VStack(alignment: .leading, spacing: 8) {
          profileMenu(profiles)
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
              periodControl.fixedSize(horizontal: true, vertical: false)
              profileSettings
            }
            VStack(alignment: .leading, spacing: 8) {
              periodControl
              profileSettings
            }
          }
          .frame(maxWidth: .infinity, alignment: .trailing)
        }
      }
      if model.reporting && overview == nil {
        ChartLoadingPlaceholder(height: plotHeight, legendItems: profile == nil ? 0 : 3)
      } else if let overview, profile == nil {
        WealthChart(points: overview.timeline, currency: overview.baseCurrency, returnSeries: true, chartHeight: plotHeight)
      } else if overview == nil {
        PhoneReportState()
      } else if query != completed {
        ChartLoadingPlaceholder(height: plotHeight, legendItems: 3)
      } else if let report {
        switch report.report {
        case .chart(let output, let isReturn):
          DashboardSeriesChart(output: output, isReturn: isReturn, currency: model.document.baseCurrency,
            height: plotHeight, compactLegend: true)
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

  @ViewBuilder private func profileMenu(_ profiles: [ChartProfile]) -> some View {
    if !profiles.isEmpty {
      ChartProfilePicker(profiles: profiles, selection: $selection, compact: true, shortAutomatic: true)
    }
  }

  private var profileSettings: some View {
    ChartProfilesButton(iconOnly: true, action: openProfiles)
  }

  private var periodControl: some View {
    PhoneReportPeriodControl().accessibilityIdentifier("phone.performance.period")
  }
}
