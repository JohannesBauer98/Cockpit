import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneDashboards: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void
  @State private var choice: String?
  private var selected: String { choice ?? model.document.dashboards.first?.id ?? "" }

  var body: some View {
    PhoneCard {
      Picker(L10n.text("Dashboard"), selection: Binding(get: { selected }, set: { choice = $0 })) {
        Text(L10n.text("Portfolio summary")).tag("")
        ForEach(model.document.dashboards) { Text($0.name).tag($0.id) }
      }.padding(13)
    }
    if let dashboard = model.document.dashboards.first(where: { $0.id == selected }) {
      PhoneAction(title: L10n.text("Edit dashboard"), symbol: "pencil", prominent: false) {
        push(.dashboardEditor(dashboard.id))
      }
      PhoneDashboardWidgets(dashboard: dashboard, push: push)
    } else if let overview = model.overview {
      PhoneSection(L10n.text("Portfolio summary")) {
        PhoneMetricPair(first: PhoneMetric(title: L10n.text("Portfolio Value"),
          value: WorkbenchFormat.money(overview.totalValue, overview.baseCurrency)),
          second: PhoneMetric(title: L10n.text("Performance"), value: WorkbenchFormat.percent(overview.twr, signed: true)))
        PhoneCard {
          WealthChart(points: overview.timeline, currency: overview.baseCurrency, chartHeight: 218).padding(14)
        }
      }
    } else { PhoneReportState() }
    PhoneAction(title: L10n.text("New dashboard"), symbol: "plus", prominent: false) {
      push(.dashboardEditor(nil))
    }
  }
}

private struct PhoneDashboardWidgets: View {
  @EnvironmentObject private var model: PhoneModel
  let dashboard: Dashboard
  let push: (PhoneRoute) -> Void
  @State private var reports: [DashboardReportResult?]?
  @State private var failure: String?

  private struct Query: Equatable, Sendable {
    let stamp: DocumentStamp
    let dashboard: Dashboard
    let scope: ReportScopeSelection
    let date: Date
    let method: String
  }

  var body: some View {
    let query = Query(stamp: model.stamp, dashboard: dashboard, scope: model.reportScopeSelection,
      date: model.valuationDate, method: model.costMethod)
    let widgets = dashboard.columns.flatMap(\.widgets)
    let results = model.isPreview ? try? Self.calculate(query, document: model.document) : reports
    VStack(alignment: .leading, spacing: 18) {
      if let results {
        ForEach(Array(widgets.enumerated()), id: \.offset) { index, widget in
          PhoneSection(widgetTitle(widget)) {
            if index < results.count, let result = results[index],
               let kind = DashboardWidgetKind(rawValue: widget.type) {
              PhoneCard {
                VStack(alignment: .leading, spacing: 8) {
                  DashboardReportView(report: result.report, kind: kind,
                    configuration: widget.configuration, currency: model.document.baseCurrency,
                    onSecurity: { push(.security($0)) })
                }.padding(14)
              }
              if !result.warnings.isEmpty {
                PhoneMessages(title: L10n.text("Warnings"), messages: result.warnings, symbol: "exclamationmark.triangle")
              }
            } else {
              PhoneEmpty(title: L10n.text("Widget unavailable"), symbol: "rectangle.3.group")
            }
          }
        }
        if widgets.isEmpty { PhoneEmpty(title: L10n.text("No widgets"), symbol: "rectangle.3.group") }
      } else if let failure {
        PhoneMessages(title: L10n.text("Report unavailable"), messages: [failure], symbol: "exclamationmark.triangle")
      } else {
        ProgressView(L10n.text("Calculating…")).frame(maxWidth: .infinity).padding(20)
      }
    }.task(id: query) {
      guard !model.isPreview else { return }
      reports = nil
      failure = nil
      let document = model.document
      let worker = Task.detached { try Self.calculate(query, document: document) }
      let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
      guard !Task.isCancelled else { return }
      switch result {
      case .success(let values): reports = values
      case .failure(let error): failure = error.localizedDescription
      }
    }
  }

  nonisolated private static func calculate(_ query: Query, document: PortfolioDocument) throws -> [DashboardReportResult?] {
    let scope = try query.scope.resolve(in: document)
    let scoped = try materializePortfolioReport(document, scope: scope)
    var cache = DashboardReportCache(document: scoped, costMethod: query.method, original: document, reportScope: scope)
    return try query.dashboard.columns.flatMap(\.widgets).map { widget in
      try Task.checkCancellation()
      guard let kind = DashboardWidgetKind(rawValue: widget.type),
        let selected = interval(for: widget, dashboard: query.dashboard, date: query.date) else { return nil }
      return cache.evaluate(widget, kind: kind, interval: selected)
    }
  }
}

struct PhoneDashboardEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var expected: DocumentStamp
  @State private var draft: Dashboard?
  @State private var kind: DashboardWidgetKind = .assetChart
  let id: String?
  let close: () -> Void

  init(id: String?, stamp: DocumentStamp, close: @escaping () -> Void) {
    self.id = id; self.close = close; _expected = State(initialValue: stamp)
  }

  var body: some View {
    if let draft {
      PhoneCard {
        PhoneField(label: L10n.text("Name"), value: Binding(get: { draft.name }, set: { self.draft?.name = $0 })).padding(13)
      }
      ForEach(Array(draft.columns.enumerated()), id: \.offset) { column, group in
        PhoneSection(L10n.text("Column %@", String(column + 1))) {
          PhoneCard {
            ForEach(Array(group.widgets.enumerated()), id: \.offset) { index, widget in
              HStack {
                PhoneRow(title: widgetTitle(widget), symbol: "rectangle.3.group")
                Button {
                  self.draft?.columns[column].widgets.swapAt(index, index - 1)
                } label: { Image(systemName: "arrow.up").frame(width: 44, height: 44) }
                  .buttonStyle(.plain).disabled(index == 0).accessibilityLabel(L10n.text("Move up"))
                Button(role: .destructive) {
                  self.draft?.columns[column].widgets.remove(at: index)
                } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                  .buttonStyle(.plain).accessibilityLabel(L10n.text("Remove widget"))
              }.padding(.trailing, 8)
            }
          }
        }
      }
      PhoneCard {
        Picker(L10n.text("Widget"), selection: $kind) {
          ForEach(DashboardWidgetKind.allCases) { Text($0.label).tag($0) }
        }.padding(13)
      }
      PhoneAction(title: L10n.text("Add widget"), symbol: "plus", prominent: false) {
        if self.draft?.columns.isEmpty == true { self.draft?.columns = [DashboardColumn(widgets: [])] }
        self.draft?.columns[0].widgets.append(DashboardWidget(type: kind.rawValue))
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark") {
        guard model.session.requireCurrentDocument(expected) else { return }
        if model.session.updateDocument("Dashboard saved", statusMessage: nil, { document in
          var copy = draft
          copy.name = try WorkbenchFormat.validatedName(draft.name)
          if let index = document.dashboards.firstIndex(where: { $0.id == copy.id }) {
            document.dashboards[index] = copy
          } else { document.dashboards.append(copy) }
        }) { close() }
      }.disabled(WorkbenchFormat.trimmed(draft.name).isEmpty)
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onAppear {
        guard draft == nil else { return }
        draft = model.document.dashboards.first { $0.id == id }
          ?? Dashboard(id: UUID().uuidString, name: "", columns: [DashboardColumn(widgets: [])])
      }
  }
}
