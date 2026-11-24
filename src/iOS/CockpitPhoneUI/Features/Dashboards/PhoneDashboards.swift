import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneDashboards: View {
  @EnvironmentObject private var model: PhoneModel
  @Binding var selectedID: String
  @State private var showsReportSettings = false
  let push: (PhoneRoute) -> Void

  private var dashboard: Dashboard? {
    model.document.dashboards.first { $0.id == selectedID } ?? model.document.dashboards.first
  }

  var body: some View {
    let currentDashboard = dashboard
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        if let currentDashboard {
          dashboardControls(currentDashboard)
        } else {
          PhoneAction(title: L10n.text("Add Dashboard"), symbol: "plus") { push(.dashboardEditor(nil)) }
        }
        PhoneChartReportSettingsButton { showsReportSettings = true }
          .accessibilityIdentifier("phone.analysis.settings")
      }
      PhoneReportScopeCaption()
    }
    .sheet(isPresented: $showsReportSettings) { PhoneReportSettingsSheet() }
    if let currentDashboard {
      PhoneDashboardWidgets(dashboard: currentDashboard, onSecurity: { push(.security($0)) }).id(currentDashboard.id)
    } else {
      PhoneEmpty(title: L10n.text("No Dashboards"), symbol: "rectangle.3.group",
        detail: L10n.text("Create a dashboard or import a view from Portfolio Performance."))
    }
  }

  private func dashboardControls(_ dashboard: Dashboard) -> some View {
    PhoneGlassControlPair(cornerRadius: 18) {
      Menu {
        Picker(L10n.text("Dashboard"), selection: Binding(get: { dashboard.id }, set: { selectedID = $0 })) {
          ForEach(model.document.dashboards) { Text($0.name).tag($0.id) }
        }.pickerStyle(.inline)
      } label: {
        PhoneChoiceLabel(title: dashboard.name)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 14)
          .contentShape(Rectangle())
      }
      .accessibilityLabel(L10n.text("Dashboard")).accessibilityValue(dashboard.name)
      .accessibilityIdentifier("phone.dashboard.selection")
    } trailing: {
      Menu {
        Button { push(.dashboardEditor(dashboard.id)) } label: {
          Label(L10n.text("Edit Dashboard"), systemImage: "pencil")
        }
        Button { push(.dashboardEditor(nil)) } label: {
          Label(L10n.text("Add Dashboard"), systemImage: "plus")
        }
      } label: {
        PhoneCompactLabel(title: L10n.text("Dashboard actions"), symbol: "ellipsis", iconOnly: true,
          usesGlass: false)
      }
      .accessibilityLabel(L10n.text("Dashboard actions"))
      .accessibilityIdentifier("phone.dashboard.actions")
    }
  }
}

struct PhoneDashboardWidgets: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  let dashboard: Dashboard
  let onSecurity: (String) -> Void
  @State private var rendered: Evaluation?
  @State private var expanded: [DashboardPosition: Bool] = [:]

  private struct Query: Equatable {
    let stamp: DocumentStamp
    let request: DashboardReportRequest
  }

  private struct Evaluation {
    let query: Query
    let reports: [DashboardPosition: DashboardReportResult]
    var failure: String?
  }

  var body: some View {
    let query = Query(stamp: model.stamp, request: DashboardReportRequest(dashboard: dashboard,
      scope: model.reportScopeSelection, date: model.valuationDate, costMethod: model.costMethod,
      visibility: visibility))
    let current: Evaluation? = if model.isPreview {
      (try? query.request.evaluate(model.document)).map { Evaluation(query: query, reports: $0) }
    } else {
      rendered.flatMap { $0.query == query ? $0 : nil }
    }
    VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) {
      if let failure = current?.failure {
        PhoneMessages(title: L10n.text("Could Not Calculate Dashboard"), messages: [failure],
          symbol: "exclamationmark.triangle")
      }
      if dashboard.columns.allSatisfy({ $0.widgets.isEmpty }) {
        PhoneEmpty(title: L10n.text("This Dashboard Is Empty"), symbol: "rectangle.3.group",
          detail: L10n.text("Add elements to view metrics and charts."))
      }
      ForEach(Array(dashboard.columns.enumerated()), id: \.offset) { index, column in
        ForEach(dashboardGroups(column)) { group in
          if let heading = group.heading {
            let position = DashboardPosition(column: index, widget: group.first)
            let initiallyOpen = heading.configuration["COLLAPSED"]?.lowercased() != "true"
            DisclosureGroup(isExpanded: Binding(
              get: { expanded[position] ?? initiallyOpen }, set: { expanded[position] = $0 })
            ) {
              VStack(alignment: .leading, spacing: 12) {
                renderGroup(group, column: index, evaluation: current)
              }.padding(.top, 8)
            } label: {
              Text(widgetTitle(heading)).font(.headline).accessibilityAddTraits(.isHeader)
            }
          } else {
            renderGroup(group, column: index, evaluation: current)
          }
        }
      }
    }.task(id: query) {
      guard !model.isPreview else { return }
      let document = model.document
      let request = query.request
      do {
        let reports = try await calculateReport { try request.evaluate(document) }
        guard !Task.isCancelled else { return }
        rendered = Evaluation(query: query, reports: reports)
      } catch {
        guard !Task.isCancelled else { return }
        rendered = Evaluation(query: query, reports: [:], failure: error.localizedDescription)
      }
    }
  }

  private func renderGroup(_ group: DashboardGroup, column: Int, evaluation: Evaluation?) -> some View {
    ForEach(group.widgets, id: \.offset) { position, widget in
      render(widget, position: DashboardPosition(column: column, widget: position), evaluation: evaluation)
    }
  }

  @ViewBuilder private func render(_ widget: DashboardWidget, position: DashboardPosition,
                                   evaluation: Evaluation?) -> some View {
    switch DashboardWidgetKind(rawValue: widget.type) {
    case .heading:
      Text(widgetTitle(widget)).font(.headline).accessibilityAddTraits(.isHeader)
    case .description:
      FinancialValue(widget.label ?? "").font(.subheadline).textSelection(.enabled)
    case .spacer:
      Color.clear.frame(height: CGFloat(min(300, max(0, Int(widget.configuration["HEIGHT"] ?? "") ?? 20))))
        .accessibilityHidden(true)
    case .currentDate:
      PhoneCard {
        PhoneRow(title: widgetTitle(widget),
          detail: Date.now.formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.current.locale)),
          symbol: "calendar")
      }
    case let kind?:
      PhoneSection(widgetTitle(widget)) {
        PhoneCard {
          VStack(alignment: .leading, spacing: 8) {
            if kind.needsPeriod, let selected = interval(for: widget, dashboard: dashboard, date: model.valuationDate) {
              Text("\(WorkbenchFormat.dayLabel(selected.start)) – \(WorkbenchFormat.dayLabel(selected.end))")
                .font(.caption2).foregroundStyle(.secondary)
            }
            if evaluation == nil {
              DashboardWidgetLoading(kind: kind, configuration: widget.configuration)
            } else if let result = evaluation?.reports[position] {
              DashboardReportView(report: result.report, kind: kind,
                configuration: widget.configuration, currency: model.document.baseCurrency, onSecurity: onSecurity)
              DataWarnings(title: L10n.text("Valuation Notes"), messages: result.warnings)
            }
          }.padding(13)
        }
      }
    case nil:
      PhoneEmpty(title: widgetTitle(widget), symbol: "rectangle.3.group",
        detail: L10n.text("This Portfolio Performance element is not yet available here. Its XML configuration is preserved."))
    }
  }
}
